--!nonstrict

-- Процедурные анимации персонажей и меча (R15 и R6) + ассетные удары игроков.
--
-- Ассетные клипы (AnimationsConfig.AssetClips, например Slash1 = Sword_Slash1): у игроков
-- с R15 удар играет Animation через Animator (трек реплицируется сам), а процедурка на время
-- трека отдаёт ему суставы по track.WeightCurrent. Мобы, R6 и незагрузившийся ассет —
-- процедурный клип с тем же именем.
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
	return TweenService:GetValue(
		math.clamp(alpha, 0, 1),
		style or Enum.EasingStyle.Quad,
		Enum.EasingDirection.Out
	)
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
	local anim = if joint.lastWritten and nearlyEqual(current, joint.lastWritten)
		then joint.lastAnim
		else current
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
		warn(
			("[Анимации] не удалось записать Transform сустава %s (%s)"):format(
				inst.Name,
				inst.ClassName
			)
		)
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
	-- SwordBuilder пишет разложение C0 = GripPivot * поворот анимации * GripBlade (свой хват оружия);
	-- для старых сварок — разбор BaseC0.
	local pivot, bladeCf = weld:GetAttribute("GripPivot"), weld:GetAttribute("GripBlade")
	if typeof(pivot) ~= "CFrame" or typeof(bladeCf) ~= "CFrame" then
		pivot = CFrame.new(base.Position.X, base.Position.Y, 0) * base.Rotation
		bladeCf = CFrame.new(0, 0, base.Position.Z)
	end
	rig.grip = {
		weld = weld,
		pivot = pivot,
		blade = bladeCf,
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
	if rig.assetTracks then
		for _, track in rig.assetTracks do
			track:Stop(0)
		end
	end
	rig.loopTrack, rig.loopName = nil, nil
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
		print(
			("[Анимации] свой персонаж: %s, суставов %d (%s)"):format(
				if isR15 then "R15" else "R6",
				n,
				kind
			)
		)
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
	-- Заранее грузим ассетные удары своего персонажа, чтобы первый удар не ушёл в запасной клип.
	if rig.isLocal and isR15 then
		task.spawn(function()
			local all = table.clone(Anim.AssetClips)
			for loopName, def in Anim.AssetLoops do
				all["Loop_" .. loopName] = def
			end
			for clipName, def in all do
				local track = AnimationController.preloadAsset(rig, clipName, def)
				if track then
					local loadDeadline = os.clock() + 10
					while track.Length <= 0 and os.clock() < loadDeadline and rigs[model] == rig do
						task.wait(0.2)
					end
					if track.Length <= 0 then
						warn(
							("[Анимации] ассет %s (%s) не загрузился — используется процедурный клип"):format(
								clipName,
								def.AnimationId
							)
						)
					end
				end
			end
		end)
	end
end

---------------------------------------------------------------------------
-- Клипы
---------------------------------------------------------------------------

-- Ассетные клипы (Animation через Animator), см. AnimationsConfig.AssetClips.
local assetJointSets = {}
for name, def in Anim.AssetClips do
	local set = {}
	for _, joint in def.Joints do
		set[joint] = true
	end
	assetJointSets[name] = set
end

local function animatorOf(rig): Animator?
	return rig.humanoid:FindFirstChildOfClass("Animator")
end

-- Трек ассета для своего персонажа (грузится один раз на риг). def — AssetClip или AssetLoop.
local function loadAssetTrack(rig, clipName: string, def: { AnimationId: string }): AnimationTrack?
	rig.assetTracks = rig.assetTracks or {}
	local track = rig.assetTracks[clipName]
	if track then
		return track
	end
	local animator = animatorOf(rig)
	if not animator then
		return nil
	end
	local animation = Instance.new("Animation")
	animation.AnimationId = def.AnimationId
	local ok, result = pcall(function()
		return animator:LoadAnimation(animation)
	end)
	if not ok then
		warn(
			("[Анимации] не удалось загрузить %s (%s): %s"):format(
				clipName,
				def.AnimationId,
				tostring(result)
			)
		)
		return nil
	end
	rig.assetTracks[clipName] = result
	return result
end
AnimationController.preloadAsset = loadAssetTrack

-- Реплицированный трек чужого игрока с нужным AnimationId.
local function findPlayingTrack(rig, animationId: string): AnimationTrack?
	local animator = animatorOf(rig)
	if not animator then
		return nil
	end
	for _, track in animator:GetPlayingAnimationTracks() do
		local animation = track.Animation
		if animation and animation.AnimationId == animationId then
			return track
		end
	end
	return nil
end

local function stopAsset(rig, fade: number)
	local asset = rig.asset
	if not asset then
		return
	end
	rig.asset = nil
	if rig.isLocal and asset.track and asset.track.IsPlaying then
		asset.track:Stop(fade)
	end
	if rig.trail and rig.trailOn then
		rig.trail.Enabled = false
		rig.trailOn = false
	end
end

-- Свой персонаж — запускаем трек (он реплицируется сам). Чужой — ждём реплицированный трек.
-- false → ассет недоступен, играть процедурный клип.
local function startAsset(rig, clipName: string, def, trailColor: Color3?, opts): boolean
	if rig.isEnemy or not rig.isR15 then
		return false
	end
	local asset = {
		name = clipName,
		def = def,
		joints = assetJointSets[clipName],
		trailColor = trailColor,
		opts = opts,
		token = {},
	}
	if rig.isLocal then
		local track = loadAssetTrack(rig, clipName, def)
		-- Length = 0 → ассет ещё не загрузился (или нет доступа): этот удар процедурный.
		if not track or track.Length <= 0 then
			return false
		end
		stopAsset(rig, def.FadeIn)
		track:Play(def.FadeIn, 1, def.Speed)
		track.TimePosition = math.min(def.StartTime, track.Length)
		asset.track = track
		local token = asset.token
		local playTime = math.max((track.Length - def.StartTime) / def.Speed - def.FadeOut, 0)
		task.delay(playTime, function()
			if rig.asset and rig.asset.token == token and track.IsPlaying then
				track:Stop(def.FadeOut)
			end
		end)
	else
		stopAsset(rig, def.FadeIn)
		asset.waitUntil = os.clock() + Anim.AssetRemoteWait
	end
	rig.clip = nil
	if rig.trail and rig.trailOn then
		rig.trail.Enabled = false
		rig.trailOn = false
	end
	rig.asset = asset
	return true
end

-- Запустить клип на персонаже. opts: { combo, direction, procedural }
function AnimationController.play(model: Model?, clipName: string, opts)
	local rig = model and rigs[model]
	local clip = Anim.Clips[clipName]
	if not rig or not clip then
		return
	end
	opts = opts or {}

	local trailColor = nil
	if rig.isEnemy then
		trailColor = Anim.EnemyTrailColor
	elseif opts.combo then
		local weapon = weaponOf(rig)
		trailColor = if opts.combo >= #weapon.Combo then weapon.FinisherTrailColor else weapon.TrailColor
	end

	local assetDef = Anim.AssetClips[clipName]
	if assetDef and not opts.procedural and startAsset(rig, clipName, assetDef, trailColor, opts) then
		return
	end
	-- Любой процедурный клип прерывает ассетный.
	stopAsset(rig, 0.08)

	local extra = nil
	if clipName == "Dash" and opts.direction then
		-- Наклон корпуса в сторону рывка в локальных осях персонажа.
		local dir = rig.root.CFrame:VectorToObjectSpace(opts.direction)
		local forward = -dir.Z
		local side = dir.X
		extra = { Root = Vector3.new(-Anim.Dash.LeanForward * forward, 0, -Anim.Dash.LeanSide * side) }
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

---------------------------------------------------------------------------
-- Зацикленные ассеты базовых состояний (AnimationsConfig.AssetLoops)
---------------------------------------------------------------------------

local loopIds = {}
for _, def in Anim.AssetLoops do
	loopIds[def.AnimationId] = true
end

local GROUNDED = {
	[Enum.HumanoidStateType.Running] = true,
	[Enum.HumanoidStateType.RunningNoPhysics] = true,
	[Enum.HumanoidStateType.Landed] = true,
}

local function horizontalSpeed(rig): number
	local v = rig.root.AssemblyLinearVelocity
	return Vector3.new(v.X, 0, v.Z).Magnitude
end

-- Какой цикл должен звучать сейчас (nil — никакой).
local function desiredLoop(rig, states): string?
	if states.Stagger or not GROUNDED[rig.humanoid:GetState()] then
		return nil
	end
	local moving = rig.humanoid.MoveDirection.Magnitude > 0.05
		and horizontalSpeed(rig) > Anim.RunLoop.MoveThreshold
	if states.Block then
		return if moving then nil else "Block"
	end
	return if moving then "Run" else "Idle"
end

-- Ведёт циклы своего персонажа; возвращает суммарный вес звучащих циклов (0..1).
-- У чужих игроков циклы приходят репликацией — только меряем их вес.
local function updateLoops(rig, states): number
	if rig.isEnemy or not rig.isR15 then
		return 0
	end
	if not rig.isLocal then
		local animator = animatorOf(rig)
		if not animator then
			return 0
		end
		local total = 0
		for _, track in animator:GetPlayingAnimationTracks() do
			local animation = track.Animation
			if animation and loopIds[animation.AnimationId] then
				total += track.WeightCurrent
			end
		end
		return math.min(total, 1)
	end

	local loops = Anim.AssetLoops
	local want = desiredLoop(rig, states)
	if want ~= rig.loopName then
		if rig.loopTrack then
			local fade = if want then loops[want].FadeIn else loops[rig.loopName].FadeOut
			rig.loopTrack:Stop(fade)
		end
		rig.loopTrack, rig.loopName = nil, nil
		if want then
			local def = loops[want]
			local track = loadAssetTrack(rig, "Loop_" .. want, def)
			-- Не загрузился — пробуем на следующем кадре, пока работает процедурная поза.
			if track and track.Length > 0 then
				track.Looped = true
				track:Play(def.FadeIn, 1, 1)
				rig.loopTrack, rig.loopName = track, want
			end
		end
	end
	if rig.loopName == "Run" and rig.loopTrack then
		local cfg = Anim.RunLoop
		rig.loopTrack:AdjustSpeed(math.clamp(horizontalSpeed(rig) / cfg.RefSpeed, cfg.MinSpeed, cfg.MaxSpeed))
	end

	local total = 0
	if rig.assetTracks then
		for name in loops do
			local track = rig.assetTracks["Loop_" .. name]
			if track and track.IsPlaying then
				total += track.WeightCurrent
			end
		end
	end
	return math.min(total, 1)
end

-- Эмиттеры оружия (Look.Vfx), которые выбрасывают пачку частиц (атрибут Burst) в начале каждого удара.
local BURST_ON_SWING = { BladeFire = true, BladeLightning = true, GuardLightning = true, GuardSparks = true }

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
		-- блик на острие (Look.Vfx.TipGlint) — один выброс в начале удара
		if on then
			local tip = trail.Attachment1
			local glint = tip and tip:FindFirstChild("TipGlint")
			if glint and glint:IsA("ParticleEmitter") then
				glint:Emit(glint:GetAttribute("Burst") or 3)
			end
		end
		-- пламя по клинку (Look.Vfx.BladeFire): выброс на каждый удар
		if on and trail.Parent then
			for _, d in trail.Parent:GetDescendants() do
				if BURST_ON_SWING[d.Name] and d:IsA("ParticleEmitter") then
					d:Emit(d:GetAttribute("Burst") or 4)
				end
			end
		end
		-- молнии у основания (Look.Vfx.BaseLightning): выброс на ударе; в режиме "Attack" — поток только в окне удара
		local base = trail.Parent and trail.Parent:FindFirstChild("BaseLightningAtt")
		local bolt = base and base:FindFirstChild("BaseLightning")
		if bolt and bolt:IsA("ParticleEmitter") then
			if bolt:GetAttribute("Mode") == "Attack" then
				bolt.Enabled = on
			end
			if on then
				bolt:Emit(bolt:GetAttribute("Burst") or 6)
			end
		end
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

	-- 3b. Зацикленный ассет (стойка / бег / блок) вытесняет процедурную базу по весу трека.
	local loopW = updateLoops(rig, states)
	local baseK = 1 - loopW
	if loopW > 0 then
		for joint, value in pose do
			pose[joint] = value * baseK
		end
	end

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

	-- 4b. Ассетный клип (Animator): его суставы процедурка отдаёт по весу трека.
	local assetW = 0
	local assetSet = nil
	local asset = rig.asset
	if asset then
		local track = asset.track
		if not track then
			-- Чужой игрок: ждём, пока реплицируется его трек.
			track = findPlayingTrack(rig, asset.def.AnimationId)
			if track then
				asset.track = track
			elseif now > asset.waitUntil then
				-- Трек так и не пришёл (у владельца ассет не загрузился) — показываем процедурный.
				rig.asset = nil
				local opts = table.clone(asset.opts or {})
				opts.procedural = true
				AnimationController.play(rig.model, asset.name, opts)
			end
		end
		if track and rig.asset == asset then
			local weight = track.WeightCurrent
			if weight > 0.001 then
				assetW = math.clamp(weight, 0, 1)
				assetSet = asset.joints
				local t = track.TimePosition
				setTrail(
					rig,
					track.IsPlaying and t >= asset.def.TrailStart and t <= asset.def.TrailEnd,
					asset.trailColor
				)
			elseif not track.IsPlaying then
				rig.asset = nil
				setTrail(rig, false)
			end
		end
	end
	if assetW > 0 then
		-- Хват меча — базовый (анимация сделана под клинок по −Z кисти).
		pose.Grip = (pose.Grip or ZERO) * (1 - assetW)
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
		-- Под ассетом: ни своей позы, ни приглушения Animator (иначе трек «съедается»).
		local keep = if assetSet and assetSet[name] then 1 - assetW else 1

		-- Приглушаем штатную анимацию там, где ведёт процедурка.
		local suppress = 0
		local inClip = clipSet ~= nil and clipSet[name] == true
		if RIGHT_ARM[name] then
			-- Базовые позы приглушают Animator только пока цикл-ассет не звучит (baseK).
			suppress = math.max(
				w.Stance * norm * override.RightArmInStance * baseK,
				w.Sprint * norm * override.RightArmInSprint * baseK,
				w.Block * norm * override.RightArmInBlock * baseK,
				if inClip then clipW * override.ClipUpperBody else 0
			)
		elseif UPPER_BODY[name] then
			suppress = math.max(
				if name == "LShoulder" or name == "LElbow" then w.Block * norm * baseK else 0,
				if inClip then clipW * override.ClipUpperBody else 0
			)
		elseif LEGS[name] and inClip then
			suppress = clipW * override.ClipLegs
		end

		if keep < 1 then
			rot *= keep
			offset *= keep
			suppress *= keep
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
		AnimationController.play(
			event.character,
			Anim.ComboClips[event.combo] or "Slash1",
			{ combo = event.combo }
		)
	elseif kind == Kind.Swing then
		if event.character ~= myCharacter then
			AnimationController.play(
				event.character,
				Anim.ComboClips[event.combo] or "Slash1",
				{ combo = event.combo }
			)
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
