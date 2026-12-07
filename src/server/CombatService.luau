--!nonstrict

-- Авторитетная боевая логика игроков.
--  * Принимает намерения клиента (AttackRequest / DashRequest / BlockState),
--    валидирует типы, состояние, кулдауны и стамину.
--  * Считает мульти-хитбокс удара на сервере (конус от позиции персонажа): мобы,
--    а при разрешённом PvP (PvpService.canDamage) — и другие игроки.
--  * resolveIncomingHit — единая точка входящего урона по игроку:
--    i-frames → perfect block (0 урона, ответ 20% оружия) → блок/пробитие блока → чистый урон.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Combat = require(Config:WaitForChild("Combat"))
local Weapons = require(Config:WaitForChild("Weapons"))
local Hitbox = require(Shared:WaitForChild("Util"):WaitForChild("Hitbox"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local SwordBuilder = require(Shared:WaitForChild("Util"):WaitForChild("SwordBuilder"))

local PlayerData = require(script.Parent.PlayerData)
local SessionService = require(script.Parent.SessionService)
local EnemyService = require(script.Parent.EnemyService)
local PvpService = require(script.Parent.PvpService)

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

-- Атрибут на Player с Id оружия в руках (клиент читает для предсказания комбо и цвета следа).
CombatService.WeaponAttribute = "WeaponId"

-- Оружие игрока — из экипировки профиля (Config/Weapons), иначе базовый меч.
local function getWeapon(player: Player)
	local profile = PlayerData.get(player)
	return Weapons.get(profile and profile.EquippedWeapon)
end
CombatService.getWeapon = getWeapon

-- Ответный урон perfect block: доля от базового удара текущего оружия блокирующего.
local function perfectBlockReflect(player: Player): number
	local basic = getWeapon(player).Combo[1]
	if not basic then
		return 0
	end

	return math.max(math.floor(basic.Damage * Combat.Parry.ReflectShare + 0.5), 1)
end

-- Проверка готовности кулдауна с допуском на пинг.
local function ready(at: number): boolean
	return now() >= at - Combat.Network.CooldownGrace
end

---------------------------------------------------------------------------
-- Мульти-хитбокс (общий для ЛКМ и будущих Sword Skills)
---------------------------------------------------------------------------

-- Конус от origin: собирает живых мобов и (если разрешено PvP) игроков,
-- сортирует по дистанции и бьёт не больше maxTargets целей, каждую ровно один раз.
-- opts = { origin, direction, range, angle, maxTargets, damage, poise, combo }
-- Возвращает число поражённых целей.
function CombatService.hitArea(player: Player, opts): number
	local origin: Vector3 = opts.origin
	local candidates = {}
	local seen = {}

	for _, enemy in EnemyService.getAll() do
		if EnemyService.isAlive(enemy) and not seen[enemy.model] then
			local pos = enemy.root.Position
			if Hitbox.inCone(origin, opts.direction, pos, opts.range, opts.angle) then
				seen[enemy.model] = true
				table.insert(
					candidates,
					{ enemy = enemy, model = enemy.model, distance = (pos - origin).Magnitude }
				)
			end
		end
	end

	for other, otherSession in SessionService.getAll() do
		if other ~= player and SessionService.isAlive(otherSession) and not seen[otherSession.character] then
			local pos = otherSession.root.Position
			if
				Hitbox.inCone(origin, opts.direction, pos, opts.range, opts.angle)
				and PvpService.canDamage(player, other)
			then
				seen[otherSession.character] = true
				table.insert(candidates, {
					victim = other,
					model = otherSession.character,
					distance = (pos - origin).Magnitude,
				})
			end
		end
	end

	table.sort(candidates, function(a, b)
		return a.distance < b.distance
	end)

	local attackerSession = SessionService.get(player)
	local hits = 0
	for i = 1, math.min(#candidates, opts.maxTargets) do
		local c = candidates[i]
		if c.enemy then
			local enemy = c.enemy
			local result = EnemyService.takeDamage(enemy, opts.damage, opts.poise, player)
			if result then
				hits += 1
				PvpService.markCombat(player)
				send(player, {
					kind = Kind.Hit,
					target = enemy.model,
					targetName = enemy.config.DisplayName,
					combo = opts.combo,
					damage = result.damage,
					position = Hitbox.contactPoint(origin, enemy.root.Position, Combat.Reach.TargetRadius),
					targetHealth = result.health,
					targetMaxHealth = result.maxHealth,
					contributors = EnemyService.getTopContributors(enemy, 5),
				})
				if result.staggered then
					send(player, {
						kind = Kind.TargetStaggered,
						target = enemy.model,
						duration = result.staggerDuration,
					})
				end
				if result.died then
					send(player, { kind = Kind.TargetDied, target = enemy.model })
				end
			end
		else
			-- PvP: та же цепочка, что и удар моба (i-frames → парирование → блок → урон).
			local victim = c.victim
			local victimSession = SessionService.get(victim)
			local result, dealt, reflected = CombatService.resolveIncomingHit(victim, {
				damage = opts.damage,
				attacker = attackerSession and attackerSession.character,
				origin = origin,
				sourcePlayer = player,
			})
			if result ~= "Ignored" then
				hits += 1
				PvpService.markCombat(player)
			end
			if result == "Parried" and attackerSession then
				SessionService.stun(attackerSession, Combat.Parry.AttackerStunDuration)
				if reflected > 0 then
					local counter = SessionService.applyDamage(attackerSession, reflected)
					send(
						player,
						{ kind = Kind.Damaged, damage = counter, position = attackerSession.root.Position }
					)
				end
				send(player, { kind = Kind.AttackParried, duration = Combat.Parry.AttackerStunDuration })
			elseif result == "Hit" or result == "Blocked" or result == "GuardBroken" then
				local humanoid = victimSession and victimSession.humanoid
				send(player, {
					kind = Kind.Hit,
					target = c.model,
					targetName = victim.DisplayName,
					combo = opts.combo,
					damage = dealt,
					position = victimSession and Hitbox.contactPoint(
						origin,
						victimSession.root.Position,
						Combat.Reach.TargetRadius
					),
					targetHealth = humanoid and humanoid.Health or 0,
					targetMaxHealth = humanoid and humanoid.MaxHealth or 1,
				})
			end
		end
	end
	return hits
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
	session.comboExpiresAt = if index >= #weapon.Combo
		then session.nextAttackAt
		else t + hit.Recovery + weapon.ComboWindow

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

	local function strike()
		CombatService.hitArea(player, {
			origin = root.Position,
			direction = direction,
			range = Hitbox.weaponRange(weapon) + Combat.Network.RangeTolerance,
			angle = weapon.HitAngle,
			maxTargets = weapon.MaxTargets,
			damage = hit.Damage,
			poise = hit.Poise,
			combo = index,
		})
	end
	if not hit.HitDelay then
		strike()
		return
	end
	-- Тяжёлое оружие: урон, когда клинок долетает. Оглушение, рывок, блок, смерть или смена оружия
	-- во время замаха отменяют удар (стамина уже потрачена).
	local character = session.character
	task.delay(hit.HitDelay, function()
		if
			SessionService.get(player) ~= session
			or session.character ~= character
			or not SessionService.isAlive(session)
			or getWeapon(player) ~= weapon
		then
			return
		end
		local current = SessionService.getState(session)
		if current == "Idle" or current == "Sprinting" then
			strike()
		end
	end)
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

-- info = { damage: number, attacker: Model?, origin: Vector3?, sourcePlayer: Player? }
-- Возвращает (результат, фактический урон, ответный урон perfect block), результат:
-- "Ignored" | "Dodged" | "Parried" | "Blocked" | "GuardBroken" | "Hit".
function CombatService.resolveIncomingHit(player: Player, info): (string, number, number)
	local session = SessionService.get(player)
	if not SessionService.isAlive(session) then
		return "Ignored", 0, 0
	end

	local damage = info.damage
	-- Любая попытка удара (от моба или игрока) блокирует переключение PvP на время боя.
	PvpService.markCombat(player)

	if SessionService.isInvulnerable(session) then
		send(player, { kind = Kind.Dodged, position = session.root.Position })
		return "Dodged", 0, 0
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
			return "Parried", 0, perfectBlockReflect(player)
		end

		local cost = Combat.Block.StaminaPerHit + damage * Combat.Block.StaminaPerDamage
		if SessionService.drainStamina(session, cost) then
			local dealt = SessionService.applyDamage(session, damage * (1 - Combat.Block.DamageReduction))
			send(player, { kind = Kind.Blocked, damage = dealt, position = session.root.Position })
			return "Blocked", dealt, 0
		end

		SessionService.stun(session, Combat.GuardBreak.StunDuration)
		local dealt = SessionService.applyDamage(session, damage * Combat.GuardBreak.DamageMultiplier)
		send(player, {
			kind = Kind.GuardBroken,
			damage = dealt,
			duration = Combat.GuardBreak.StunDuration,
			position = session.root.Position,
		})
		return "GuardBroken", dealt, 0
	end

	local dealt = SessionService.applyDamage(session, damage)
	send(player, { kind = Kind.Damaged, damage = dealt, position = session.root.Position })
	return "Hit", dealt, 0
end

---------------------------------------------------------------------------

local function equipSword(player: Player, character: Model)
	-- StreamingEnabled: персонаж вместе с мечом (Part "Sword" и его MeshPart) приходит другим
	-- игрокам целиком, а не по отдельным деталям, — иначе чужой меч мог не прогрузиться.
	character.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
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
	PlayerData.waitFor(player, 10)
	if player.Character ~= character then
		return
	end
	local weapon = getWeapon(player)
	player:SetAttribute(CombatService.WeaponAttribute, weapon.Id)
	SwordBuilder.equip(character, weapon.TrailColor, weapon.Look)
end

-- Сменить оружие в руках. Владение проверяет вызывающий (ShopService).
function CombatService.setWeapon(player: Player, weaponId: string): boolean
	local profile = PlayerData.get(player)
	if not profile or not Weapons.exists(weaponId) then
		return false
	end
	profile.EquippedWeapon = weaponId
	local weapon = Weapons.get(weaponId)
	player:SetAttribute(CombatService.WeaponAttribute, weapon.Id)

	-- Новое комбо начинается с первого удара.
	local session = SessionService.get(player)
	if session then
		session.comboIndex = 0
		session.comboExpiresAt = 0
	end

	local character = player.Character
	if character and (character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm")) then
		SwordBuilder.equip(character, weapon.TrailColor, weapon.Look)
	end
	return true
end

function CombatService.init()
	combatEvent = Remotes.get(Remotes.Names.CombatEvent)

	-- 3D-модели мечей (Look.ModelAssetId) грузим заранее, чтобы экипировка не ждала сеть.
	local looks = {}
	for _, weapon in Weapons.List do
		table.insert(looks, weapon.Look)
	end
	SwordBuilder.preload(looks)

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
