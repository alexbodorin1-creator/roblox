--!nonstrict

-- Видимый энергетический щит блока у ВСЕХ игроков.
--  * Свой персонаж — по локальному предсказанию CombatClient.blocking (без задержки).
--  * Чужие — по реплицируемому атрибуту персонажа Blocking (его пишет сервер).
-- Щит — локальные (не реплицируемые) детали: полупрозрачный диск с мягким свечением
-- и ободом перед грудью. Появляется/исчезает с анимацией масштаба, мерцает,
-- вспыхивает золотом при парировании, гаснет при снятии блока, оглушении или смерти.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Remotes = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Remotes"))

local Kind = Remotes.CombatEventKind
local Attr = Remotes.CharacterAttributes

local player = Players.LocalPlayer

local SHIELD_COLOR = Color3.fromRGB(90, 180, 255)
local PARRY_COLOR = Color3.fromRGB(255, 225, 120)
local SHIELD_DIAMETER = 5
local SHIELD_OFFSET = CFrame.new(0, 0.6, -2) * CFrame.Angles(0, math.rad(90), 0) -- ось цилиндра X → вперёд
local SHOW_SPEED = 14 -- скорость появления/исчезновения (1/с)
local PARRY_FLASH_TIME = 0.35

local ShieldController = {}

local CombatClient
local shields = {} -- [Model] = { disc, rim, light, alpha, flashUntil }
local folder: Folder

local function makePart(name: string, size: Vector3, material: Enum.Material, transparency: number): BasePart
	local part = Instance.new("Part")
	part.Name = name
	part.Shape = Enum.PartType.Cylinder
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = material
	part.Color = SHIELD_COLOR
	part.Transparency = transparency
	part.Size = size
	return part
end

local function createShield(character: Model)
	local disc =
		makePart("ShieldCore", Vector3.new(0.08, SHIELD_DIAMETER, SHIELD_DIAMETER), Enum.Material.Neon, 1)
	local rim = makePart(
		"ShieldRim",
		Vector3.new(0.14, SHIELD_DIAMETER + 0.35, SHIELD_DIAMETER + 0.35),
		Enum.Material.ForceField,
		1
	)

	local light = Instance.new("PointLight")
	light.Color = SHIELD_COLOR
	light.Range = 8
	light.Brightness = 0
	light.Shadows = false
	light.Parent = disc

	disc.Parent = folder
	rim.Parent = folder

	local shield = { disc = disc, rim = rim, light = light, alpha = 0, flashUntil = 0 }
	shields[character] = shield
	return shield
end

local function destroyShield(character: Model)
	local shield = shields[character]
	if shield then
		shield.disc:Destroy()
		shield.rim:Destroy()
		shields[character] = nil
	end
end

local function isBlocking(character: Model): boolean
	if character == player.Character and CombatClient then
		return CombatClient.blocking
	end
	return character:GetAttribute(Attr.Blocking) == true
end

local function update(dt: number)
	local now = os.clock()

	-- Новые щиты для тех, кто поднял блок.
	for _, p in Players:GetPlayers() do
		local character = p.Character
		if character and not shields[character] and isBlocking(character) then
			createShield(character)
		end
	end

	for character, shield in shields do
		local root = character.Parent and character:FindFirstChild("HumanoidRootPart")
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		local alive = root ~= nil and humanoid ~= nil and humanoid.Health > 0
		local target = if alive and isBlocking(character) then 1 else 0

		shield.alpha += (target - shield.alpha) * (1 - math.exp(-SHOW_SPEED * dt))
		if not alive or (target == 0 and shield.alpha < 0.02) then
			destroyShield(character)
			continue
		end

		local a = shield.alpha
		local flashing = now < shield.flashUntil
		local color = if flashing then PARRY_COLOR else SHIELD_COLOR
		local pulse = 0.04 * math.sin(now * 6)
		local scale = 0.35 + 0.65 * a + (if flashing then 0.15 else 0)

		local cf = root.CFrame * SHIELD_OFFSET
		shield.disc.CFrame = cf
		shield.rim.CFrame = cf
		shield.disc.Size = Vector3.new(0.08, SHIELD_DIAMETER * scale, SHIELD_DIAMETER * scale)
		shield.rim.Size =
			Vector3.new(0.14, (SHIELD_DIAMETER + 0.35) * scale, (SHIELD_DIAMETER + 0.35) * scale)
		shield.disc.Color = color
		shield.rim.Color = color
		shield.disc.Transparency = 1 - a * (if flashing then 0.55 else 0.25 + pulse)
		shield.rim.Transparency = 1 - a * 0.9
		shield.light.Color = color
		shield.light.Brightness = a * (if flashing then 4 else 1.5)
	end
end

local function onEvent(event)
	if event.kind == Kind.ParryPerformed and event.character then
		local shield = shields[event.character] or createShield(event.character)
		shield.flashUntil = os.clock() + PARRY_FLASH_TIME
	end
end

function ShieldController.init(combatClient)
	CombatClient = combatClient

	folder = Instance.new("Folder")
	folder.Name = "LocalShields"
	folder.Parent = Workspace

	combatClient.subscribe(onEvent)
	RunService.RenderStepped:Connect(update)
end

return ShieldController
