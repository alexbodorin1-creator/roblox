--!nonstrict

-- Профиль игрока в DataStore.
-- Схема 2 хранит профиль в конверте { Schema, Profile, Session }:
--   Session.Id         — кто держит блокировку (JobId сервера или GUID в Studio);
--   Session.LockedUntil — до какого момента блокировка считается живой.
-- Загрузка и сохранение идут через UpdateAsync: профиль нельзя молча перезаписать
-- с другого сервера. Всё, что живёт в памяти, дополнительно сохраняется по таймеру.

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Game = require(Config:WaitForChild("Game"))
local Economy = require(Config:WaitForChild("Economy"))
local Weapons = require(Config:WaitForChild("Weapons"))
local Artifacts = require(Config:WaitForChild("Artifacts"))
local Shop = require(Config:WaitForChild("Shop"))
local Progression = require(Config:WaitForChild("Progression"))

local ProfileSchema = require(script.Parent.ProfileSchema)
local DataStoreLimiter = require(script.Parent.DataStoreLimiter)

local SCHEMA_VERSION = 2
local MAX_STACK_SAVED = 999
local SAVE_ATTEMPTS = math.max(Game.SaveRetryAttempts, 1)
local SERVER_ID = if game.JobId ~= "" then game.JobId else HttpService:GenerateGUID(false)

local PROFILE_OPTIONS = {
	version = Game.ProfileVersion,
	startingMoney = Economy.StartingMoney,
	defaultWeaponId = Weapons.DefaultId,
	maxSavedStack = MAX_STACK_SAVED,
	isKnownWeapon = Weapons.exists,
	isKnownArtifact = function(itemId)
		return Artifacts.get(itemId) ~= nil
	end,
	isKnownStack = function(itemId)
		return Shop.get(itemId) ~= nil
	end,
	levelForXp = Progression.levelForXp,
}

local PlayerData = {}

local profiles: { [Player]: any } = {}
local persist: { [Player]: boolean } = {}
local scheduled: { [Player]: boolean } = {}
local saving: { [Player]: boolean } = {}
local queued: { [Player]: boolean } = {}
local dirty: { [Player]: boolean } = {}
local dirtyVersion: { [Player]: number } = {}
local closing: { [Player]: boolean } = {}

local store: DataStore? = nil
local storeUnavailable = false

local function getStore(): DataStore?
	if store then
		return store
	end

	if storeUnavailable then
		return nil
	end

	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(Game.DataStoreName)
	end)

	if ok and result then
		store = result
		return store
	end

	storeUnavailable = true
	warn(
		"[Башня] DataStore недоступен (нужно опубликовать место), играем без сохранения прогресса"
	)

	return nil
end

local function keyFor(player: Player): string
	return "player_" .. player.UserId
end

local function isEnvelope(value: any): boolean
	return type(value) == "table" and value.Schema == SCHEMA_VERSION and type(value.Profile) == "table"
end

-- Старые профили (плоская таблица) заворачиваются в конверт при первой загрузке.
local function toEnvelope(value: any)
	if value == nil then
		return nil
	end
	if isEnvelope(value) then
		return value
	end
	return {
		Schema = SCHEMA_VERSION,
		Profile = value,
		Session = { Id = "", LockedUntil = 0 },
	}
end

local function newSession()
	return {
		Id = SERVER_ID,
		LockedUntil = os.time() + Game.SessionLockSeconds,
	}
end

local function lockHeldByOther(envelope): boolean
	local session = envelope and envelope.Session
	if type(session) ~= "table" then
		return false
	end
	if session.Id == SERVER_ID then
		return false
	end

	return type(session.Id) == "string"
		and session.Id ~= ""
		and type(session.LockedUntil) == "number"
		and session.LockedUntil > os.time()
end

-- Копия перед записью: пока DataStore сериализует данные, профиль в памяти может меняться.
local function snapshot(profile)
	local inventory = {}
	for index, item in profile.Inventory do
		inventory[index] = table.clone(item)
	end

	return {
		Version = profile.Version,
		Gold = profile.Gold,
		Floor = profile.Floor,
		Xp = profile.Xp,
		Sp = profile.Sp,
		Cp = profile.Cp,
		Inventory = inventory,
		OwnedWeapons = table.clone(profile.OwnedWeapons),
		EquippedWeapon = profile.EquippedWeapon,
		Stacks = table.clone(profile.Stacks),
	}
end

-- Захватить блокировку и загрузить профиль. Если другой сервер держит блокировку,
-- ждём до истечения TTL; если DataStore временно недоступен — играем без сохранения.
local function acquireProfile(player: Player, key: string)
	local dataStore = getStore()
	if not dataStore then
		persist[player] = false
		return ProfileSchema.defaults(PROFILE_OPTIONS), true, false
	end

	local deadline = os.clock() + Game.SessionLockWaitSeconds
	local blockedByOther = false
	local lastError = nil

	while true do
		blockedByOther = false
		local wrote = false

		local ok, result = DataStoreLimiter.update(dataStore, key, function(old)
			local envelope = toEnvelope(old)
			if envelope and lockHeldByOther(envelope) then
				blockedByOther = true
				return nil
			end

			local profile =
				ProfileSchema.sanitize(if envelope then envelope.Profile else nil, PROFILE_OPTIONS)
			wrote = true
			return {
				Schema = SCHEMA_VERSION,
				Profile = profile,
				Session = newSession(),
			}
		end)

		if ok and wrote and result then
			persist[player] = true
			return ProfileSchema.sanitize(result.Profile, PROFILE_OPTIONS), true, false
		end

		if not ok then
			lastError = result
		end

		if os.clock() >= deadline then
			if blockedByOther then
				return nil, false, true
			end

			warn(
				("[Башня] не удалось загрузить профиль %s: %s"):format(
					player.Name,
					tostring(lastError)
				)
			)
			persist[player] = false
			return ProfileSchema.defaults(PROFILE_OPTIONS), true, false
		end

		task.wait(Game.SessionLockRetrySeconds)
	end
end

function PlayerData.load(player: Player)
	local cached = profiles[player]
	if cached then
		return cached
	end

	local profile, acquired, blockedByOther = acquireProfile(player, keyFor(player))
	if not acquired then
		local reason = if blockedByOther
			then "Профиль загружается на другом сервере. Подождите минуту и подключитесь снова."
			else "Не удалось загрузить профиль. Попробуйте подключиться снова."
		pcall(function()
			player:Kick(reason)
		end)
		return nil
	end

	profiles[player] = profile
	player:SetAttribute(Game.ProfileAttribute, true)

	if persist[player] == false and not storeUnavailable then
		warn(("[Башня] %s играет без сохранения профиля"):format(player.Name))
	end

	return profile
end

function PlayerData.waitFor(player: Player, timeout: number?)
	local profile = profiles[player]
	if profile then
		return profile
	end

	local deadline = os.clock() + (timeout or 10)
	while os.clock() < deadline do
		task.wait(0.05)
		profile = profiles[player]
		if profile then
			return profile
		end
	end

	return nil
end

function PlayerData.get(player: Player)
	return profiles[player]
end

-- Сохранить профиль, не снимая блокировку. При потере блокировки сохранение
-- останавливается, чтобы не перезаписать данные активного сервера.
local function saveNow(player: Player): boolean
	local profile = profiles[player]
	if not profile or persist[player] == false then
		return false
	end
	-- Профиль не менялся с прошлой записи — не тратим запрос в DataStore.
	if not dirty[player] then
		return true
	end

	local dataStore = getStore()
	if not dataStore then
		return false
	end

	local key = keyFor(player)
	local version = dirtyVersion[player] or 0

	for attempt = 1, SAVE_ATTEMPTS do
		local payload = snapshot(profile)
		local wrote = false
		local conflict = false

		local ok, result = DataStoreLimiter.update(dataStore, key, function(old)
			local envelope = toEnvelope(old)
			if envelope and lockHeldByOther(envelope) then
				conflict = true
				return nil
			end

			wrote = true
			return {
				Schema = SCHEMA_VERSION,
				Profile = payload,
				Session = newSession(),
			}
		end)

		if ok and wrote and result then
			-- Если во время записи профиль успел измениться, оставляем dirty,
			-- чтобы следующее сохранение взяло свежие данные.
			if (dirtyVersion[player] or 0) == version then
				dirty[player] = false
			end
			return true
		end

		if conflict then
			persist[player] = false
			warn(
				("[Башня] профиль %s перехвачен другим сервером — сохранение остановлено"):format(
					player.Name
				)
			)
			return false
		end

		warn(
			("[Башня] сохранение %s, попытка %d: %s"):format(
				player.Name,
				attempt,
				tostring(result)
			)
		)

		if attempt < SAVE_ATTEMPTS then
			task.wait(2 ^ attempt)
		end
	end

	return false
end

-- Сохранения одного игрока идут строго по очереди: если автосейв уже пишет,
-- новый вызов попросит повторить запись после него и возьмёт свежий снимок.
function PlayerData.save(player: Player): boolean
	if closing[player] then
		return false
	end
	if saving[player] then
		queued[player] = true
		return false
	end

	saving[player] = true
	local ok = false
	repeat
		queued[player] = false
		local callOk, result = pcall(saveNow, player)
		if not callOk then
			warn(
				("[Башня] ошибка сохранения %s: %s"):format(
					player.Name,
					tostring(result)
				)
			)
		end
		ok = callOk and result == true
	until not queued[player]
	saving[player] = nil

	return ok
end

function PlayerData.saveSoon(player: Player)
	if closing[player] or not profiles[player] or persist[player] == false then
		return
	end

	dirty[player] = true
	dirtyVersion[player] = (dirtyVersion[player] or 0) + 1
	if scheduled[player] then
		return
	end

	scheduled[player] = true
	task.delay(Game.SaveDebounce, function()
		scheduled[player] = nil
		if profiles[player] then
			PlayerData.save(player)
		end
	end)
end

-- Снять блокировку после сохранения. Если блокировку уже держит другой сервер, ничего не делаем.
function PlayerData.release(player: Player)
	-- Не снимаем блокировку, пока идёт запись: иначе автосейв может
	-- завершиться уже после release и оставить профиль заблокированным.
	closing[player] = true
	while saving[player] do
		task.wait(0.1)
	end

	local key = keyFor(player)
	local dataStore = getStore()
	if dataStore then
		local ok, err = DataStoreLimiter.update(dataStore, key, function(old)
			local envelope = toEnvelope(old)
			if not envelope or type(envelope.Session) ~= "table" or envelope.Session.Id ~= SERVER_ID then
				return nil
			end

			envelope.Session = { Id = "", LockedUntil = 0 }
			return envelope
		end)

		if not ok then
			warn(
				("[Башня] не удалось снять блокировку профиля %s: %s"):format(
					player.Name,
					tostring(err)
				)
			)
		end
	end
	DataStoreLimiter.forget(key)

	profiles[player] = nil
	persist[player] = nil
	scheduled[player] = nil
	saving[player] = nil
	queued[player] = nil
	dirty[player] = nil
	dirtyVersion[player] = nil
	closing[player] = nil
end

function PlayerData.startAutosave()
	task.spawn(function()
		while true do
			task.wait(Game.AutoSaveInterval)

			local players = {}
			for player in profiles do
				table.insert(players, player)
			end

			for _, player in players do
				if player.Parent and dirty[player] then
					task.spawn(PlayerData.save, player)
				end
			end
		end
	end)
end

-- Сохранить всех и снять блокировки при закрытии сервера.
function PlayerData.flushAll(timeout: number?)
	local players = {}
	for player in profiles do
		table.insert(players, player)
	end
	if #players == 0 then
		return
	end

	local remaining = #players
	for _, player in players do
		task.spawn(function()
			PlayerData.save(player)
			PlayerData.release(player)
			remaining -= 1
		end)
	end

	local deadline = os.clock() + (timeout or Game.ShutdownSaveTimeout)
	while remaining > 0 and os.clock() < deadline do
		task.wait(0.1)
	end

	if remaining > 0 then
		warn(
			("[Башня] при закрытии сервера не сохранились профили: %d"):format(
				remaining
			)
		)
	end
end

return PlayerData
