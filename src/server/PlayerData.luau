--!nonstrict

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("Game"))
local Economy = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("Economy"))
local Weapons = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("Weapons"))
local Progression = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("Progression"))

local MAX_STACK_SAVED = 999

local LOAD_ATTEMPTS = 3
local SAVE_ATTEMPTS = 3

local PlayerData = {}

local profiles: { [Player]: any } = {}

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

local function defaults()
	return {
		Version = Game.ProfileVersion,
		Gold = Economy.StartingMoney, -- стартовый баланс нового игрока
		Floor = 1,
		Xp = 0,
		Sp = 0,
		Cp = 0,
		Inventory = {},
		OwnedWeapons = { Weapons.DefaultId },
		EquippedWeapon = Weapons.DefaultId,
		Stacks = {},
	}
end

-- Купленное оружие: только существующие Id без повторов, базовый меч есть всегда.
local function sanitizeWeapons(data)
	local owned, seen = {}, {}
	local list = if type(data.OwnedWeapons) == "table" then data.OwnedWeapons else {}
	table.insert(list, 1, Weapons.DefaultId)
	for _, id in list do
		if Weapons.exists(id) and not seen[id] then
			seen[id] = true
			table.insert(owned, id)
		end
	end
	local equipped = if seen[data.EquippedWeapon] then data.EquippedWeapon else Weapons.DefaultId
	return owned, equipped
end

local function sanitizeStacks(raw)
	local stacks = {}
	if type(raw) == "table" then
		for id, count in raw do
			local n = math.floor(tonumber(count) or 0)
			if type(id) == "string" and n > 0 then
				stacks[id] = math.min(n, MAX_STACK_SAVED)
			end
		end
	end
	return stacks
end

local function sanitize(data)
	if type(data) ~= "table" then
		return defaults()
	end

	local clean = {}
	local inventory = if type(data.Inventory) == "table" then data.Inventory else {}

	for _, item in inventory do
		if type(item) == "table" and type(item.uid) == "string" and type(item.itemId) == "string" then
			table.insert(clean, {
				uid = item.uid,
				itemId = item.itemId,
				type = item.type or "Artifact",
				rarity = item.rarity or "Common",
				equipped = item.equipped == true,
			})
		end
	end

	local ownedWeapons, equippedWeapon = sanitizeWeapons(data)

	local xp = math.max(math.floor(tonumber(data.Xp) or 0), 0)
	-- Профили, сохранённые до появления очков, получают их за уже взятые уровни.
	local earnedPoints = math.max(Progression.levelForXp(xp) - 1, 0)

	return {
		Version = Game.ProfileVersion,
		Gold = math.max(tonumber(data.Gold) or 0, 0),
		Floor = math.max(tonumber(data.Floor) or 1, 1),
		Xp = xp,
		Sp = math.max(math.floor(tonumber(data.Sp) or earnedPoints), 0),
		Cp = math.max(math.floor(tonumber(data.Cp) or earnedPoints), 0),
		Inventory = clean,
		OwnedWeapons = ownedWeapons,
		EquippedWeapon = equippedWeapon,
		Stacks = sanitizeStacks(data.Stacks),
	}
end

local function read(key: string): (any, boolean)
	local dataStore = getStore()
	if not dataStore then
		return nil, false
	end

	for attempt = 1, LOAD_ATTEMPTS do
		local ok, result = pcall(function()
			return dataStore:GetAsync(key)
		end)

		if ok then
			return result, true
		end

		if attempt < LOAD_ATTEMPTS then
			task.wait(2 ^ attempt)
		end
	end

	return nil, false
end

function PlayerData.load(player: Player)
	local cached = profiles[player]
	if cached then
		return cached
	end

	local data, ok = read(keyFor(player))

	if not ok and not storeUnavailable then
		warn(
			("[Башня] не удалось загрузить профиль %s, стартуем с дефолта"):format(
				player.Name
			)
		)
	end

	local profile = sanitize(data)
	profiles[player] = profile
	player:SetAttribute(Game.ProfileAttribute, true)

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

function PlayerData.save(player: Player)
	local profile = profiles[player]
	if not profile then
		return
	end

	local key = keyFor(player)
	local dataStore = getStore()
	if not dataStore then
		return false
	end

	for attempt = 1, SAVE_ATTEMPTS do
		local ok, err = pcall(function()
			dataStore:UpdateAsync(key, function()
				return profile
			end)
		end)

		if ok then
			return true
		end

		warn(
			("[Башня] сохранение %s, попытка %d: %s"):format(
				player.Name,
				attempt,
				tostring(err)
			)
		)
		task.wait(2 ^ attempt)
	end

	return false
end

function PlayerData.release(player: Player)
	profiles[player] = nil
end

function PlayerData.saveEveryone()
	for _, player in Players:GetPlayers() do
		task.spawn(function()
			PlayerData.save(player)
		end)
	end

	task.wait(2)
end

return PlayerData
