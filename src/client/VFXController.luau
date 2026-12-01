--!nonstrict

-- Визуальные эффекты боя (только клиент, на урон не влияют).
-- Позы и след клинка — в AnimationController; тряска и FOV — в CameraController.
--  * замах: звук;
--  * попадание: белая вспышка цели, искра, микротряска камеры;
--  * блок: синий контур персонажа и вспышка при ударе в блок;
--  * парирование (у всех игроков): золотая вспышка персонажа, кольцо;
--  * рывок (у всех игроков): «послеобразы».

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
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
local blockHighlight: Highlight? = nil

local function tween(instance: Instance, time: number, props)
	local t = TweenService:Create(instance, TweenInfo.new(time, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props)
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

local function setBlockVisual(on: boolean)
	local character = player.Character
	if on and character then
		if not blockHighlight or not blockHighlight.Parent then
			blockHighlight = Instance.new("Highlight")
			blockHighlight.Name = "BlockIndicator"
			blockHighlight.FillColor = BLOCK_COLOR
			blockHighlight.OutlineColor = BLOCK_COLOR
			blockHighlight.FillTransparency = 0.85
			blockHighlight.OutlineTransparency = 0.1
			blockHighlight.Parent = character
		end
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
		CameraController.shake(if finisher then cam.FinisherShake else cam.HitShake)
	elseif kind == "BlockChanged" then
		setBlockVisual(event.blocking)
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
		setBlockVisual(false)
		CameraController.shake(0.5)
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
		end
		CameraController.punch(8)
	elseif kind == Kind.DashPerformed then
		if event.character and event.character ~= myCharacter then
			afterimages(event.character)
		end
	end
end

function VFXController.init(combatClient, cameraController)
	CameraController = cameraController
	combatClient.subscribe(onEvent)

	player.CharacterAdded:Connect(function()
		blockHighlight = nil
	end)
end

return VFXController
