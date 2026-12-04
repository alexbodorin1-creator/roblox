--!nonstrict

-- Клиентская сторона боя: предсказание и отзывчивость.
--  * Локально повторяет правила сервера (КД, стамина, состояние), чтобы не слать
--    заведомо отклонённые запросы и сразу проигрывать VFX.
--  * Шлёт намерения на сервер; урон, i-frames и стамину считает только сервер.
--  * Физика рывка — на клиенте (персонаж принадлежит ему по сети).
--  * Раздаёт события подписчикам (анимации, VFX, HUD, камера) через CombatClient.subscribe.
--  * Спринт: намерение (Shift) уходит на сервер, локально предсказывается для FOV/анимации.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Combat = require(Config:WaitForChild("Combat"))
local Weapons = require(Config:WaitForChild("Weapons"))
local Enemies = require(Config:WaitForChild("Enemies"))
local Pvp = require(Config:WaitForChild("Pvp"))
local Hitbox = require(Shared:WaitForChild("Util"):WaitForChild("Hitbox"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local Kind = Remotes.CombatEventKind

local ATTACK_BUFFER = 0.2 -- клик чуть раньше КД запоминается и исполняется сам
local AUTO_AIM_EXTRA_RANGE = 3
local AUTO_AIM_ANGLE = 140
local BLOCK_RECONCILE_DELAY = 0.3 -- не верить старым снимкам сервера сразу после отправки BlockState

local player = Players.LocalPlayer
local WEAPON_ATTRIBUTE = "WeaponId" -- пишет CombatService (сервер)

local CombatClient = {}

-- Последний снимок сервера (стамина подменяется локальным предсказанием до следующего снимка).
CombatClient.stats = {
	Health = Combat.Player.BaseMaxHealth,
	MaxHealth = Combat.Player.BaseMaxHealth,
	Stamina = Combat.Player.BaseMaxStamina,
	MaxStamina = Combat.Player.BaseMaxStamina,
	State = "Idle",
}
CombatClient.blocking = false
CombatClient.weapon = Weapons.get(Weapons.DefaultId)

local listeners = {}
local remotes = {}

local comboIndex = 0
local nextAttackAt = 0
local comboExpiresAt = 0
local nextDashAt = 0
local dashingUntil = 0
local bufferedAttackUntil = 0
local blockHeld = false
local lastBlockSendAt = 0
local sprintHeld = false
local sprintActive = false -- локальное предсказание; сервер решает сам и тратит стамину
local comboGate: (() -> boolean)? = nil -- открыт ли буфер следующего удара (маркер ComboWindow)

local function now(): number
	return os.clock()
end

local function emit(event)
	for _, callback in listeners do
		task.spawn(callback, event)
	end
end

-- Подписка на все боевые события (серверные + локальные LocalSwing/LocalDash/BlockChanged/Denied).
function CombatClient.subscribe(callback: (any) -> ())
	table.insert(listeners, callback)
end

local function getCharacter()
	local character = player.Character
	if not character then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or humanoid.Health <= 0 then
		return nil
	end
	return character, humanoid, root
end

local function isStunned(): boolean
	return CombatClient.stats.State == "Stunned"
end

function CombatClient.isDashing(): boolean
	return now() < dashingUntil
end

local function deny(reason: string)
	emit({ kind = "Denied", reason = reason })
end

---------------------------------------------------------------------------
-- Атака
---------------------------------------------------------------------------

-- Направление удара: ближайший враг в разумном конусе камеры, иначе взгляд камеры.
local function computeAim(root: BasePart): Vector3
	local camera = Workspace.CurrentCamera
	local camLook = Hitbox.flatUnit(camera.CFrame.LookVector) or root.CFrame.LookVector
	local range = Hitbox.weaponRange(CombatClient.weapon) + AUTO_AIM_EXTRA_RANGE

	local best, bestDistance = nil, math.huge
	for _, model in CollectionService:GetTagged(Enemies.Tag) do
		local enemyRoot = model:FindFirstChild("HumanoidRootPart")
		local humanoid = model:FindFirstChildOfClass("Humanoid")
		if enemyRoot and humanoid and humanoid.Health > 0 then
			local pos = enemyRoot.Position
			if Hitbox.inCone(root.Position, camLook, pos, range, AUTO_AIM_ANGLE) then
				local d = (pos - root.Position).Magnitude
				if d < bestDistance then
					best, bestDistance = pos, d
				end
			end
		end
	end

	if best then
		return Hitbox.flatUnit(best - root.Position) or camLook
	end
	return camLook
end

local function performAttack(): boolean
	local character, _, root = getCharacter()
	if not character then
		return false
	end

	local weapon = CombatClient.weapon
	local t = now()

	local index = comboIndex + 1
	if t > comboExpiresAt or comboIndex >= #weapon.Combo then
		index = 1
	end
	local hit = weapon.Combo[index]

	if CombatClient.stats.Stamina < hit.StaminaCost then
		deny("NoStamina")
		return false
	end

	comboIndex = index
	nextAttackAt = t + hit.Recovery
	comboExpiresAt = if index >= #weapon.Combo then nextAttackAt else t + hit.Recovery + weapon.ComboWindow
	CombatClient.stats.Stamina -= hit.StaminaCost

	-- Разворачиваем персонажа к цели — физика наша, сервер увидит поворот.
	local aim = computeAim(root)
	root.CFrame = CFrame.lookAt(root.Position, root.Position + aim)

	emit({ kind = "LocalSwing", character = character, combo = index })
	remotes.attack:FireServer(aim)
	return true
end

-- AnimationController сообщает, открыто ли окно комбо (маркер ComboWindow в ассетном ударе).
function CombatClient.setComboGate(gate: () -> boolean)
	comboGate = gate
end

function CombatClient.requestAttack()
	if not getCharacter() then
		return
	end
	if isStunned() or CombatClient.isDashing() or CombatClient.blocking then
		return
	end
	if now() < nextAttackAt then
		-- Запоминаем клик: исполнится, когда КД закончится. Клики до маркера ComboWindow
		-- в треке удара игнорируются — защита от спама (без маркера буфер открыт весь удар).
		if comboGate == nil or comboGate() then
			bufferedAttackUntil = nextAttackAt + ATTACK_BUFFER
		end
		return
	end
	bufferedAttackUntil = 0
	performAttack()
end

---------------------------------------------------------------------------
-- Блок / парирование
---------------------------------------------------------------------------

local function setBlocking(value: boolean)
	if CombatClient.blocking == value then
		return
	end
	CombatClient.blocking = value
	lastBlockSendAt = now()
	remotes.block:FireServer(value)
	emit({ kind = "BlockChanged", blocking = value })
end

local function canRaiseBlock(): boolean
	return getCharacter() ~= nil
		and not isStunned()
		and not CombatClient.isDashing()
		and CombatClient.stats.Stamina >= Combat.Block.MinStaminaToRaise
end

function CombatClient.blockBegin()
	blockHeld = true
	bufferedAttackUntil = 0
	if canRaiseBlock() then
		setBlocking(true)
	end
end

function CombatClient.blockEnd()
	blockHeld = false
	setBlocking(false)
end

---------------------------------------------------------------------------
-- Рывок
---------------------------------------------------------------------------

local function applyDashVelocity(root: BasePart, direction: Vector3)
	local speed = Combat.Dash.Distance / Combat.Dash.Duration

	local attachment = Instance.new("Attachment")
	attachment.Name = "DashAttachment"
	attachment.Parent = root

	local velocity = Instance.new("LinearVelocity")
	velocity.Name = "DashVelocity"
	velocity.Attachment0 = attachment
	velocity.RelativeTo = Enum.ActuatorRelativeTo.World
	-- Плоскость XZ: гравитация по Y продолжает работать.
	velocity.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
	velocity.PrimaryTangentAxis = Vector3.xAxis
	velocity.SecondaryTangentAxis = Vector3.zAxis
	velocity.PlaneVelocity = Vector2.new(direction.X * speed, direction.Z * speed)
	velocity.MaxForce = 1e6
	velocity.Parent = root

	task.delay(Combat.Dash.Duration, function()
		velocity:Destroy()
		attachment:Destroy()
	end)
end

function CombatClient.requestDash()
	local character, humanoid, root = getCharacter()
	if not character then
		return
	end
	local t = now()
	if isStunned() or CombatClient.isDashing() then
		return
	end
	if t < nextDashAt then
		deny("Cooldown")
		return
	end
	if CombatClient.stats.Stamina < Combat.Dash.StaminaCost then
		deny("NoStamina")
		return
	end

	-- Направление движения, а если стоим — вперёд.
	local direction = Hitbox.flatUnit(humanoid.MoveDirection)
		or Hitbox.flatUnit(root.CFrame.LookVector)
		or Vector3.zAxis

	nextDashAt = t + Combat.Dash.Cooldown
	dashingUntil = t + Combat.Dash.Duration
	bufferedAttackUntil = 0
	CombatClient.stats.Stamina -= Combat.Dash.StaminaCost
	setBlocking(false) -- рывок отменяет блок (сервер делает то же)

	applyDashVelocity(root, direction)
	emit({ kind = "LocalDash", character = character, direction = direction })
	remotes.dash:FireServer(direction)
end

---------------------------------------------------------------------------
-- Спринт (LeftShift)
---------------------------------------------------------------------------

function CombatClient.setSprintHeld(held: boolean)
	if sprintHeld == held then
		return
	end
	sprintHeld = held
	remotes.sprint:FireServer(held)
end

-- Бежит ли персонаж сейчас (для анимации, FOV и HUD). Повторяет правила сервера.
function CombatClient.isSprinting(): boolean
	return sprintActive
end

local function updateSprint()
	local _, humanoid = getCharacter()
	local allowed = sprintHeld
		and humanoid ~= nil
		and humanoid.MoveDirection.Magnitude > 0.1
		and not CombatClient.blocking
		and not CombatClient.isDashing()
		and not isStunned()
		and now() >= nextAttackAt
	if allowed then
		local need = if sprintActive then 0.01 else Combat.Sprint.MinStaminaToStart
		allowed = CombatClient.stats.Stamina >= need
	end
	if sprintActive ~= allowed then
		sprintActive = allowed
		emit({ kind = "SprintChanged", sprinting = allowed })
	end
end

---------------------------------------------------------------------------
-- PvP (P / кнопка в HUD). Решение и все проверки — на сервере (PvpService).
---------------------------------------------------------------------------

function CombatClient.requestPvpToggle()
	local attrs = Pvp.Attributes
	local on = player:GetAttribute(attrs.Enabled) == true or player:GetAttribute(attrs.Pending) == true
	remotes.pvp:FireServer(not on)
end

function CombatClient.getDashCooldown(): number
	return math.max(nextDashAt - now(), 0)
end

---------------------------------------------------------------------------
-- Синхронизация с сервером
---------------------------------------------------------------------------

local function onStats(stats)
	if type(stats) ~= "table" then
		return
	end
	CombatClient.stats = stats

	-- Сервер опустил блок (кончилась стамина/пробитие) — подстраиваемся.
	if CombatClient.blocking and stats.State ~= "Blocking" and stats.State ~= "Dashing" then
		if now() - lastBlockSendAt > BLOCK_RECONCILE_DELAY then
			CombatClient.blocking = false
			emit({ kind = "BlockChanged", blocking = false })
		end
	end
end

local function onCombatEvent(event)
	if type(event) ~= "table" then
		return
	end

	if event.kind == Kind.AttackRejected then
		-- Рассинхрон комбо: начинаем серию заново.
		comboIndex = 0
		comboExpiresAt = 0
	elseif event.kind == Kind.DashRejected then
		dashingUntil = 0
	elseif event.kind == Kind.GuardBroken then
		CombatClient.blocking = false
		emit({ kind = "BlockChanged", blocking = false })
	end

	emit(event)
end

local function onStep()
	local t = now()
	updateSprint()

	-- Отложенный клик комбо.
	if bufferedAttackUntil > 0 and t >= nextAttackAt then
		if
			t <= bufferedAttackUntil
			and not CombatClient.blocking
			and not CombatClient.isDashing()
			and not isStunned()
		then
			performAttack()
		end
		bufferedAttackUntil = 0
	end

	-- ПКМ всё ещё зажата, а блок упал (после рывка/оглушения) — поднимаем снова.
	if
		blockHeld
		and not CombatClient.blocking
		and t - lastBlockSendAt > BLOCK_RECONCILE_DELAY
		and canRaiseBlock()
	then
		setBlocking(true)
	end
end

function CombatClient.init()
	remotes.attack = Remotes.get(Remotes.Names.AttackRequest)
	remotes.dash = Remotes.get(Remotes.Names.DashRequest)
	remotes.block = Remotes.get(Remotes.Names.BlockState)
	remotes.sprint = Remotes.get(Remotes.Names.SprintState)
	remotes.pvp = Remotes.get(Remotes.Names.PvpToggle)

	Remotes.get(Remotes.Names.CombatStats).OnClientEvent:Connect(onStats)
	Remotes.get(Remotes.Names.CombatEvent).OnClientEvent:Connect(onCombatEvent)

	player.CharacterAdded:Connect(function()
		comboIndex = 0
		nextAttackAt = 0
		comboExpiresAt = 0
		dashingUntil = 0
		bufferedAttackUntil = 0
		CombatClient.blocking = false
		blockHeld = false
		sprintActive = false
	end)

	-- Оружие в руках выбирает сервер (атрибут WeaponId); от него зависит предсказание комбо.
	local function syncWeapon()
		local id = player:GetAttribute(WEAPON_ATTRIBUTE)
		local weapon = Weapons.get(if type(id) == "string" then id else nil)
		if weapon ~= CombatClient.weapon then
			CombatClient.weapon = weapon
			comboIndex = 0
			comboExpiresAt = 0
		end
	end
	player:GetAttributeChangedSignal(WEAPON_ATTRIBUTE):Connect(syncWeapon)
	syncWeapon()

	RunService.RenderStepped:Connect(onStep)
end

return CombatClient
