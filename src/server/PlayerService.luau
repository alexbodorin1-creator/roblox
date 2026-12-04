--!nonstrict

local Players = game:GetService("Players")

local PlayerData = require(script.Parent.PlayerData)

local PlayerService = {}

local initializing: { [Player]: boolean } = {}

local function onPlayerAdded(player: Player)
	if initializing[player] then
		return
	end

	initializing[player] = true
	PlayerData.load(player)
	initializing[player] = nil
end

function PlayerService.init()
	Players.PlayerAdded:Connect(function(player)
		task.spawn(onPlayerAdded, player)
	end)

	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end

	Players.PlayerRemoving:Connect(function(player)
		PlayerData.save(player)
		PlayerData.release(player)
	end)

	PlayerData.startAutosave()

	game:BindToClose(function()
		PlayerData.flushAll()
	end)
end

return PlayerService
