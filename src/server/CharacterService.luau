--!nonstrict

local Players = game:GetService("Players")

local PlayerData = require(script.Parent.PlayerData)
local StatsService = require(script.Parent.StatsService)
local InventoryService = require(script.Parent.InventoryService)

local CharacterService = {}

function CharacterService.prepare(player: Player, character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10)

	if not humanoid then
		warn(
			("[Башня] у %s нет Humanoid, системы игрока пропущены"):format(
				player.Name
			)
		)
		return
	end

	local profile = PlayerData.waitFor(player, 10)
	if not profile then
		warn(("[Башня] профиль %s так и не загрузился"):format(player.Name))
		return
	end

	InventoryService.sync(player)
	StatsService.recalculate(player)
	InventoryService.send(player)
end

function CharacterService.init()
	local function watch(player: Player)
		player.CharacterAdded:Connect(function(character)
			CharacterService.prepare(player, character)
		end)

		if player.Character then
			task.spawn(CharacterService.prepare, player, player.Character)
		end
	end

	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
end

return CharacterService
