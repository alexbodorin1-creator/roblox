--!nonstrict

-- Единая точка входа сервера: сервисы поднимаются строго по порядку.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Remotes"))

local PlayerService = require(script.PlayerService)
local CharacterService = require(script.CharacterService)
local SessionService = require(script.SessionService)
local EnemyService = require(script.EnemyService)
local CombatService = require(script.CombatService)

-- Все ремоуты создаются до того, как клиенты начнут их ждать.
Remotes.createAll()

PlayerService.init()
CharacterService.init()
SessionService.init()
EnemyService.init()
CombatService.init()

print("[Башня] серверные системы запущены (игрок, бой, мобы)")
