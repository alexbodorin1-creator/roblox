--!nonstrict

-- Авторитетная боевая логика игроков.
--  * Принимает намерения клиента (AttackRequest / DashRequest / BlockState),
--    валидирует типы, состояние, кулдауны и стамину.
--  * Считает хитбокс удара на сервере (конус от позиции персонажа) и наносит урон мобам.
--  * resolveIncomingHit — единая точка входящего урона по игроку:
--    i-frames → парирование → блок/пробитие блока → чистый урон.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Combat = require(Config:WaitForChild("Combat"))
local Weapons = require(Config:WaitForChild("Weapons"))
local Hitbox = require(Shared:WaitForChild("Util"):WaitForChild("Hitbox"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local SwordBuilder = require(Shared:WaitForChild("Util"):WaitForChild("SwordBuilder"))

local SessionService = require(script.Parent.SessionService)
local EnemyService = require(script.Parent.EnemyService)

local Kind = Remotes.CombatEventKind

local CombatService = {}

local combatEvent: RemoteEvent

local function now(): number
	return os.clock()
end

local function send(player: Player, payload)
	if player.Parent then
		combatEvent:FireClient(player, payload)
	end
end

-- Оружие игрока. Пока у всех базовый меч; позже — из экипировки профиля.
local function getWeapon(_player: Player)
	return Weapons.get(Weapons.DefaultId)
end

-- Проверка готовности кулдауна с допуском на пинг.
local function ready(at: number): boolean
	return now() >= at - Combat.Network.CooldownGrace
end

---------------------------------------------------------------------------
-- Атака (ЛКМ)
---------------------------------------------------------------------------

local function onAttackRequest(player: Player, aim: any)
	local session = SessionService.get(player)
	if not SessionService.isAlive(session) then
		return
	end

	local state = SessionService.getState(session)
	-- Удар из спринта разрешён (он сам прерывает бег через nextAttackAt).
	if state ~= "Idle" and state ~= "Sprinting" then
		send(player, { kind = Kind.AttackRejected, reason = state })
		return
	end

	if not ready(session.nextAttackAt) then
		-- Клик раньше КД: тихо игнорируем, клиент сам ограничивает темп.
		return
	end

	local weapon = getWeapon(player)
	local t = now()

	-- Номер удара в комбо: продолжение, если окно ещё открыто и серия не закончена.
	local index = session.comboIndex + 1
	if t > session.comboExpiresAt or session.comboIndex >= #weapon.Combo then
		index = 1
	end
	local hit = weapon.Combo[index]

	if not SessionService.trySpendStamina(session, hit.StaminaCost) then
		send(player, { kind = Kind.AttackRejected, reason = "NoStamina" })
		return
	end

	session.comboIndex = index
	session.nextAttackAt = t + hit.Recovery
	session.comboExpiresAt = if index >= #weapon.Combo then session.nextAttackAt else t + hit.Recovery + weapon.ComboWindow

	-- Направление удара: от клиента (автонаведение), но не дальше MaxAimDeviation
	-- от реального взгляда персонажа на сервере.
	local root: BasePart = session.root
	local look = root.CFrame.LookVector
	local direction = look
	if typeof(aim) == "Vector3" and aim == aim then -- aim == aim отсекает NaN
		local unit = Hitbox.flatUnit(aim)
		if unit and Hitbox.angleBetween(unit, look) <= Combat.Network.MaxAimDeviation then
			direction = unit
		end
	end

	-- VFX замаха для всех клиентов (свой клиент уже проиграл его локально и пропустит).
	combatEvent:FireAllClients({ kind = Kind.Swing, character = session.character, combo = index })

	-- Серверный хитбокс: конус перед персонажем.
	local origin = root.Position
	local range = weapon.Range + Combat.Network.RangeTolerance
	local candidates = {}
	for _, enemy in EnemyService.getAll() do
		if EnemyService.isAlive(enemy) then
			local pos = enemy.root.Position
			if Hitbox.inCone(origin, direction, pos, range, weapon.HitAngle) then
				table.insert(candidates, { enemy = enemy, distance = (pos - origin).Magnitude })
			end
		end
	end
	table.sort(candidates, function(a, b)
		return a.distance < b.distance
	end)

	for i = 1, math.min(#candidates, weapon.MaxTargets) do
		local enemy = candidates[i].enemy
		local result = EnemyService.takeDamage(enemy, hit.Damage, hit.Poise, player)
		if result then
			send(player, {
				kind = Kind.Hit,
				target = enemy.model,
				targetName = enemy.config.DisplayName,
				combo = index,
				damage = result.damage,
				position = enemy.root.Position,
				targetHealth = result.health,
				targetMaxHealth = result.maxHealth,
			})
			if result.staggered then
				send(player, { kind = Kind.TargetStaggered, target = enemy.model, duration = result.staggerDuration })
			end
			if result.died then
				send(player, { kind = Kind.TargetDied, target = enemy.model })
			end
		end
	end
end

---------------------------------------------------------------------------
-- Рывок (Q)
---------------------------------------------------------------------------

local function onDashRequest(player: Player, direction: any)
	local session = SessionService.get(player)
	if not SessionService.isAlive(session) then
		return
	end

	if SessionService.isStunned(session) or SessionService.isDashing(session) then
		send(player, { kind = Kind.DashRejected, reason = SessionService.getState(session) })
		return
	end
	if not ready(session.nextDashAt) then
		send(player, { kind = Kind.DashRejected, reason = "Cooldown" })
		return
	end
	if typeof(direction) ~= "Vector3" or direction ~= direction or not Hitbox.flatUnit(direction) then
		direction = session.root.CFrame.LookVector
	end
	if not SessionService.trySpendStamina(session, Combat.Dash.StaminaCost) then
		send(player, { kind = Kind.DashRejected, reason = "NoStamina" })
		return
	end

	local t = now()
	SessionService.setBlocking(session, false) -- рывок отменяет блок
	session.dashingUntil = t + Combat.Dash.Duration
	session.iframesUntil = t + Combat.Dash.IFrames
	session.nextDashAt = t + Combat.Dash.Cooldown
	session.dirty = true

	-- Само перемещение делает клиент (физика персонажа принадлежит ему),
	-- сервер выдаёт i-frames и списывает ресурсы.
	send(player, { kind = Kind.DashAccepted, duration = Combat.Dash.IFrames })
	-- Анимация рывка у всех клиентов (свой клиент уже проиграл её локально).
	combatEvent:FireAllClients({
		kind = Kind.DashPerformed,
		character = session.character,
		direction = Hitbox.flatUnit(direction),
	})
end

---------------------------------------------------------------------------
-- Блок (ПКМ)
---------------------------------------------------------------------------

local function onBlockState(player: Player, isBlocking: any)
	if typeof(isBlocking) ~= "boolean" then
		return
	end
	local session = SessionService.get(player)
	if not SessionService.isAlive(session) then
		return
	end

	if isBlocking then
		local canRaise = not SessionService.isStunned(session)
			and not SessionService.isDashing(session)
			and session.stamina >= Combat.Block.MinStaminaToRaise
		if canRaise then
			SessionService.setBlocking(session, true)
		end
	else
		SessionService.setBlocking(session, false)
	end

	-- Сразу подтверждаем состояние, чтобы клиент не расходился с сервером.
	SessionService.sync(session)
end

---------------------------------------------------------------------------
-- Спринт (LeftShift)
---------------------------------------------------------------------------

local function onSprintState(player: Player, isHeld: any)
	if typeof(isHeld) ~= "boolean" then
		return
	end
	local session = SessionService.get(player)
	if session then
		-- Только намерение; можно ли бежать, сервер решает каждый кадр (стамина, блок, атака).
		SessionService.setSprintHeld(session, isHeld)
	end
end

---------------------------------------------------------------------------
-- Входящий урон по игроку
---------------------------------------------------------------------------

-- info = { damage: number, attacker: Model?, origin: Vector3? }
-- Возвращает "Ignored" | "Dodged" | "Parried" | "Blocked" | "GuardBroken" | "Hit".
function CombatService.resolveIncomingHit(player: Player, info): string
	local session = SessionService.get(player)
	if not SessionService.isAlive(session) then
		return "Ignored"
	end

	local damage = info.damage

	if SessionService.isInvulnerable(session) then
		send(player, { kind = Kind.Dodged, position = session.root.Position })
		return "Dodged"
	end

	-- Блок работает только против ударов спереди.
	local facing = true
	if info.origin then
		facing = Hitbox.inCone(
			session.root.Position,
			session.root.CFrame.LookVector,
			info.origin,
			math.huge,
			Combat.Block.Angle
		)
	end

	if session.blocking and facing then
		local t = now()
		if session.parryWindowOpen and t - session.blockStartedAt <= Combat.Parry.Window then
			session.parryWindowOpen = false -- одно нажатие = одно парирование
			SessionService.restoreStamina(session, Combat.Parry.StaminaRestore)
			send(player, { kind = Kind.Parried, target = info.attacker, position = session.root.Position })
			combatEvent:FireAllClients({
				kind = Kind.ParryPerformed,
				character = session.character,
				position = session.root.Position,
			})
			return "Parried"
		end

		local cost = Combat.Block.StaminaPerHit + damage * Combat.Block.StaminaPerDamage
		if SessionService.drainStamina(session, cost) then
			local dealt = SessionService.applyDamage(session, damage * (1 - Combat.Block.DamageReduction))
			send(player, { kind = Kind.Blocked, damage = dealt, position = session.root.Position })
			return "Blocked"
		end

		SessionService.stun(session, Combat.GuardBreak.StunDuration)
		local dealt = SessionService.applyDamage(session, damage * Combat.GuardBreak.DamageMultiplier)
		send(player, {
			kind = Kind.GuardBroken,
			damage = dealt,
			duration = Combat.GuardBreak.StunDuration,
			position = session.root.Position,
		})
		return "GuardBroken"
	end

	local dealt = SessionService.applyDamage(session, damage)
	send(player, { kind = Kind.Damaged, damage = dealt, position = session.root.Position })
	return "Hit"
end

---------------------------------------------------------------------------

local function equipSword(player: Player, character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10)
	if not humanoid then
		return
	end
	-- Ждём руку (R15: RightHand, R6: Right Arm).
	local deadline = os.clock() + 5
	while not (character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm")) do
		if os.clock() > deadline or player.Character ~= character then
			return
		end
		task.wait(0.1)
	end
	SwordBuilder.equip(character, getWeapon(player).TrailColor)
end

function CombatService.init()
	combatEvent = Remotes.get(Remotes.Names.CombatEvent)

	Remotes.get(Remotes.Names.AttackRequest).OnServerEvent:Connect(onAttackRequest)
	Remotes.get(Remotes.Names.DashRequest).OnServerEvent:Connect(onDashRequest)
	Remotes.get(Remotes.Names.BlockState).OnServerEvent:Connect(onBlockState)
	Remotes.get(Remotes.Names.SprintState).OnServerEvent:Connect(onSprintState)

	local function watch(player: Player)
		player.CharacterAdded:Connect(function(character)
			equipSword(player, character)
		end)
		if player.Character then
			task.spawn(equipSword, player, player.Character)
		end
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end

	-- Удар моба по игроку проходит через ту же логику блока/парирования.
	EnemyService.setHitResolver(CombatService.resolveIncomingHit)
end

return CombatService
