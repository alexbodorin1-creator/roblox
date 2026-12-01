--!nonstrict

-- Процедурные анимации персонажей и меча (R15 и R6), без внешних Animation-ассетов.
--
-- Как это работает:
--  * У каждого персонажа (свой, чужие игроки, мобы) находятся суставы тела:
--    Motor6D (классический риг) ИЛИ AnimationConstraint (R15 после Avatar Joint Upgrade —
--    из-за него раньше двигался только меч). Плюс сварка меча SwordGrip.
--  * Каждый кадр в RunService.PreSimulation — ПОСЛЕ того, как Animator (Animate-скрипт)
--    записал Transform штатных анимаций — считается поза:
--      база (Stance / Sprint / Block / Stagger / Telegraph, веса на пружинах)
--      + дыхание + одноразовый клип (Slash1-3 / ParryFlash / Dash) с easing-кадрами.
--  * Поза пишется в Transform сустава поверх результата Animator: поворот задан вокруг
--    точки сустава в пространстве родительской детали, поэтому одни и те же числа
--    работают на R15 и R6. Animate перезапишет Transform в следующем кадре, а мы снова
--    наложим позу после него — конфликтов нет. Если Animator сустав не трогал,
--    используется его последнее значение (поза не накапливается).
--  * На суставах, которыми ведёт процедурка, штатная анимация приглушается (Override).
--  * Transform на клиенте не реплицируется, поэтому каждый клиент анимирует всех сам:
--    длительные состояния — из атрибутов персонажа (Blocking/Sprinting/Stunned,
--    у мобов AIState), разовые действия — из CombatEvent (Swing/DashPerformed/
--    ParryPerformed). Свой персонаж — по локальному предсказанию без задержки.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Anim = require(Config:WaitForChild("AnimationsConfig"))
local Enemies = require(Config:WaitForChild("Enemies"))
local Weapons = require(Config:WaitForChild("Weapons"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local SwordBuilder = require(Shared:WaitForChild("Util"):WaitForChild("SwordBuilder"))

local Kind = Remotes.CombatEventKind
local Attr = Remotes.CharacterAttributes

local player = Players.LocalPlayer

local JOINT_REFRESH_INTERVAL = 0.5
local ZERO = Vector3.zero

local RIGHT_ARM = { RShoulder = true, RElbow = true, RWrist = true }
local UPPER_BODY = { Waist = true, Neck = true, LShoulder = true, LElbow = true }
local LEGS = { RHip = true, LHip = true, RKnee = true, LKnee = true }
local BASE_STATES = { "Stance", "Sprint", "Block", "Stagger", "Telegraph" }

local AnimationController = {}

local CombatClient
local rigs = {} -- [Model] = rig
local clipJointCache = setmetatable({}, { __mode = "k" })

---------------------------------------------------------------------------
-- Утилиты
---------------------------------------------------------------------------

local function euler(deg: Vector3): CFrame
	return CFrame.fromEulerAnglesYXZ(math.rad(deg.X), math.rad(deg.Y), math.rad(deg.Z))
end

local function ease(alpha: number, style: Enum.EasingStyle?): number
	return TweenService:GetValue(math.clamp(alpha, 0, 1), style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
end

-- Пружина второго порядка (полунеявный Эйлер с подшагами для стабильности).
local function stepSpring(spring, target: number, params, dt: number)
	local omega = 2 * math.pi * params.Frequency
	local steps = math.max(math.ceil(dt * 120), 1)
	local h = dt / steps
	for _ = 1, steps do
		local accel = omega * omega * (target - spring.x) - 2 * params.Damping * omega * spring.v
		spring.v += accel * h
		spring.x += spring.v * h
	end
	spring.x = math.clamp(spring.x, 0, 1.3)
end

-- Все суставы, которые затрагивает клип (кэшируется на таблицу клипа).
local function clipJoints(clip)
	local cached = clipJointCache[clip]
	if cached then
		return cached
	end
	local set = {}
	for _, kf in clip.Keyframes do
		for joint in kf.Pose do
			set[joint] = true
		end
	end
	clipJointCache[clip] = set
	return set
end

---------------------------------------------------------------------------
-- Поиск суставов
---------------------------------------------------------------------------

-- Имя сустава в риге → ключ позы. Одинаково для Motor6D и AnimationConstraint.
local JOINT_NAMES = {
	Root = "Root", -- R15: LowerTorso
	RootJoint = "Root", -- R6: HumanoidRootPart → Torso
	Waist = "Waist",
	Neck = "Neck",
	RightShoulder = "RShoulder",
	["Right Shoulder"] = "RShoulder",
	RightElbow = "RElbow",
	RightWrist = "RWrist",
	LeftShoulder = "LShoulder",
	["Left Shoulder"] = "LShoulder",
	LeftElbow = "LElbow",
	RightHip = "RHip",
	["Right Hip"] = "RHip",
	LeftHip = "LHip",
	["Left Hip"] = "LHip",
	RightKnee = "RKnee",
	LeftKnee = "LKnee",
}

-- Кадр сустава в пространстве родительской детали (аналог C0).
local function jointFrame(inst: Instance): CFrame?
	if inst:IsA("Motor6D") then
		return if inst.Part0 and inst.Part1 then inst.C0 else nil
	elseif inst:IsA("AnimationConstraint") then
		local a0 = inst.Attachment0
		return a0 and a0.CFrame
	end
	return nil
end

local function isUsable(inst: Instance): boolean
	return (inst:IsA("Motor6D") or inst:IsA("AnimationConstraint")) and (inst :: any).Enabled ~= false
end

local function findJoints(model: Model)
	local joints = {}
	local sword = model:FindFirstChild(SwordBuilder.SwordName)
	for _, inst in model:GetDescendants() do
		local key = JOINT_NAMES[inst.Name]
		if key and isUsable(inst) and not (sword and inst:IsDescendantOf(sword)) then
			local frame = jointFrame(inst)
			local existing = joints[key]
			-- Если есть оба типа, AnimationConstraint главнее (Motor6D тогда — пустышка).
			if frame and (not existing or inst:IsA("AnimationConstraint")) then
				joints[key] = {
					inst = inst,
					kind = inst.ClassName,
					frame = frame,
					lastWritten = nil,
					lastAnim = CFrame.identity,
				}
			end
		end
	end
	return joints, model:FindFirstChild("UpperTorso") ~= nil
end

local function countJoints(joints): (number, string)
	local n, kind = 0, "—"
	for _, joint in joints do
		n += 1
		kind = joint.kind
	end
	return n, kind
end

local function jointsValid(rig): boolean
	for _, joint in rig.joints do
		if not joint.inst.Parent or not joint.inst:IsDescendantOf(rig.model) then
			return false
		end
	end
	return rig.joints.RShoulder ~= nil and rig.joints.Root ~= nil
end

local function nearlyEqual(a: CFrame, b: CFrame): boolean
	return (a.Position - b.Position).Magnitude < 1e-3
		and a.LookVector:Dot(b.LookVector) > 0.99999
		and a.UpVector:Dot(b.UpVector) > 0.99999
end

-- Наложить поворот rotDeg (в пространстве родителя) и сдвиг offset поверх анимации Animator.
-- Transform' = T(rot⁻¹·offset) · (rot⁻¹ · R · rot) · animTransform, где rot — поворот кадра сустава.
local function applyJoint(joint, rotDeg: Vector3, offset: Vector3, suppress: number)
	if joint.broken then
		return
	end
	local inst = joint.inst
	local current = inst.Transform
	-- Animator не трогал сустав в этом кадре → в Transform лежит наша прошлая запись.
	local anim = if joint.lastWritten and nearlyEqual(current, joint.lastWritten) then joint.lastAnim else current
	joint.lastAnim = anim

	if suppress > 0.001 then
		anim = anim:Lerp(CFrame.identity, math.clamp(suppress, 0, 1))
	end

	local rot = joint.frame.Rotation
	local result = CFrame.new(rot:VectorToObjectSpace(offset)) * rot:Inverse() * euler(rotDeg) * rot * anim
	local ok = pcall(function()
		inst.Transform = result
	end)
	if ok then
		joint.lastWritten = result
	else
		joint.broken = true
		warn(("[Анимации] не удалось записать Transform сустава %s (%s)"):format(inst.Name, inst.ClassName))
	end
end

-- Сварка меча (может появиться позже персонажа или пересоздаться).
local function findGrip(rig)
	local grip = rig.grip
	if grip and grip.weld.Parent and grip.weld:IsDescendantOf(rig.model) then
		return grip
	end
	rig.grip = nil
	rig.trail = nil

	local sword = rig.model:FindFirstChild(SwordBuilder.SwordName)
	local weld = sword and sword:FindFirstChild("SwordGrip")
	if not weld then
		return nil
	end
	local base = weld:GetAttribute("BaseC0")
	if typeof(base) ~= "CFrame" then
		base = weld.C0
	end
	rig.grip = {
		weld = weld,
		pivot = CFrame.new(base.Position.X, base.Position.Y, 0) * base.Rotation,
		blade = CFrame.new(0, 0, base.Position.Z),
	}
	rig.trail = sword:FindFirstChild("SwordTrail")
	return rig.grip
end

---------------------------------------------------------------------------
-- Регистрация персонажей
---------------------------------------------------------------------------

local function unregister(model: Model)
	local rig = rigs[model]
	if not rig then
		return
	end
	rigs[model] = nil
	for _, connection in rig.connections do
		connection:Disconnect()
	end
	if rig.trail then
		rig.trail.Enabled = false
	end
end

-- Оружие владельца рига (атрибут WeaponId от сервера), иначе базовое.
local function weaponOf(rig)
	local id = rig.owner and rig.owner:GetAttribute("WeaponId")
	return Weapons.get(if type(id) == "string" then id else nil)
end

local function spawnFallbackSword(rig)
	task.delay(Anim.FallbackSwordDelay, function()
		if rigs[rig.model] ~= rig or rig.model:FindFirstChild(SwordBuilder.SwordName) then
			return
		end
		local weapon = weaponOf(rig)
		rig.localSword = SwordBuilder.equip(rig.model, weapon.TrailColor, weapon.Look)
	end)
end

local function register(model: Model, owner: Player?, isEnemy: boolean)
	if rigs[model] then
		return
	end

	local humanoid = model:WaitForChild("Humanoid", 10)
	local root = model:WaitForChild("HumanoidRootPart", 10)
	if not humanoid or not root or not model.Parent then
		return
	end
	-- Ждём руку: у R15 детали появляются вместе с внешностью.
	local deadline = os.clock() + 5
	while not (model:FindFirstChild("RightUpperArm") or model:FindFirstChild("Torso")) do
		if os.clock() > deadline or not model.Parent then
			return
		end
		task.wait(0.1)
	end
	if rigs[model] or humanoid.Health <= 0 then
		return
	end

	local joints, isR15 = findJoints(model)
	if owner == player then
		local n, kind = countJoints(joints)
		print(("[Анимации] свой персонаж: %s, суставов %d (%s)"):format(if isR15 then "R15" else "R6", n, kind))
	end
	local rig = {
		model = model,
		owner = owner,
		isLocal = owner == player,
		isEnemy = isEnemy,
		humanoid = humanoid,
		root = root,
		joints = joints,
		isR15 = isR15,
		springs = {},
		clip = nil,
		breathPhase = math.random() * math.pi * 2,
		nextRefresh = os.clock() + JOINT_REFRESH_INTERVAL,
		connections = {},
	}
	for _, name in BASE_STATES do
		rig.springs[name] = { x = if name == "Stance" then 1 else 0, v = 0 }
	end
	rigs[model] = rig

	table.insert(
		rig.connections,
		humanoid.Died:Connect(function()
			unregister(model)
		end)
	)
	table.insert(
		rig.connections,
		model.AncestryChanged:Connect(function(_, parent)
			if not parent then
				unregister(model)
			end
		end)
	)
	-- Серверный меч пришёл после локальной заглушки — убираем заглушку.
	table.insert(
		rig.connections,
		model.ChildAdded:Connect(function(child)
			if child.Name == SwordBuilder.SwordName and rig.localSword and child ~= rig.localSword then
				rig.localSword:Destroy()
				rig.localSword = nil
			end
		end)
	)

	if not isEnemy then
		spawnFallbackSword(rig)
	end
end

---------------------------------------------------------------------------
-- Клипы
---------------------------------------------------------------------------

-- Запустить клип на персонаже. opts: { combo, direction }
function AnimationController.play(model: Model?, clipName: string, opts)
	local rig = model and rigs[model]
	local clip = Anim.Clips[clipName]
	if not rig or not clip then
		return
	end
	opts = opts or {}

	local extra = nil
	if clipName == "Dash" and opts.direction then
		-- Наклон корпуса в сторону рывка в локальных осях персонажа.
		local dir = rig.root.CFrame:VectorToObjectSpace(opts.direction)
		local forward = -dir.Z
		local side = dir.X
		extra = { Root = Vector3.new(-Anim.Dash.LeanForward * forward, 0, -Anim.Dash.LeanSide * side) }
	end

	local trailColor = nil
	if rig.isEnemy then
		trailColor = Anim.EnemyTrailColor
	elseif opts.combo then
		local weapon = weaponOf(rig)
		trailColor = if opts.combo >= #weapon.Combo then weapon.FinisherTrailColor else weapon.TrailColor
	end

	if rig.trail and rig.trailOn then
		rig.trail.Enabled = false
		rig.trailOn = false
	end
	rig.clip = {
		def = clip,
		start = os.clock(),
		extra = extra,
		trailColor = trailColor,
	}
end

-- Поза клипа в момент elapsed: таблица сустав → Vector3.
local function sampleClip(clip, elapsed: number, out)
	local kfs = clip.Keyframes
	local prev, nextKf = kfs[1], nil
	for i = 2, #kfs do
		if kfs[i].Time > elapsed then
			nextKf = kfs[i]
			break
		end
		prev = kfs[i]
	end

	local alpha = 0
	if nextKf then
		alpha = ease((elapsed - prev.Time) / math.max(nextKf.Time - prev.Time, 1e-3), nextKf.Easing)
	end

	for joint in clipJoints(clip) do
		local a = prev.Pose[joint] or ZERO
		if nextKf then
			local b = nextKf.Pose[joint] or ZERO
			out[joint] = a:Lerp(b, alpha)
		else
			out[joint] = a
		end
	end
end

local function clipWeight(clip, elapsed: number): number
	local fadeIn = if clip.FadeIn > 0 then elapsed / clip.FadeIn else 1
	local fadeOut = if clip.FadeOut > 0 then (clip.Duration - elapsed) / clip.FadeOut else 1
	return ease(math.min(fadeIn, fadeOut, 1), Enum.EasingStyle.Sine)
end

---------------------------------------------------------------------------
-- Основной цикл
---------------------------------------------------------------------------

local function readStates(rig)
	local model = rig.model
	if rig.isEnemy then
		local ai = model:GetAttribute(Attr.AIState)
		return {
			Stagger = ai == "Staggered",
			Telegraph = ai == "Telegraph",
		}
	end
	if rig.isLocal and CombatClient then
		return {
			Block = CombatClient.blocking,
			Sprint = CombatClient.isSprinting(),
			Stagger = CombatClient.stats.State == "Stunned",
		}
	end
	return {
		Block = model:GetAttribute(Attr.Blocking) == true,
		Sprint = model:GetAttribute(Attr.Sprinting) == true,
		Stagger = model:GetAttribute(Attr.Stunned) == true,
	}
end

local function setTrail(rig, on: boolean, color: Color3?)
	local trail = rig.trail
	if not trail then
		return
	end
	if on and color then
		trail.Color = ColorSequence.new(color)
	end
	if rig.trailOn ~= on then
		rig.trailOn = on
		trail.Enabled = on
	end
end

local function updateRig(rig, dt: number, now: number)
	-- Детали R15 могут пересоздаться при загрузке внешности — перепривязываемся.
	if now >= rig.nextRefresh then
		rig.nextRefresh = now + JOINT_REFRESH_INTERVAL
		if not jointsValid(rig) then
			rig.joints, rig.isR15 = findJoints(rig.model)
		end
	end
	local grip = findGrip(rig)

	-- 1. Веса базовых поз (эксклюзивные цели, плавный переход пружинами).
	local states = readStates(rig)
	local active = if states.Stagger
		then "Stagger"
		elseif states.Telegraph then "Telegraph"
		elseif states.Block then "Block"
		elseif states.Sprint then "Sprint"
		else "Stance"
	local w = {}
	local total = 0
	for _, name in BASE_STATES do
		local spring = rig.springs[name]
		stepSpring(spring, if name == active then 1 else 0, Anim.Springs[name], dt)
		w[name] = spring.x
		total += spring.x
	end
	local norm = 1 / math.max(total, 1)

	-- 2. Смешанная базовая поза.
	local pose = {}
	for _, name in BASE_STATES do
		local weight = w[name] * norm
		if weight > 0.001 then
			for joint, value in Anim.Poses[name] do
				pose[joint] = (pose[joint] or ZERO) + value * weight
			end
		end
	end

	-- 3. Дыхание (только в стойке).
	local breath = Anim.Breathing
	local b = math.sin(now * breath.Speed + rig.breathPhase) * w.Stance
	pose.Waist = (pose.Waist or ZERO) + Vector3.new(b * breath.Waist, 0, 0)
	pose.RShoulder = (pose.RShoulder or ZERO) + Vector3.new(b * breath.Shoulders, 0, 0)
	pose.LShoulder = (pose.LShoulder or ZERO) + Vector3.new(b * breath.Shoulders, 0, 0)
	pose.Grip = (pose.Grip or ZERO) + Vector3.new(b * breath.Grip, 0, 0)

	-- 4. Клип поверх базы.
	local clipW = 0
	local clipSet = nil
	local active_clip = rig.clip
	if active_clip then
		local elapsed = now - active_clip.start
		local def = active_clip.def
		if elapsed >= def.Duration then
			rig.clip = nil
			setTrail(rig, false)
		else
			clipW = clipWeight(def, elapsed)
			clipSet = clipJoints(def)
			local clipPose = {}
			sampleClip(def, elapsed, clipPose)
			if active_clip.extra then
				for joint, value in active_clip.extra do
					clipPose[joint] = (clipPose[joint] or ZERO) + value
				end
			end
			for joint, value in clipPose do
				pose[joint] = (pose[joint] or ZERO):Lerp(value, clipW)
			end
			if def.TrailStart then
				local on = elapsed >= def.TrailStart and elapsed <= (def.TrailEnd or def.Duration)
				setTrail(rig, on, active_clip.trailColor)
			end
		end
	end

	-- 5. Применение к суставам.
	local joints = rig.joints
	if not rig.isR15 and pose.Waist then
		-- У R6 нет талии: поворот верха тела уходит в корпус целиком (слабее).
		pose.Root = (pose.Root or ZERO) + pose.Waist * 0.6
	end

	local override = Anim.Override
	for name, joint in joints do
		local rot = pose[name] or ZERO
		local offset = if name == "Root" then (pose.RootOffset or ZERO) else ZERO

		-- Приглушаем штатную анимацию там, где ведёт процедурка.
		local suppress = 0
		local inClip = clipSet ~= nil and clipSet[name] == true
		if RIGHT_ARM[name] then
			suppress = math.max(
				w.Stance * norm * override.RightArmInStance,
				w.Sprint * norm * override.RightArmInSprint,
				w.Block * norm * override.RightArmInBlock,
				if inClip then clipW * override.ClipUpperBody else 0
			)
		elseif UPPER_BODY[name] then
			suppress = math.max(
				if name == "LShoulder" or name == "LElbow" then w.Block * norm else 0,
				if inClip then clipW * override.ClipUpperBody else 0
			)
		elseif LEGS[name] and inClip then
			suppress = clipW * override.ClipLegs
		end

		applyJoint(joint, rot, offset, suppress)
	end

	if grip then
		grip.weld.C0 = grip.pivot * euler(pose.Grip or ZERO) * grip.blade
	end
end

local function onPreSimulation(dt: number)
	local now = os.clock()
	dt = math.min(dt, 0.1)
	for model, rig in rigs do
		if model.Parent and rig.humanoid.Health > 0 then
			updateRig(rig, dt, now)
		end
	end
end

---------------------------------------------------------------------------
-- События боя → клипы
---------------------------------------------------------------------------

local function onCombatEvent(event)
	local kind = event.kind
	local myCharacter = player.Character

	if kind == "LocalSwing" then
		AnimationController.play(event.character, Anim.ComboClips[event.combo] or "Slash1", { combo = event.combo })
	elseif kind == Kind.Swing then
		if event.character ~= myCharacter then
			AnimationController.play(event.character, Anim.ComboClips[event.combo] or "Slash1", { combo = event.combo })
		end
	elseif kind == "LocalDash" then
		AnimationController.play(event.character, "Dash", { direction = event.direction })
	elseif kind == Kind.DashPerformed then
		if event.character ~= myCharacter then
			AnimationController.play(event.character, "Dash", { direction = event.direction })
		end
	elseif kind == Kind.ParryPerformed then
		AnimationController.play(event.character, "ParryFlash", {})
	end
end

function AnimationController.init(combatClient)
	CombatClient = combatClient
	combatClient.subscribe(onCombatEvent)

	local function watchPlayer(p: Player)
		p.CharacterAdded:Connect(function(character)
			register(character, p, false)
		end)
		if p.Character then
			task.spawn(register, p.Character, p, false)
		end
	end
	Players.PlayerAdded:Connect(watchPlayer)
	for _, p in Players:GetPlayers() do
		watchPlayer(p)
	end

	CollectionService:GetInstanceAddedSignal(Enemies.Tag):Connect(function(model)
		if model:IsA("Model") then
			register(model, nil, true)
		end
	end)
	for _, model in CollectionService:GetTagged(Enemies.Tag) do
		if model:IsA("Model") then
			task.spawn(register, model, nil, true)
		end
	end

	-- PreSimulation идёт после шага анимаций: Animate уже записал Transform.
	RunService.PreSimulation:Connect(onPreSimulation)
end

return AnimationController
