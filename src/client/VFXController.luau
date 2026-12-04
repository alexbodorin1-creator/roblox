--!nonstrict

-- Визуальные эффекты боя (только клиент, на урон не влияют).
-- Позы и след клинка — в AnimationController; тряска и FOV — в CameraController.
--  * замах: звук;
--  * попадание: белая вспышка цели, искра, микротряска камеры; искры-иглы оружия (Look.Vfx.HitSparks);
--  * блок: вспышка при ударе в блок (сам щит — ShieldController);
--  * парирование (у всех игроков): золотая вспышка персонажа, кольцо;
--  * рывок (у всех игроков): «послеобразы».

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local CollectionService = game:GetService("CollectionService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))
local Anim = require(Shared:WaitForChild("Config"):WaitForChild("AnimationsConfig"))

local Kind = Remotes.CombatEventKind
local player = Players.LocalPlayer

local SLASH_SOUND = "rbxasset://sounds/swordslash.wav"
local BLOCK_COLOR = Color3.fromRGB(90, 170, 255)
local PARRY_COLOR = Color3.fromRGB(255, 225, 120)
local HIT_COLOR = Color3.fromRGB(255, 255, 255)
local DASH_COLOR = Color3.fromRGB(120, 220, 255)

local VFXController = {}

local CameraController
local CombatClient

local function tween(instance: Instance, time: number, props)
	local t = TweenService:Create(
		instance,
		TweenInfo.new(time, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		props
	)
	t:Play()
	return t
end

local function playSound(parent: Instance, soundId: string, volume: number, speed: number)
	local sound = Instance.new("Sound")
	sound.SoundId = soundId
	sound.Volume = volume
	sound.PlaybackSpeed = speed
	sound.Parent = parent
	sound:Play()
	task.delay(3, function()
		sound:Destroy()
	end)
end

-- Расширяющаяся неоновая сфера (искра/кольцо).
local function burst(position: Vector3, color: Color3, fromSize: number, toSize: number, time: number)
	local part = Instance.new("Part")
	part.Shape = Enum.PartType.Ball
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.Color = color
	part.Transparency = 0.2
	part.Size = Vector3.one * fromSize
	part.Position = position
	part.Parent = Workspace
	tween(part, time, { Size = Vector3.one * toSize, Transparency = 1 })
	task.delay(time, function()
		part:Destroy()
	end)
end

-- Искры-иглы в точке попадания (Look.Vfx.HitSparks своего оружия): короткий выброс и уборка.
local function hitSparks(position: Vector3, cfg)
	local holder = Instance.new("Part")
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	holder.Transparency = 1
	holder.Size = Vector3.one * 0.2
	holder.Position = position
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	e.Color = ColorSequence.new(cfg.Color)
	e.LightEmission = 0.6
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(1, 0) })
	e.Squash = NumberSequence.new(-1.5) -- вытянутые «иглы» по направлению полёта
	e.Transparency = NumberSequence.new(0, 1)
	e.Lifetime = NumberRange.new(0.12, 0.22)
	e.Speed = NumberRange.new(cfg.Speed * 0.6, cfg.Speed)
	e.SpreadAngle = Vector2.new(70, 70)
	e.Acceleration = Vector3.new(0, -30, 0)
	e.Drag = 4
	e.Rate = 0
	e.Parent = holder
	holder.Parent = Workspace
	e:Emit(cfg.Count)
	task.delay(0.5, function()
		holder:Destroy()
	end)
end

local function flashModel(model: Instance, color: Color3, time: number)
	local h = Instance.new("Highlight")
	h.FillColor = color
	h.OutlineColor = color
	h.FillTransparency = 0.1
	h.OutlineTransparency = 0
	h.DepthMode = Enum.HighlightDepthMode.Occluded
	h.Parent = model
	tween(h, time, { FillTransparency = 1, OutlineTransparency = 1 })
	task.delay(time, function()
		h:Destroy()
	end)
end

local function rootPosition(model: Model?): Vector3?
	local root = model and model:FindFirstChild("HumanoidRootPart")
	return root and root.Position
end

local function swingSound(character: Model?, combo: number)
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root then
		playSound(root, SLASH_SOUND, 0.6, if combo >= 3 then 0.85 else 1 + combo * 0.05)
	end
end

-- Выброс молний у основания меча (Look.Vfx.BaseLightning), если они есть у оружия.
local function boltBurst(character: Model)
	local sword = character:FindFirstChild("Sword")
	local att = sword and sword:FindFirstChild("BaseLightningAtt")
	local e = att and att:FindFirstChild("BaseLightning")
	if e and e:IsA("ParticleEmitter") then
		e:Emit((e:GetAttribute("Burst") or 6) * 2)
	end
end

local function afterimages(character: Model)
	for _, part in character:GetChildren() do
		if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" and part.Transparency < 1 then
			local ghost = Instance.new("Part")
			ghost.Anchored = true
			ghost.CanCollide = false
			ghost.CanQuery = false
			ghost.CanTouch = false
			ghost.CastShadow = false
			ghost.Material = Enum.Material.Neon
			ghost.Color = DASH_COLOR
			ghost.Transparency = 0.5
			ghost.Size = part.Size
			ghost.CFrame = part.CFrame
			ghost.Parent = Workspace
			tween(ghost, 0.3, { Transparency = 1 })
			task.delay(0.3, function()
				ghost:Destroy()
			end)
		end
	end
end

local function onEvent(event)
	local kind = event.kind
	local myCharacter = player.Character
	local cam = Anim.Camera

	if kind == "LocalSwing" then
		swingSound(event.character, event.combo or 1)
	elseif kind == Kind.Swing then
		if event.character ~= myCharacter then
			swingSound(event.character, event.combo or 1)
		end
	elseif kind == Kind.Hit then
		local finisher = (event.combo or 1) >= 3
		if event.target then
			flashModel(event.target, HIT_COLOR, 0.15)
		end
		if event.position then
			burst(
				event.position + Vector3.new(0, 1, 0),
				if finisher then Color3.fromRGB(255, 190, 90) else HIT_COLOR,
				0.4,
				if finisher then 4 else 2.5,
				0.2
			)
		end
		local weapon = CombatClient and CombatClient.weapon
		local sparks = weapon and weapon.Look and weapon.Look.Vfx and weapon.Look.Vfx.HitSparks
		if sparks and event.position then
			hitSparks(event.position + Vector3.new(0, 1, 0), sparks)
		end
		CameraController.shake(if finisher then cam.FinisherShake else cam.HitShake)
	elseif kind == Kind.Blocked then
		if event.position then
			burst(event.position + Vector3.new(0, 1, 0), BLOCK_COLOR, 1, 4, 0.2)
		end
		CameraController.shake(0.15)
	elseif kind == Kind.ParryPerformed then
		-- Видят все игроки; для своего персонажа добавляем тряску и толчок FOV.
		if event.character then
			flashModel(event.character, PARRY_COLOR, 0.4)
		end
		local pos = event.position or rootPosition(event.character)
		if pos then
			burst(pos + Vector3.new(0, 1, 0), PARRY_COLOR, 1, 9, 0.35)
		end
		if event.character == myCharacter then
			CameraController.shake(0.4)
			CameraController.punch(-6)
		end
	elseif kind == Kind.GuardBroken then
		CameraController.shake(0.5)
	elseif kind == Kind.AttackParried then
		-- Ваш удар парировали в PvP: вы оглушены.
		if myCharacter then
			flashModel(myCharacter, PARRY_COLOR, 0.3)
		end
		CameraController.shake(0.45)
	elseif kind == Kind.Damaged then
		if myCharacter then
			flashModel(myCharacter, Color3.fromRGB(255, 60, 60), 0.25)
		end
		CameraController.shake(0.3)
	elseif kind == Kind.Dodged then
		if event.position then
			burst(event.position + Vector3.new(0, 1, 0), DASH_COLOR, 1, 5, 0.25)
		end
	elseif kind == Kind.TargetStaggered then
		if event.target then
			flashModel(event.target, PARRY_COLOR, 0.5)
		end
	elseif kind == "LocalDash" then
		if event.character then
			afterimages(event.character)
			boltBurst(event.character)
		end
		CameraController.punch(8)
	elseif kind == Kind.DashPerformed then
		if event.character and event.character ~= myCharacter then
			afterimages(event.character)
			boltBurst(event.character)
		end
	end
end

-- Мерцание неоновых деталей Glow с тегом SwordBuilder.FlickerTag (молнии модели):
-- раз в 50–110 мс случайная прозрачность, изредка — короткий провал (разряд «гаснет»).
local function startGlowFlicker()
	local tag = require(Shared:WaitForChild("Util"):WaitForChild("SwordBuilder")).FlickerTag
	task.spawn(function()
		while true do
			task.wait(0.05 + math.random() * 0.06)
			for _, part in CollectionService:GetTagged(tag) do
				if part:IsA("BasePart") then
					part.LocalTransparencyModifier = if math.random() < 0.12
						then 0.85
						else math.random() * 0.35
				end
			end
		end
	end)
end

function VFXController.init(combatClient, cameraController)
	CameraController = cameraController
	CombatClient = combatClient
	startGlowFlicker()
	combatClient.subscribe(onEvent)
end

return VFXController
