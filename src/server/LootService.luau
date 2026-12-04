--!nonstrict

-- Лут с мобов. Ролл идёт по таблицам Config/Loot: опыт — случайный из диапазона,
-- каждый предмет — независимый шанс. Выдача использует существующие системы:
-- материалы и зелья → profile.Stacks (как в магазине),
-- артефакты → InventoryService, оружие → profile.OwnedWeapons.
-- Дубликат артефакта/оружия не пропадает: возвращается часть цены в Col.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Loot = require(Config:WaitForChild("Loot"))
local Shop = require(Config:WaitForChild("Shop"))
local Artifacts = require(Config:WaitForChild("Artifacts"))
local Weapons = require(Config:WaitForChild("Weapons"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local PlayerData = require(script.Parent.PlayerData)
local InventoryService = require(script.Parent.InventoryService)
local EconomyService = require(script.Parent.EconomyService)
local ProgressService = require(script.Parent.ProgressService)
local PartyService = require(script.Parent.PartyService)

local LootService = {}

local lootDropped = Remotes.get(Remotes.Names.LootDropped)

local function ownsArtifact(profile, artifactId: string): boolean
	for _, item in profile.Inventory do
		if item.itemId == artifactId then
			return true
		end
	end

	return false
end

local function addStack(profile, item, qty: number): number
	local limit = Shop.maxStack(item)
	local current = profile.Stacks[item.Id] or 0

	if current >= limit then
		return 0
	end

	local added = math.min(qty, limit - current)
	profile.Stacks[item.Id] = current + added

	return added
end

local function salvage(player: Player, item): number
	local col = math.floor((item.Price or 0) * Loot.SalvageShare)
	if col > 0 then
		EconomyService.add(player, col, "loot:dupe:" .. item.Id)
	end

	return col
end

-- Выдать один предмет из таблицы. Возвращает описание для уведомления или nil.
local function grantItem(player: Player, profile, item, drop)
	if Shop.isStackable(item) then
		local minCount = math.max(math.floor(drop.Min or 1), 1)
		local maxCount = math.max(math.floor(drop.Max or minCount), minCount)
		local added = addStack(profile, item, math.random(minCount, maxCount))

		if added <= 0 then
			return nil
		end

		return {
			name = Shop.displayName(item),
			qty = added,
			rarity = item.Rarity,
		}
	end

	if item.Kind == "Artifact" and item.ArtifactId and Artifacts.get(item.ArtifactId) then
		local name = Shop.displayName(item)

		if ownsArtifact(profile, item.ArtifactId) then
			local col = salvage(player, item)
			return { name = name, qty = 1, rarity = item.Rarity, salvageCol = col }
		end

		if InventoryService.add(player, item.ArtifactId, false) then
			return { name = name, qty = 1, rarity = item.Rarity }
		end

		return nil
	end

	if item.Kind == "Weapon" and item.WeaponId and Weapons.exists(item.WeaponId) then
		local name = Weapons.get(item.WeaponId).DisplayName

		if table.find(profile.OwnedWeapons, item.WeaponId) then
			local col = salvage(player, item)
			return { name = name, qty = 1, rarity = item.Rarity, salvageCol = col }
		end

		table.insert(profile.OwnedWeapons, item.WeaponId)
		return { name = name, qty = 1, rarity = item.Rarity }
	end

	return nil
end

-- Добыча за убийство моба для одного участника. Каждый роллит сам.
function LootService.grantKill(player: Player, enemyId: string)
	local profile = PlayerData.get(player)
	local lootTable = Loot.getTable(enemyId)

	if not profile or not lootTable then
		return
	end

	local xp = 0
	if lootTable.Xp then
		local _, xpMultiplier = PartyService.getKillMultipliers(player)
		xp = math.floor(math.random(lootTable.Xp.Min, lootTable.Xp.Max) * xpMultiplier + 0.5)
	end

	local progress = if xp > 0 then ProgressService.addXp(player, xp) else nil
	local drops = {}

	for _, drop in lootTable.Drops or {} do
		if type(drop.Chance) == "number" and math.random() < drop.Chance then
			local item = Shop.get(drop.ItemId)
			if item then
				local granted = grantItem(player, profile, item, drop)
				if granted then
					table.insert(drops, granted)
				end
			end
		end
	end

	if xp > 0 or #drops > 0 then
		PlayerData.saveSoon(player)
	end

	if (xp > 0 or #drops > 0) and player.Parent then
		lootDropped:FireClient(player, {
			xp = xp,
			drops = drops,
			level = progress and progress.level or nil,
			leveledUp = progress and progress.leveledUp == true or false,
		})
	end
end

return LootService
