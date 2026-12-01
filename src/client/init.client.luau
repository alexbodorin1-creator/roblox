--!nonstrict

-- Единая точка входа клиента: контроллеры поднимаются по порядку.
-- CombatClient — ядро (состояние, предсказание, сеть); остальные на него подписываются.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))

local CombatClient = require(script.CombatClient)
local InputController = require(script.InputController)
local VFXController = require(script.VFXController)
local HUDController = require(script.HUDController)

CombatClient.init()
HUDController.init(CombatClient)
VFXController.init(CombatClient)
InputController.init(CombatClient)

-- Отладочные логи данных игрока (статы/инвентарь пока без UI).

Remotes.get(Remotes.Names.StatsChanged).OnClientEvent:Connect(function(values)
	print(
		("[Башня] статы: HP %d, защита %d, скорость %d"):format(
			values.MaxHealth,
			values.Defense,
			values.WalkSpeed
		)
	)
end)

Remotes.get(Remotes.Names.InventoryChanged).OnClientEvent:Connect(function(items)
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

print("[Башня] клиент запущен: ЛКМ — комбо, ПКМ — блок/парирование, Q — рывок")
