--!nonstrict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Stats = require(Shared:WaitForChild("Config"):WaitForChild("Stats"))
local Artifacts = require(Shared:WaitForChild("Config"):WaitForChild("Artifacts"))
local Progression = require(Shared:WaitForChild("Config"):WaitForChild("Progression"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local PlayerData = require(script.Parent.PlayerData)

local StatsService = {}

local statsChanged = Remotes.get(Remotes.Names.StatsChanged)

local function collectModifiers(profile): { { [string]: number } }
	local modifiers = {}

	for _, item in profile.Inventory do
		if item.equipped then
			local definition = Artifacts.get(item.itemId)
			if definition then
				table.insert(modifiers, definition.modifiers)
			end
		end
	end

	return modifiers
end

-- База + бонусы надетых артефактов + здоровье за уровень.
local function computeValues(profile): { [string]: number }
	local values = Stats.compute(collectModifiers(profile))
	local level = Progression.levelForXp(profile.Xp or 0)
	values.MaxHealth += Progression.HealthPerLevel * (level - 1)

	return values
end

function StatsService.get(player: Player)
	local profile = PlayerData.get(player)
	if not profile then
		return nil
	end

	return computeValues(profile)
end

local function apply(humanoid: Humanoid, values: { [string]: number })
	local previousMaxHealth = humanoid.MaxHealth
	local healthRatio = if previousMaxHealth > 0 then humanoid.Health / previousMaxHealth else 1

	humanoid.MaxHealth = values.MaxHealth
	humanoid.Health = math.clamp(values.MaxHealth * healthRatio, 0, values.MaxHealth)
	humanoid.WalkSpeed = values.WalkSpeed

	humanoid:SetAttribute("MaxHealth", values.MaxHealth)
	humanoid:SetAttribute("Defense", values.Defense)
	humanoid:SetAttribute("WalkSpeed", values.WalkSpeed)
end

function StatsService.recalculate(player: Player)
	local profile = PlayerData.get(player)
	if not profile then
		return nil
	end

	local values = computeValues(profile)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")

	if humanoid then
		apply(humanoid, values)
	end

	if player.Parent then
		statsChanged:FireClient(player, values)
	end

	return values
end

function StatsService.sync(player: Player)
	local profile = PlayerData.get(player)
	if not profile then
		return
	end

	if player.Parent then
		statsChanged:FireClient(player, computeValues(profile))
	end
end

return StatsService
