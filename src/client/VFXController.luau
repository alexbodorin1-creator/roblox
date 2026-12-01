--!nonstrict

-- Визуальный отклик боя (только клиент, на урон не влияет):
--  * замах: процедурная анимация плеча + след клинка + звук;
--  * попадание: белая вспышка цели, искра, лёгкая тряска камеры;
--  * блок: синий контур персонажа; парирование: золотая вспышка, кольцо, толчок FOV;
--  * рывок: «послеобразы» и толчок FOV.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))
local Weapons = require(Shared:WaitForChild("Config"):WaitForChild("Weapons"))

local Kind = Remotes.CombatEventKind
local player = Players.LocalPlayer

local SLASH_SOUND = "rbxasset://sounds/swordslash.wav"
local BLOCK_COLOR = Color3.fromRGB(90, 170, 255)
local PARRY_COLOR = Color3.fromRGB(255, 225, 120)
local HIT_COLOR = Color3.fromRGB(255, 255, 255)
local DASH_COLOR = Color3.fromRGB(120, 220, 255)

-- Позы плеча на каждый удар: { замах, удар, время замаха, время удара }.
-- Углы относительные к исходному C0 сустава (pitch, yaw, roll в градусах).
local SWING_POSES = {
	{ windup = { 100, 0, 70 }, strike = { 80, 0, -60 }, windupTime = 0.07, strikeTime = 0.12 },
	{ windup = { 80, 0, -60 }, strike = { 100, 0, 70 }, windupTime = 0.07, strikeTime = 0.12 },
	{ windup = { 170, 0, 0 }, strike = { 20, 0, 0 }, windupTime = 0.12, strikeTime = 0.14 },
}
local RETURN_TIME = 0.2

local VFXController = {}

local baseC0 = setmetatable({}, { __mode = "k" })
local activeSwing = setmetatable({}, { __mode = "k" })
local shakeIntensity = 0
local blockHighlight: Highlight? = nil
local defaultFov = 70

local function angles(deg): CFrame
	return CFrame.Angles(math.rad(deg[1]), math.rad(deg[2]), math.rad(deg[3]))
end

local function findShoulder(character: Model): Motor6D?
	local upperArm = character:FindFirstChild("RightUpperArm")
	if upperArm then
		return upperArm:FindFirstChild("RightShoulder")
	end
	local torso = character:FindFirstChild("Torso")
	return torso and torso:FindFirstChild("Right Shoulder")
end

local function tween(instance: Instance, time: number, props, style: Enum.EasingStyle?)
	local t = TweenService:Create(
		instance,
		TweenInfo.new(time, style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		props
	)
	t:Play()
	return t
end

function VFXController.shake(amount: number)
	shakeIntensity = math.max(shakeIntensity, amount)
end

local function fovPunch(delta: number)
	local camera = Workspace.CurrentCamera
	camera.FieldOfView = defaultFov + delta
	tween(camera, 0.25, { FieldOfView = defaultFov })
end

local function playSound(parent: Instance, soundId: string, volume: number, speed: number)
	local sound = Instance.new("Sound")
	sound.SoundId = soundId
	sound.Volume = volume
	sound.PlaybackSpeed = speed
	sound.Parent = parent
	sound:Play()
	sound.Ended:Once(function()
		sound:Destroy()
	end)
	task.delay(3, function()
		if sound.Parent then
			sound:Destroy()
		end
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

---------------------------------------------------------------------------

function VFXController.playSwing(character: Model, combo: number)
	if not character or not character.Parent then
		return
	end
	local pose = SWING_POSES[combo] or SWING_POSES[1]

	local sword = character:FindFirstChild("Sword")
	local trail = sword and sword:FindFirstChild("SwordTrail")
	if trail and character == player.Character then
		local weapon = Weapons.get(Weapons.DefaultId)
		local color = if combo >= #weapon.Combo then weapon.FinisherTrailColor else weapon.TrailColor
		trail.Color = ColorSequence.new(color)
	end

	local shoulder = findShoulder(character)
	local swingId = {}
	activeSwing[character] = swingId

	if shoulder then
		local base = baseC0[shoulder]
		if not base then
			base = shoulder.C0
			baseC0[shoulder] = base
		end

		tween(shoulder, pose.windupTime, { C0 = base * angles(pose.windup) })
		task.delay(pose.windupTime, function()
			if activeSwing[character] ~= swingId then
				return
			end
			if trail then
				trail.Enabled = true
			end
			tween(shoulder, pose.strikeTime, { C0 = base * angles(pose.strike) }, Enum.EasingStyle.Back)
			task.delay(pose.strikeTime, function()
				if trail then
					trail.Enabled = false
				end
				if activeSwing[character] == swingId then
					tween(shoulder, RETURN_TIME, { C0 = base })
				end
			end)
		end)
	elseif trail then
		trail.Enabled = true
		task.delay(pose.windupTime + pose.strikeTime, function()
			trail.Enabled = false
		end)
	end

	local root = character:FindFirstChild("HumanoidRootPart")
	if root then
		playSound(root, SLASH_SOUND, 0.6, if combo >= 3 then 0.85 else 1 + combo * 0.05)
	end
end

local function onHit(event)
	if event.target then
		flashModel(event.target, HIT_COLOR, 0.15)
	end
	if event.position then
		local big = (event.combo or 1) >= 3
		burst(event.position + Vector3.new(0, 1, 0), if big then Color3.fromRGB(255, 190, 90) else HIT_COLOR, 0.4, if big then 4 else 2.5, 0.2)
	end
	VFXController.shake(if (event.combo or 1) >= 3 then 0.35 else 0.15)
end

local function setBlockVisual(on: boolean)
	local character = player.Character
	if on and character then
		if not blockHighlight then
			blockHighlight = Instance.new("Highlight")
			blockHighlight.Name = "BlockIndicator"
			blockHighlight.FillColor = BLOCK_COLOR
			blockHighlight.OutlineColor = BLOCK_COLOR
			blockHighlight.FillTransparency = 0.85
			blockHighlight.OutlineTransparency = 0.1
		end
		blockHighlight.Parent = character
		blockHighlight.Enabled = true
	elseif blockHighlight then
		blockHighlight.Enabled = false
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

	if kind == "LocalSwing" then
		VFXController.playSwing(event.character, event.combo)
	elseif kind == Kind.Swing then
		-- Свой замах уже проигран локально без задержки.
		if event.character ~= myCharacter then
			VFXController.playSwing(event.character, event.combo)
		end
	elseif kind == Kind.Hit then
		onHit(event)
	elseif kind == "BlockChanged" then
		setBlockVisual(event.blocking)
	elseif kind == Kind.Blocked then
		if event.position then
			burst(event.position + Vector3.new(0, 1, 0), BLOCK_COLOR, 1, 4, 0.2)
		end
		VFXController.shake(0.15)
	elseif kind == Kind.Parried then
		if myCharacter then
			flashModel(myCharacter, PARRY_COLOR, 0.4)
		end
		if event.position then
			burst(event.position + Vector3.new(0, 1, 0), PARRY_COLOR, 1, 9, 0.35)
		end
		VFXController.shake(0.4)
		fovPunch(-6)
	elseif kind == Kind.GuardBroken then
		setBlockVisual(false)
		VFXController.shake(0.5)
	elseif kind == Kind.Damaged then
		if myCharacter then
			flashModel(myCharacter, Color3.fromRGB(255, 60, 60), 0.25)
		end
		VFXController.shake(0.3)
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
		end
		fovPunch(8)
	end
end

function VFXController.init(combatClient)
	defaultFov = Workspace.CurrentCamera.FieldOfView
	combatClient.subscribe(onEvent)

	player.CharacterAdded:Connect(function()
		blockHighlight = nil
	end)

	-- Тряска камеры поверх штатной камеры.
	RunService:BindToRenderStep("CombatCameraShake", Enum.RenderPriority.Camera.Value + 1, function(dt)
		if shakeIntensity <= 0.001 then
			shakeIntensity = 0
			return
		end
		local camera = Workspace.CurrentCamera
		local a = shakeIntensity
		camera.CFrame *= CFrame.Angles(
			math.rad((math.random() - 0.5) * a * 4),
			math.rad((math.random() - 0.5) * a * 4),
			0
		)
		shakeIntensity = math.max(shakeIntensity - dt * 2.5, 0)
	end)
end

return VFXController
