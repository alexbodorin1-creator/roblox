--!nonstrict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Admin = require(Shared:WaitForChild("Config"):WaitForChild("Admin"))
local Artifacts = require(Shared:WaitForChild("Config"):WaitForChild("Artifacts"))

local Admins = require(script.Parent.Admins)
local PlayerData = require(script.Parent.PlayerData)
local InventoryService = require(script.Parent.InventoryService)
local StatsService = require(script.Parent.StatsService)
local EconomyService = require(script.Parent.EconomyService)

local AdminService = {}

local handlers: { [string]: (Player, any) -> any } = {}
local lastActionAt: { [Player]: number } = {}
local lastRejectWarnAt: { [Player]: number } = {}

local function fail(message: string)
	return { ok = false, message = message, state = nil }
end

local function getHumanoid(player: Player): Humanoid?
	local character = player.Character
	if not character then
		return nil
	end

	return character:FindFirstChildOfClass("Humanoid")
end

local function snapshot(player: Player)
	local profile = PlayerData.get(player)
	if not profile then
		return nil
	end

	local humanoid = getHumanoid(player)
	local items = {}

	for _, item in profile.Inventory do
		local definition = Artifacts.get(item.itemId)
		table.insert(items, {
			uid = item.uid,
			itemId = item.itemId,
			name = definition and definition.name or item.itemId,
			rarity = item.rarity,
			equipped = item.equipped,
		})
	end

	return {
		gold = profile.Gold,
		floor = profile.Floor,
		health = humanoid and humanoid.Health or 0,
		maxHealth = humanoid and humanoid.MaxHealth or 0,
		items = items,
	}
end

local function respond(player: Player, message: string?)
	return {
		ok = true,
		message = message or "",
		state = snapshot(player),
	}
end

local function requireProfile(player: Player)
	local profile = PlayerData.get(player)
	if not profile then
		return nil, fail("Профиль не загружен")
	end

	return profile, nil
end

handlers.state = function(player: Player)
	return respond(player)
end

handlers.giveItem = function(player: Player, args)
	local itemId = args.itemId

	if type(itemId) ~= "string" then
		return fail("Некорректный id предмета")
	end

	if #itemId == 0 or #itemId > Admin.ItemIdMaxLength then
		return fail("id предмета пустой или слишком длинный")
	end

	if not Artifacts.get(itemId) then
		return fail(("Предмет «%s» не найден в каталоге"):format(itemId))
	end

	local item = InventoryService.add(player, itemId, args.equipped == true)
	if not item then
		return fail("Не удалось выдать предмет")
	end

	return respond(player, ("Выдан %s"):format(itemId))
end

handlers.removeItem = function(player: Player, args)
	local uid = args.uid

	if type(uid) ~= "string" or #uid == 0 or #uid > Admin.ItemIdMaxLength then
		return fail("Некорректный uid")
	end

	if not InventoryService.remove(player, uid) then
		return fail("Предмет не найден")
	end

	return respond(player, "Предмет удалён")
end

handlers.setEquipped = function(player: Player, args)
	local uid = args.uid
	local equipped = args.equipped

	if type(uid) ~= "string" or #uid == 0 or #uid > Admin.ItemIdMaxLength then
		return fail("Некорректный uid")
	end

	if type(equipped) ~= "boolean" then
		return fail("Некорректное состояние экипировки")
	end

	if not InventoryService.setEquipped(player, uid, equipped) then
		return fail("Предмет не найден")
	end

	return respond(player, if equipped then "Артефакт надет" else "Артефакт снят")
end

handlers.giveMoney = function(player: Player, args)
	local amount = tonumber(args.amount)

	if not amount or amount ~= amount or amount == math.huge or amount == -math.huge then
		return fail("Некорректная сумма")
	end

	local profile, errorMessage = requireProfile(player)
	if not profile then
		return errorMessage
	end

	amount = math.clamp(math.floor(amount), Admin.GoldMin, Admin.GoldMax)
	-- Через EconomyService: обновится Money Bar в HUD.
	EconomyService.add(player, amount, "admin")

	return respond(player, ("Начислено %s Col"):format(tostring(amount)))
end

handlers.heal = function(player: Player)
	local humanoid = getHumanoid(player)
	if not humanoid then
		return fail("Нет персонажа")
	end

	humanoid.Health = humanoid.MaxHealth

	return respond(player, "Здоровье восстановлено")
end

handlers.kill = function(player: Player)
	local humanoid = getHumanoid(player)
	if not humanoid then
		return fail("Нет персонажа")
	end

	humanoid.Health = 0

	return respond(player, "Персонаж убит")
end

handlers.clearInventory = function(player: Player)
	local profile, errorMessage = requireProfile(player)
	if not profile then
		return errorMessage
	end

	profile.Inventory = {}

	InventoryService.sync(player)
	StatsService.recalculate(player)
	InventoryService.send(player)

	return respond(player, "Инвентарь очищен")
end

local function ensureRemote(): RemoteFunction
	local folder = ReplicatedStorage:FindFirstChild("Remotes")

	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "Remotes"
		folder.Parent = ReplicatedStorage
	end

	local existing = folder:FindFirstChild(Admin.RemoteName)
	if existing and existing:IsA("RemoteFunction") then
		return existing
	end

	local remote = Instance.new("RemoteFunction")
	remote.Name = Admin.RemoteName
	remote.Parent = folder

	return remote
end

local function onServerInvoke(player: Player, action: unknown, args: unknown)
	if not Admins.isDeveloper(player.UserId) then
		local now = os.clock()
		if now - (lastRejectWarnAt[player] or 0) > 5 then
			lastRejectWarnAt[player] = now
			warn(
				("[Башня] админ-запрос от постороннего: %s (%d)"):format(
					player.Name,
					player.UserId
				)
			)
		end

		return fail("Недостаточно прав")
	end

	if type(action) ~= "string" then
		return fail("Некорректное действие")
	end

	local handler = handlers[action]
	if not handler then
		return fail("Неизвестное действие")
	end

	local now = os.clock()
	if now - (lastActionAt[player] or 0) < Admin.ActionCooldown then
		return fail("Слишком частые запросы")
	end
	lastActionAt[player] = now

	local payload = if type(args) == "table" then args else {}

	local ok, result = pcall(handler, player, payload)
	if not ok then
		warn(
			("[Башня] админ-действие %s (%s) упало: %s"):format(
				action,
				player.Name,
				tostring(result)
			)
		)
		return fail("Внутренняя ошибка")
	end

	if result.ok and action ~= "state" then
		print(
			("[Башня] %s [%d] %s: %s"):format(
				player.Name,
				player.UserId,
				action,
				tostring(result.message)
			)
		)
	end

	return result
end

local function mark(player: Player)
	player:SetAttribute(Admin.AttributeName, Admins.isDeveloper(player.UserId))
end

function AdminService.init()
	local remote = ensureRemote()
	remote.OnServerInvoke = onServerInvoke

	Players.PlayerAdded:Connect(mark)
	for _, player in Players:GetPlayers() do
		mark(player)
	end

	Players.PlayerRemoving:Connect(function(player)
		lastActionAt[player] = nil
		lastRejectWarnAt[player] = nil
	end)
end

return AdminService
