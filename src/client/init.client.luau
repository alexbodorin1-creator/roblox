--!nonstrict

-- Единая точка входа клиента: контроллеры поднимаются по порядку.
-- CombatClient — ядро (состояние, предсказание, сеть); остальные на него подписываются.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))

local CombatClient = require(script.CombatClient)
local CameraController = require(script.CameraController)
local AnimationController = require(script.AnimationController)
local ShieldController = require(script.ShieldController)
local InputController = require(script.InputController)
local VFXController = require(script.VFXController)
local HUDController = require(script.HUDController)
local ShopController = require(script.ShopController)
local PartyController = require(script.PartyController)

CombatClient.init()
CameraController.init(CombatClient)
AnimationController.init(CombatClient)
ShieldController.init(CombatClient)
HUDController.init(CombatClient, CameraController)
VFXController.init(CombatClient, CameraController)
InputController.init(CombatClient, CameraController)
ShopController.init(CombatClient, CameraController)
PartyController.init()

-- Цикл суток (Config/DayNight): отдельным потоком, ждёт мир и не задерживает бой/HUD.
task.spawn(function()
	require(script.DayNightController).init()
end)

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

print(
	"[Башня] клиент запущен: ЛКМ — комбо, ПКМ — блок/парирование, Q — рывок, Shift — бег, Alt — Shift-Lock, P — PvP, E у лавки — магазин, B — сумка, H — зелье, T — партия, Y/N — приглашение, O — дележ босса, G — выйти из партии"
)
