--!nonstrict

-- Анимации персонажей и мобов — только штатные Animation через Animator (без процедурки:
-- скрипты не пишут Transform/C0 суставов и сварки меча).
--
-- Треки, приоритеты, fade и скорости — AnimationsConfig (Loops / Actions); объекты Animation —
-- Util/AnimationLibrary (ReplicatedStorage.Animations). Неопубликованный трек (AnimationId = "")
-- молча пропускается или заменяется своим Fallback.
--
-- Кто что играет:
--  * Свой персонаж: клиент грузит треки в Animator и сам ведёт циклы по состоянию
--    (Idle / Walk / Run / Sprint / Block / Stagger) и действия по событиям (Slash1-3, Dash, Parry,
--    Equip). Треки своего персонажа Roblox реплицирует остальным игрокам.
--  * Чужие игроки: их треки приходят репликацией; здесь только ловим Animator.AnimationPlayed,
--    чтобы подписаться на маркеры и вести след клинка.
--  * Мобы (тег Enemies.Tag): каждый клиент играет треки локально на Animator моба —
--    циклы по скорости и атрибуту AIState (Telegraph / Staggered), удар EnemyChop по событию Swing.
--
-- Маркеры (AnimationsConfig.Markers) слушаются через GetMarkerReachedSignal:
--   HitStart/HitEnd — окно следа клинка (без маркеров — TrailStart/TrailEnd из конфига);
--   ComboWindow — открывает буфер следующего удара (CombatClient.setComboGate).

local CollectionService = game:GetService("CollectionService")
local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Util = Shared:WaitForChild("Util")
local Anim = require(Config:WaitForChild("AnimationsConfig"))
local Enemies = require(Config:WaitForChild("Enemies"))
local Weapons = require(Config:WaitForChild("Weapons"))
local Pvp = require(Config:WaitForChild("Pvp"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local SwordBuilder = require(Util:WaitForChild("SwordBuilder"))
local AnimLib = require(Util:WaitForChild("AnimationLibrary"))

local Kind = Remotes.CombatEventKind
local Attr = Remotes.CharacterAttributes
local MARKERS = Anim.Markers
local LOCO = Anim.Locomotion

local player = Players.LocalPlayer

local AnimationController = {}

local CombatClient
local rigs = {} -- [Model] = rig
local stateListeners = {}
local markerListeners = {}
local hitMarkerIds = {} -- [AnimationId] = true: у трека есть HitStart → след только по маркерам
local comboMarkerIds = {} -- [AnimationId] = true: у трека есть ComboWindow

-- Номер удара комбо по имени действия (Slash1 → 1 …).
local COMBO_INDEX = {}
for i, name in Anim.ComboClips do
	COMBO_INDEX[name] = i
	for _, set in Anim.WeaponSets do
		if set[name] then
			COMBO_INDEX[set[name]] = i
		end
	end
end
-- Имена рывка: общий и из наборов оружия.
local DASH_ACTIONS = { Dash = true }
for _, set in Anim.WeaponSets do
	if set.Dash then
		DASH_ACTIONS[set.Dash] = true
	end
end
local ATTACK_ACTIONS = table.clone(COMBO_INDEX)
ATTACK_ACTIONS.EnemyChop = true

local GROUNDED = {
	[Enum.HumanoidStateType.Running] = true,
	[Enum.HumanoidStateType.RunningNoPhysics] = true,
	[Enum.HumanoidStateType.Landed] = true,
}

local AIRBORNE = {
	[Enum.HumanoidStateType.Jumping] = true,
	[Enum.HumanoidStateType.Freefall] = true,
}

---------------------------------------------------------------------------
-- Треки
---------------------------------------------------------------------------

local function animatorOf(rig): Animator?
	local animator = rig.humanoid:FindFirstChildOfClass("Animator")
	if not animator and rig.isEnemy then
		-- У NPC без Animator создаём локальный: треки мобов и так играют только на этом клиенте.
		animator = Instance.new("Animator")
		animator.Parent = rig.humanoid
	end
	return animator
end

-- Трек набора оружия вместо базового: сперва набор класса стойки (Weapons[*].Stance), потом по Type.
-- Idle в безопасной зоне берёт IdleSafe набора, если он есть (спокойная поза вместо боевой).
local function forWeapon(rig, name: string): string
	if rig.isEnemy or not rig.owner then
		return name
	end
	local weapon = Weapons.get(rig.owner:GetAttribute("WeaponId"))
	if not weapon then
		return name
	end
	local key = name
	if name == "Idle" and rig.owner:GetAttribute(Pvp.Attributes.InSafeZone) == true then
		key = "IdleSafe"
	end
	for _, setName in { weapon.Stance, weapon.Type } do
		local set = setName and Anim.WeaponSets[setName]
		local mapped = set and (set[key] or set[name])
		if mapped then
			return mapped
		end
	end
	return name
end

-- Трек по имени из конфига (с учётом Fallback). Возвращает (track, реальное имя, описание) или nil.
-- Трек грузится один раз на риг; приоритет из конфига перекрывает выставленный в редакторе.
local function getTrack(rig, name: string)
	local realName, def = AnimLib.resolve(name)
	if not realName then
		return nil
	end
	local cached = rig.tracks[realName]
	if cached ~= nil then
		if cached then
			return cached, realName, def
		end
		return nil -- уже не загрузился раньше
	end
	local animator = animatorOf(rig)
	local animation = AnimLib.get(realName)
	if not animator or not animation then
		return nil
	end
	local ok, result = pcall(animator.LoadAnimation, animator, animation)
	if not ok then
		-- Один раз на трек: дальше этот трек считается недоступным, без спама.
		warn(
			("[Анимации] не удалось загрузить %s (%s): %s"):format(
				realName,
				def.AnimationId,
				tostring(result)
			)
		)
		rig.tracks[realName] = false
		return nil
	end
	result.Priority = def.Priority
	result.Looped = Anim.Loops[realName] ~= nil
	rig.tracks[realName] = result
	return result, realName, def
end

---------------------------------------------------------------------------
-- Действия и маркеры
---------------------------------------------------------------------------

local function emitMarker(rig, markerName: string, actionName: string)
	for _, callback in markerListeners do
		task.spawn(callback, rig.model, markerName, actionName)
	end
end

-- Эмиттеры оружия (Look.Vfx), которые выбрасывают пачку частиц (атрибут Burst) в начале каждого удара.
local BURST_ON_SWING = { BladeFire = true, BladeLightning = true, GuardLightning = true, GuardSparks = true }

-- VFX оружия на открытие/закрытие окна удара (это эффекты частиц, а не анимация суставов).
local function swingWindowVfx(trail: Trail, on: boolean)
	local sword = trail.Parent
	if on then
		-- блик на острие (Look.Vfx.TipGlint)
		local tip = trail.Attachment1
		local glint = tip and tip:FindFirstChild("TipGlint")
		if glint and glint:IsA("ParticleEmitter") then
			glint:Emit(glint:GetAttribute("Burst") or 3)
		end
		-- пламя/молнии по клинку (Look.Vfx.BladeFire и др.)
		if sword then
			for _, d in sword:GetDescendants() do
				if BURST_ON_SWING[d.Name] and d:IsA("ParticleEmitter") then
					d:Emit(d:GetAttribute("Burst") or 4)
				end
			end
		end
	end
	-- молнии у основания (Look.Vfx.BaseLightning): выброс на ударе; в режиме "Attack" — поток только в окне удара
	local base = sword and sword:FindFirstChild("BaseLightningAtt")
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

local function setTrail(rig, on: boolean, color: Color3?)
	local trail = rig.trail
	if not trail then
		rig.trailOn = false
		return
	end
	if on and color then
		trail.Color = ColorSequence.new(color)
	end
	if rig.trailOn == on then
		return
	end
	rig.trailOn = on
	trail.Enabled = on
	swingWindowVfx(trail, on)
end

local function releaseAction(rig, fade: number?)
	local action = rig.action
	if not action then
		return
	end
	rig.action = nil
	for _, connection in action.conns do
		connection:Disconnect()
	end
	-- Останавливаем только свои треки (свой персонаж, мобы); чужие игроки остановят свои сами.
	if fade and rig.drives and action.track.IsPlaying then
		action.track:Stop(fade)
	end
	setTrail(rig, false)
end

local function trailColorFor(rig, combo: number?): Color3?
	if rig.isEnemy then
		return Anim.EnemyTrailColor
	end
	if not combo then
		return nil
	end
	local weapon = Weapons.get(rig.owner and rig.owner:GetAttribute("WeaponId"))
	return if combo >= #weapon.Combo then weapon.FinisherTrailColor else weapon.TrailColor
end

-- Новое действие на риге: подписка на маркеры трека и состояние окна удара.
local function beginAction(rig, name: string, def, track: AnimationTrack, combo: number?)
	local action = {
		name = name,
		def = def,
		track = track,
		combo = combo,
		trailColor = trailColorFor(rig, combo),
		hitOpen = false,
		comboOpen = false,
		conns = {},
	}
	local id = def.AnimationId
	local function on(markerName: string, handler: () -> ())
		table.insert(
			action.conns,
			track:GetMarkerReachedSignal(markerName):Connect(function()
				if rig.action ~= action then
					return
				end
				handler()
				emitMarker(rig, markerName, name)
			end)
		)
	end
	on(MARKERS.HitStart, function()
		hitMarkerIds[id] = true
		action.hitOpen = true
	end)
	on(MARKERS.HitEnd, function()
		action.hitOpen = false
	end)
	on(MARKERS.ComboWindow, function()
		comboMarkerIds[id] = true
		action.comboOpen = true
	end)
	rig.action = action
	return action
end

-- Темп удара под оружие (AnimationsConfig.ComboSpeed): быстрое оружие машет быстрее.
local function comboSpeed(rig, combo: number?): number
	local cfg = Anim.ComboSpeed
	if not cfg.Enabled or not combo or rig.isEnemy then
		return 1
	end
	local weapon = Weapons.get(rig.owner and rig.owner:GetAttribute("WeaponId"))
	local hit = weapon.Combo[combo]
	local ref = Weapons.get(Weapons.DefaultId).Combo[combo]
	if not hit or not ref or hit.Recovery <= 0 then
		return 1
	end
	return math.clamp(ref.Recovery / hit.Recovery, cfg.Min, cfg.Max)
end

-- Сыграть действие на своём персонаже или мобе. false — трек не опубликован/не загрузился.
local function playAction(rig, name: string, combo: number?): boolean
	if not rig.drives or not rig.canAnimate then
		return false
	end
	local track, realName, def = getTrack(rig, forWeapon(rig, name))
	if not track then
		return false
	end
	releaseAction(rig, def.FadeIn)
	local speed = (def.Speed or 1) * comboSpeed(rig, combo)
	local startTime = def.StartTime or 0
	if track.IsPlaying then
		track:Stop(0) -- тот же удар подряд: перезапуск с начала
	end
	track:Play(def.FadeIn, 1, speed)
	if startTime > 0 and track.Length > 0 then
		track.TimePosition = math.min(startTime, track.Length)
	end
	local action = beginAction(rig, realName, def, track, combo)
	-- Мягкий выход: останавливаем с FadeOut чуть раньше конца, чтобы не было рывка в стойку.
	if track.Length > 0 then
		local playTime = math.max((track.Length - startTime) / speed - def.FadeOut, 0)
		task.delay(playTime, function()
			if rig.action == action and track.IsPlaying then
				track:Stop(def.FadeOut)
			end
		end)
	end
	return true
end

-- Чужой игрок запустил трек (репликация): если это действие из конфига — следим за ним.
local function onRemoteTrack(rig, track: AnimationTrack)
	local animation = track.Animation
	local name = animation and AnimLib.nameById(animation.AnimationId)
	local def = name and Anim.Actions[name]
	if not def then
		return
	end
	releaseAction(rig, nil)
	beginAction(rig, name, def, track, COMBO_INDEX[name])
end

---------------------------------------------------------------------------
-- Состояния и циклы
---------------------------------------------------------------------------

local function horizontalSpeed(rig): number
	local v = rig.root.AssemblyLinearVelocity
	return Vector3.new(v.X, 0, v.Z).Magnitude
end

local function readStates(rig)
	local model = rig.model
	if rig.isEnemy then
		local ai = model:GetAttribute(Attr.AIState)
		return { Stagger = ai == "Staggered", Telegraph = ai == "Telegraph" }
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

local function isGrounded(rig): boolean
	-- Состояние Humanoid надёжно только у своего персонажа; NPC и чужие считаем на земле.
	return not rig.isLocal or GROUNDED[rig.humanoid:GetState()] == true
end

local function isMoving(rig, speed: number): boolean
	if speed <= LOCO.MoveThreshold then
		return false
	end
	return not rig.isLocal or rig.humanoid.MoveDirection.Magnitude > 0.05
end

-- Состояние для API: Idle, Moving, Airborne, Blocking, Attacking, Dashing, Stunned.
local function computeState(rig, states, speed: number): string
	if states.Stagger then
		return "Stunned"
	end
	local action = rig.action and rig.action.name
	if action and DASH_ACTIONS[action] then
		return "Dashing"
	elseif action and ATTACK_ACTIONS[action] then
		return "Attacking"
	elseif states.Block then
		return "Blocking"
	elseif not isGrounded(rig) then
		return "Airborne"
	end
	return if isMoving(rig, speed) then "Moving" else "Idle"
end

-- Кандидаты цикла по порядку: играет первый опубликованный. В воздухе — Air из набора оружия
-- (двуручник), у остальных такого трека нет и прыжок/падение играет штатный Animate.
local function loopCandidates(rig, states, speed: number): { string }
	local list = {}
	if states.Stagger then
		table.insert(list, "Stagger")
	end
	if states.Telegraph then
		table.insert(list, "Telegraph")
	end
	if states.Block then
		-- Блок — цельная поза (Action2): держится и на ходу (замедленный шаг в защите).
		table.insert(list, "Block")
	end
	if not isGrounded(rig) then
		if AIRBORNE[rig.humanoid:GetState()] then
			table.insert(list, "Air")
		end
		return list
	end
	if not isMoving(rig, speed) then
		table.insert(list, "Idle")
	elseif states.Sprint then
		table.insert(list, "Sprint")
	else
		-- Гистерезис 1 стад/с, чтобы на границе Walk/Run циклы не мигали.
		local edge = LOCO.WalkMaxSpeed
			+ (if rig.loopWant == "Walk" then 1 elseif rig.loopWant == "Run" then -1 else 0)
		table.insert(list, if speed < edge then "Walk" else "Run")
	end
	return list
end

local function updateLoops(rig, states, speed: number, dt: number)
	local want, track, realName, def = nil, nil, nil, nil
	for _, candidate in loopCandidates(rig, states, speed) do
		track, realName, def = getTrack(rig, forWeapon(rig, candidate))
		if track then
			want = candidate
			break
		end
	end
	if realName ~= rig.loopName then
		if rig.loopTrack then
			local oldDef = AnimLib.def(rig.loopName)
			rig.loopTrack:Stop(if def then def.FadeIn else oldDef.FadeOut)
		end
		rig.loopTrack, rig.loopName, rig.loopSpeed = nil, nil, nil
		if track then
			track:Play(def.FadeIn, 1, 1)
			rig.loopTrack, rig.loopName = track, realName
		end
	end
	rig.loopWant = want

	-- Темп шага под фактическую скорость (Walk/Run/Sprint), плавно.
	local track_ = rig.loopTrack
	if not track_ then
		return
	end
	local cfg = want and LOCO[want]
	local target = if cfg then math.clamp(speed / cfg.RefSpeed, cfg.Min, cfg.Max) else 1
	local current = rig.loopSpeed or target
	current += (target - current) * math.min(1, LOCO.SpeedSmoothing * dt)
	if math.abs(current - (rig.loopSpeed or -1)) > 1e-3 then
		track_:AdjustSpeed(current)
	end
	rig.loopSpeed = current
end

-- След клинка: по маркерам HitStart/HitEnd, если они есть у трека, иначе по окну из конфига.
local function updateAction(rig)
	local action = rig.action
	if not action then
		return
	end
	local track = action.track
	if not track.IsPlaying then
		releaseAction(rig, nil)
		return
	end
	local def = action.def
	local on
	if hitMarkerIds[def.AnimationId] then
		on = action.hitOpen
	elseif def.TrailStart then
		local t = track.TimePosition
		on = t >= def.TrailStart and t <= (def.TrailEnd or track.Length)
	else
		on = false
	end
	setTrail(rig, on, action.trailColor)
end

local function refreshTrail(rig)
	local trail = rig.trail
	if trail and trail.Parent and trail:IsDescendantOf(rig.model) then
		return
	end
	local sword = rig.model:FindFirstChild(SwordBuilder.SwordName)
	rig.trail = sword and sword:FindFirstChild("SwordTrail")
	rig.trailOn = false
end

local function updateRig(rig, dt: number)
	refreshTrail(rig)
	local states = readStates(rig)
	local speed = horizontalSpeed(rig)

	if rig.drives and rig.canAnimate then
		updateLoops(rig, states, speed, dt)
	end
	updateAction(rig)

	local state = computeState(rig, states, speed)
	if state ~= rig.state then
		local old = rig.state
		rig.state = state
		if rig.isLocal then
			rig.model:SetAttribute("AnimState", state) -- локально, для отладки и других клиентских скриптов
		end
		for _, callback in stateListeners do
			task.spawn(callback, rig.model, state, old)
		end
	end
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
	releaseAction(rig, 0)
	if rig.drives then
		for _, track in rig.tracks do
			if track then
				track:Stop(0)
			end
		end
	end
end

local function spawnFallbackSword(rig)
	task.delay(Anim.FallbackSwordDelay, function()
		if rigs[rig.model] ~= rig or rig.model:FindFirstChild(SwordBuilder.SwordName) then
			return
		end
		local weapon = Weapons.get(rig.owner and rig.owner:GetAttribute("WeaponId"))
		-- Заглушка создаётся на клиенте: её видит только этот игрок. Настоящий меч ставит сервер
		-- (CombatService); как только он придёт, заглушка удаляется (ChildAdded в register).
		if rig.isLocal then
			warn(
				("[Оружие] серверный меч не пришёл за %d с — показана локальная заглушка, другие игроки её не видят"):format(
					Anim.FallbackSwordDelay
				)
			)
		end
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
	-- Ждём туловище: у R15 детали появляются вместе с внешностью.
	local deadline = os.clock() + 5
	while not (model:FindFirstChild("UpperTorso") or model:FindFirstChild("Torso")) do
		if os.clock() > deadline or not model.Parent then
			return
		end
		task.wait(0.1)
	end
	if rigs[model] or humanoid.Health <= 0 then
		return
	end

	local rig = {
		model = model,
		owner = owner,
		isLocal = owner == player,
		isEnemy = isEnemy,
		-- Треки этого рига ведёт этот клиент: свой персонаж и мобы (у чужих игроков — репликация).
		drives = owner == player or isEnemy,
		-- Анимации сделаны под R15; блочный запасной риг мобов и R6 остаются без них.
		canAnimate = model:FindFirstChild("UpperTorso") ~= nil,
		humanoid = humanoid,
		root = root,
		tracks = {},
		connections = {},
	}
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

	if rig.isLocal then
		-- Смена оружия (атрибут WeaponId от сервера) → Equip, если персонаж не занят.
		table.insert(
			rig.connections,
			owner:GetAttributeChangedSignal("WeaponId"):Connect(function()
				local state = rig.state
				if state ~= "Attacking" and state ~= "Dashing" and state ~= "Stunned" then
					playAction(rig, "Equip", nil)
				end
			end)
		)
	elseif not isEnemy then
		-- Чужой игрок: треки приходят репликацией — подписываемся на маркеры при старте.
		local animator = humanoid:FindFirstChildOfClass("Animator") or humanoid:WaitForChild("Animator", 5)
		if animator and rigs[model] == rig then
			table.insert(
				rig.connections,
				animator.AnimationPlayed:Connect(function(track)
					onRemoteTrack(rig, track)
				end)
			)
		end
	end
end

---------------------------------------------------------------------------
-- События боя → действия
---------------------------------------------------------------------------

local function onCombatEvent(event)
	local kind = event.kind
	local rig = event.character and rigs[event.character]
	if not rig then
		return
	end
	if kind == "LocalSwing" then
		local combo = event.combo or 1
		playAction(rig, Anim.ComboClips[combo] or Anim.ComboClips[1], combo)
	elseif kind == Kind.Swing then
		if rig.isEnemy then
			playAction(rig, "EnemyChop", nil)
		end
	elseif kind == "LocalDash" then
		playAction(rig, "Dash", nil)
	elseif kind == Kind.ParryPerformed then
		if rig.isLocal then
			playAction(rig, "Parry", nil)
		end
	end
end

---------------------------------------------------------------------------
-- Публичный API
---------------------------------------------------------------------------

-- Состояние персонажа: Idle / Moving / Airborne / Blocking / Attacking / Dashing / Stunned (nil — не отслеживается).
function AnimationController.getState(model: Model?): string?
	local rig = model and rigs[model]
	return rig and rig.state
end

-- callback(model, newState, oldState) — при каждой смене состояния любого персонажа.
function AnimationController.onStateChanged(callback: (Model, string, string?) -> ())
	table.insert(stateListeners, callback)
end

-- callback(model, markerName, actionName) — маркер HitStart/HitEnd/ComboWindow в действии.
function AnimationController.onMarker(callback: (Model, string, string) -> ())
	table.insert(markerListeners, callback)
end

-- Сыграть действие из AnimationsConfig.Actions на своём персонаже или мобе (для других скриптов).
function AnimationController.play(model: Model?, name: string): boolean
	local rig = model and rigs[model]
	return rig ~= nil and playAction(rig, name, COMBO_INDEX[name])
end

-- Открыт ли буфер следующего удара у своего персонажа: да, если удар не идёт, у трека нет
-- маркера ComboWindow или он уже прошёл.
function AnimationController.isComboWindowOpen(): boolean
	local rig = player.Character and rigs[player.Character]
	local action = rig and rig.action
	if not action or not action.combo or not comboMarkerIds[action.def.AnimationId] then
		return true
	end
	return action.comboOpen
end

function AnimationController.init(combatClient)
	CombatClient = combatClient
	combatClient.subscribe(onCombatEvent)
	if combatClient.setComboGate then
		combatClient.setComboGate(AnimationController.isComboWindowOpen)
	end
	-- Скачать опубликованные анимации заранее: без фриза на первом ударе.
	task.spawn(function()
		pcall(ContentProvider.PreloadAsync, ContentProvider, AnimLib.all())
	end)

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

	-- PreAnimation — до шага Animator: смена цикла и AdjustSpeed применяются в этом же кадре.
	RunService.PreAnimation:Connect(function(dt: number)
		dt = math.min(dt, 0.1)
		for model, rig in rigs do
			if model.Parent and rig.humanoid.Health > 0 then
				updateRig(rig, dt)
			end
		end
	end)
end

return AnimationController
