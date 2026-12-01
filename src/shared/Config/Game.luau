--!strict

local Game = {}

Game.DataStoreName = "PlayerProfiles"
Game.ProfileVersion = 1
Game.ProfileAttribute = "DataLoaded"

Game.InventoryFolderName = "Inventory"

Game.BaseMaxHealth = 100
Game.BaseDefense = 0
Game.BaseWalkSpeed = 16

Game.WalkSpeedBounds = {
	Min = 8,
	Max = 32,
}

return Game
