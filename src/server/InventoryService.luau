--!nonstrict

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Game = require(Shared:WaitForChild("Config"):WaitForChild("Game"))
local Artifacts = require(Shared:WaitForChild("Config"):WaitForChild("Artifacts"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local PlayerData = require(script.Parent.PlayerData)
local StatsService = require(script.Parent.StatsService)

local InventoryService = {}

local inventoryChanged = Remotes.get(Remotes.Names.InventoryChanged)

local function findItem(profile, uid: string)
	for index, item in profile.Inventory do
		if item.uid == uid then
			return item, index
		end
	end

	return nil, nil
end

function InventoryService.sync(player: Player)
	local character = player.Character
	if not character then
		return
	end

	local folder = character:FindFirstChild(Game.InventoryFolderName)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = Game.InventoryFolderName
		folder.Parent = character
	end

	folder:ClearAllChildren()

	local profile = PlayerData.get(player)
	if not profile then
		return
	end

	for _, item in profile.Inventory do
		local definition = Artifacts.get(item.itemId)

		local entry = Instance.new("Folder")
		entry.Name = item.uid
		entry:SetAttribute("ItemId", item.itemId)
		entry:SetAttribute("Type", item.type)
		entry:SetAttribute("Rarity", item.rarity)
		entry:SetAttribute("Equipped", item.equipped)
		entry:SetAttribute("DisplayName", definition and definition.name or item.itemId)
		entry:SetAttribute("Description", definition and definition.description or "")
		entry.Parent = folder
	end

	local total = #profile.Inventory
	folder:SetAttribute("Count", total)
end

function InventoryService.send(player: Player)
	local profile = PlayerData.get(player)
	if not profile then
		return
	end

	if player.Parent then
		inventoryChanged:FireClient(player, profile.Inventory)
	end
end

local function refresh(player: Player)
	InventoryService.sync(player)
	StatsService.recalculate(player)
	InventoryService.send(player)
end

function InventoryService.add(player: Player, itemId: string, equipped: boolean?)
	local definition = Artifacts.get(itemId)
	if not definition then
		return nil
	end

	local profile = PlayerData.get(player)
	if not profile then
		return nil
	end

	local item = {
		uid = HttpService:GenerateGUID(false),
		itemId = itemId,
		type = "Artifact",
		rarity = definition.rarity,
		equipped = equipped == true,
	}

	table.insert(profile.Inventory, item)
	refresh(player)
	PlayerData.saveSoon(player)

	return item
end

function InventoryService.remove(player: Player, uid: string)
	local profile = PlayerData.get(player)
	if not profile then
		return false
	end

	local item, index = findItem(profile, uid)
	if not item then
		return false
	end

	table.remove(profile.Inventory, index)
	refresh(player)
	PlayerData.saveSoon(player)

	return true
end

function InventoryService.setEquipped(player: Player, uid: string, equipped: boolean)
	local profile = PlayerData.get(player)
	if not profile then
		return false
	end

	local item = findItem(profile, uid)
	if not item then
		return false
	end

	if item.equipped == equipped then
		return true
	end

	item.equipped = equipped
	refresh(player)
	PlayerData.saveSoon(player)

	return true
end

function InventoryService.getItems(player: Player)
	local profile = PlayerData.get(player)
	if not profile then
		return {}
	end

	return profile.Inventory
end

return InventoryService
