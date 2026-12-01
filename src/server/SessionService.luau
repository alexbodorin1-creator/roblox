--!nonstrict

-- Боевая сессия игрока: HP (через Humanoid), Stamina, флаги состояния
-- (блок, рывок/i-frames, оглушение), таймеры комбо и кулдаунов.
-- Живёт от появления персонажа до его смерти/удаления; при респавне создаётся заново.
-- Единственный писатель Humanoid.WalkSpeed во время боя (замедление блока/оглушения).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Combat = require(Config:WaitForChild("Combat"))
local Game = require(Config:WaitForChild("Game"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local STUN_WALKSPEED_MULTIPLIER = 0.3

local SessionService = {}

local sessions: { [Player]: any } = {}
local combatStats: RemoteEvent

local function now(): number
	return os.clock()
end

local function newSession(player: Player, character: Model, humanoid: Humanoid)
	return {
		player = player,
		character = character,
		humanoid = humanoid,
		root = character:FindFirstChild("HumanoidRootPart"),

		stamina = Combat.Player.BaseMaxStamina,
		maxStamina = Combat.Player.BaseMaxStamina,
		lastStaminaSpend = -math.huge,

		blocking = false,
		blockStartedAt = -math.huge,
		lastBlockPress = -math.huge,
		parryWindowOpen = false, -- текущий подъём блока даёт право на парирование

		iframesUntil = 0,
		dashingUntil = 0,
		stunnedUntil = 0,
		nextDashAt = 0,

		comboIndex = 0, -- номер последнего выполненного удара (0 = комбо не начато)
		nextAttackAt = 0, -- раньше этого момента новый удар нельзя
		comboExpiresAt = 0, -- после этого момента комбо сбрасывается на 1

		dirty = true,
		lastSyncAt = 0,
	}
end

-- Текущее состояние для HUD и проверок.
function SessionService.getState(session): string
	if not session.humanoid or session.humanoid.Health <= 0 then
		return "Dead"
	end
	local t = now()
	if t < session.stunnedUntil then
		return "Stunned"
	end
	if t < session.dashingUntil then
		return "Dashing"
	end
	if session.blocking then
		return "Blocking"
	end
	return "Idle"
end

function SessionService.get(player: Player)
	return sessions[player]
end

-- Сессия по модели персонажа (для поиска игроков в хитбоксах мобов).
function SessionService.getByCharacter(character: Model)
	local player = Players:GetPlayerFromCharacter(character)
	return player and sessions[player]
end

function SessionService.getAll()
	return sessions
end

function SessionService.isAlive(session): boolean
	return session ~= nil and session.humanoid ~= nil and session.humanoid.Health > 0 and session.root ~= nil
end

function SessionService.isInvulnerable(session): boolean
	return now() < session.iframesUntil
end

function SessionService.isStunned(session): boolean
	return now() < session.stunnedUntil
end

function SessionService.isDashing(session): boolean
	return now() < session.dashingUntil
end

-- Списать стамину, только если её хватает. Возвращает успех.
function SessionService.trySpendStamina(session, amount: number): boolean
	if session.stamina < amount then
		return false
	end
	session.stamina -= amount
	session.lastStaminaSpend = now()
	session.dirty = true
	return true
end

-- Списать сколько есть (удар по блоку). Возвращает true, если стамины хватило полностью.
function SessionService.drainStamina(session, amount: number): boolean
	local enough = session.stamina >= amount
	session.stamina = math.max(session.stamina - amount, 0)
	session.lastStaminaSpend = now()
	session.dirty = true
	return enough
end

function SessionService.restoreStamina(session, amount: number)
	session.stamina = math.min(session.stamina + amount, session.maxStamina)
	session.dirty = true
end

function SessionService.setBlocking(session, isBlocking: boolean)
	if session.blocking == isBlocking then
		return
	end
	local t = now()
	session.blocking = isBlocking
	if isBlocking then
		session.blockStartedAt = t
		-- Окно парирования открывается, только если ПКМ не спамят.
		session.parryWindowOpen = (t - session.lastBlockPress) >= Combat.Parry.Lockout
		session.lastBlockPress = t
	else
		session.parryWindowOpen = false
	end
	session.dirty = true
end

function SessionService.stun(session, duration: number)
	session.stunnedUntil = math.max(session.stunnedUntil, now() + duration)
	SessionService.setBlocking(session, false)
	session.comboIndex = 0
	session.dirty = true
end

-- Нанести урон с учётом защиты. Возвращает фактический урон.
function SessionService.applyDamage(session, rawDamage: number): number
	local humanoid = session.humanoid
	if not humanoid or humanoid.Health <= 0 then
		return 0
	end
	local defense = humanoid:GetAttribute("Defense") or 0
	local damage = rawDamage * Combat.DefenseScale / (Combat.DefenseScale + math.max(defense, 0))
	damage = math.max(math.floor(damage + 0.5), 0)
	humanoid.Health = math.max(humanoid.Health - damage, 0)
	session.dirty = true
	return damage
end

local function buildStats(session)
	local humanoid = session.humanoid
	return {
		Health = humanoid and humanoid.Health or 0,
		MaxHealth = humanoid and humanoid.MaxHealth or Combat.Player.BaseMaxHealth,
		Stamina = session.stamina,
		MaxStamina = session.maxStamina,
		State = SessionService.getState(session),
	}
end

function SessionService.sync(session)
	if session.player.Parent then
		combatStats:FireClient(session.player, buildStats(session))
	end
	session.dirty = false
	session.lastSyncAt = now()
end

local function updateWalkSpeed(session)
	local humanoid = session.humanoid
	if not humanoid or humanoid.Health <= 0 then
		return
	end
	local base = humanoid:GetAttribute("WalkSpeed") or Game.BaseWalkSpeed
	local speed = base
	if session.blocking then
		speed *= Combat.Block.WalkSpeedMultiplier
	end
	if SessionService.isStunned(session) then
		speed *= STUN_WALKSPEED_MULTIPLIER
	end
	if math.abs(humanoid.WalkSpeed - speed) > 0.01 then
		humanoid.WalkSpeed = speed
	end
end

local function step(dt: number)
	local t = now()
	for _, session in sessions do
		local alive = session.humanoid and session.humanoid.Health > 0

		-- Регенерация стамины: не в блоке и спустя задержку после траты.
		if
			alive
			and not session.blocking
			and session.stamina < session.maxStamina
			and t - session.lastStaminaSpend >= Combat.Stamina.RegenDelay
		then
			session.stamina = math.min(session.stamina + Combat.Stamina.RegenPerSecond * dt, session.maxStamina)
			session.dirty = true
		end

		-- Пустая стамина опускает блок.
		if session.blocking and session.stamina < Combat.Block.MinStaminaToRaise then
			SessionService.setBlocking(session, false)
		end

		-- Смена состояния по таймеру (конец оглушения/рывка) тоже должна дойти до клиента.
		local state = SessionService.getState(session)
		if state ~= session.lastState then
			session.lastState = state
			session.dirty = true
		end

		updateWalkSpeed(session)

		if session.dirty and t - session.lastSyncAt >= Combat.Network.StatsSyncInterval then
			SessionService.sync(session)
		end
	end
end

local function onCharacterAdded(player: Player, character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10)
	if not humanoid or player.Character ~= character then
		return
	end
	character:WaitForChild("HumanoidRootPart", 10)

	local session = newSession(player, character, humanoid)
	sessions[player] = session

	humanoid.HealthChanged:Connect(function()
		session.dirty = true
	end)
	humanoid.Died:Connect(function()
		session.blocking = false
		session.dirty = true
	end)

	SessionService.sync(session)
end

function SessionService.init()
	combatStats = Remotes.get(Remotes.Names.CombatStats)

	local function watch(player: Player)
		player.CharacterAdded:Connect(function(character)
			onCharacterAdded(player, character)
		end)
		if player.Character then
			task.spawn(onCharacterAdded, player, player.Character)
		end
	end

	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end

	Players.PlayerRemoving:Connect(function(player)
		sessions[player] = nil
	end)

	RunService.Heartbeat:Connect(step)
end

return SessionService
