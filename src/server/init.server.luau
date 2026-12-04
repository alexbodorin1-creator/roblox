--!nonstrict

-- Единая точка входа сервера: сервисы поднимаются строго по порядку.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterPlayer = game:GetService("StarterPlayer")

local Remotes = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Remotes"))

local PlayerService = require(script.PlayerService)
local CharacterService = require(script.CharacterService)
local ProgressService = require(script.ProgressService)
local SessionService = require(script.SessionService)
local PvpService = require(script.PvpService)
local EconomyService = require(script.EconomyService)
local EnemyService = require(script.EnemyService)
local CombatService = require(script.CombatService)
local ShopService = require(script.ShopService)
local PartyService = require(script.PartyService)
local ConfigValidator = require(script.ConfigValidator)

-- Все ремоуты создаются до того, как клиенты начнут их ждать.
Remotes.createAll()

-- Перекрёстные ссылки конфигов: опечатки в Id не должны доходить до игроков.
local okConfigs, configError = pcall(ConfigValidator.run)
if not okConfigs then
	warn("[Башня] проверка конфигов упала: " .. tostring(configError))
end

-- Стандартный Shift-Lock выключен: LeftShift — спринт, LeftAlt — свой Shift-Lock.
-- (То же задано в default.project.json; здесь — на случай плейса без синка Rojo.)
StarterPlayer.EnableMouseLockOption = false
local function disableMouseLock(player: Player)
	pcall(function()
		player.DevEnableMouseLock = false
	end)
end
Players.PlayerAdded:Connect(disableMouseLock)
for _, player in Players:GetPlayers() do
	disableMouseLock(player)
end

-- Объекты Animation (ReplicatedStorage.Animations) из AnimationsConfig — до появления персонажей.
require(ReplicatedStorage.Shared.Util.AnimationLibrary).build()

-- Палитра/материалы сцены (Config/Materials). Ошибка здесь не должна валить сервер.
local okMaterials, materialsErr = pcall(function()
	require(ReplicatedStorage.Shared.Util.MaterialApplier).init()
end)
if not okMaterials then
	warn("[Башня] материалы сцены не применены: " .. tostring(materialsErr))
end

-- Свет, атмосфера, цвета рельефа и листвы (Config/Visuals).
require(ReplicatedStorage.Shared.Util.VisualsApplier).init()

PlayerService.init()
CharacterService.init()
PartyService.init()
ProgressService.init()
SessionService.init()
PvpService.init()
EconomyService.init()
EnemyService.init()
CombatService.init()
ShopService.init()

print(
	"[Башня] серверные системы запущены (игрок, бой, PvP, экономика, мобы, магазин, лут, опыт)"
)

-- Пак моделей города (Config/TownPack): если в плейсе он не запечён или устарел — собрать.
task.spawn(function()
	local ok, result = pcall(function()
		return require(script.Tools.TownBuilder).ensure()
	end)
	if not ok then
		warn("[Город] автосборка не удалась: " .. tostring(result))
	end
end)
