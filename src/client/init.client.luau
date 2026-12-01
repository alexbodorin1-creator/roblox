--!nonstrict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))

local player = Players.LocalPlayer
local statsChanged = Remotes.get(Remotes.Names.StatsChanged)
local inventoryChanged = Remotes.get(Remotes.Names.InventoryChanged)

local function reportHealth(humanoid: Humanoid)
	local current = humanoid.Health
	local max = humanoid:GetAttribute("MaxHealth") or humanoid.MaxHealth
	print(("[Башня] HP %d / %d"):format(current, max))
end

local function watchCharacter(character: Model)
	local humanoid = character:WaitForChild("Humanoid")

	reportHealth(humanoid)
	humanoid:GetAttributeChangedSignal("MaxHealth"):Connect(function()
		reportHealth(humanoid)
	end)
end

if player.Character then
	watchCharacter(player.Character)
end

player.CharacterAdded:Connect(watchCharacter)

statsChanged.OnClientEvent:Connect(function(values)
	print(
		("[Башня] статы: HP %d, защита %d, скорость %d"):format(
			values.MaxHealth,
			values.Defense,
			values.WalkSpeed
		)
	)
end)

inventoryChanged.OnClientEvent:Connect(function(items)
	print(("[Башня] инвентарь: предметов %d"):format(#items))

	for _, item in items do
		print(
			("  %s [%s] %s"):format(
				item.itemId,
				item.rarity,
				if item.equipped then "надет" else "в сумке"
			)
		)
	end
end)
