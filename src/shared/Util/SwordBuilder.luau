--!nonstrict

-- Общий для сервера (меч, видимый всем) и клиента (локальная заглушка,
-- если серверный меч не появился).

-- Строит визуальную модель одноручного меча и приваривает её к правой руке.
-- Меч чисто косметический: хитбокс считается конусом в CombatService.
-- Клиенты находят его по имени "Sword", сустав — "SwordGrip", след — "SwordTrail".

local SwordBuilder = {}

SwordBuilder.SwordName = "Sword"

local function findHand(character: Model): BasePart?
	return character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm")
end

-- look (необязательно): { BladeColor, GuardColor, BladeMaterial } из Config/Weapons.
function SwordBuilder.equip(character: Model, trailColor: Color3, look: any?): BasePart?
	local existing = character:FindFirstChild(SwordBuilder.SwordName)
	if existing then
		existing:Destroy()
	end

	local hand = findHand(character)
	if not hand then
		return nil
	end

	local blade = Instance.new("Part")
	blade.Name = SwordBuilder.SwordName
	blade.Size = Vector3.new(0.18, 0.35, 3.6)
	blade.Material = (look and look.BladeMaterial) or Enum.Material.Metal
	blade.Color = (look and look.BladeColor) or Color3.fromRGB(205, 210, 220)
	blade.CanCollide = false
	blade.CanQuery = false
	blade.CanTouch = false
	blade.Massless = true

	local guard = Instance.new("Part")
	guard.Name = "Guard"
	guard.Size = Vector3.new(0.9, 0.2, 0.2)
	guard.Material = Enum.Material.Metal
	guard.Color = (look and look.GuardColor) or Color3.fromRGB(60, 60, 70)
	guard.CanCollide = false
	guard.CanQuery = false
	guard.CanTouch = false
	guard.Massless = true

	local guardWeld = Instance.new("WeldConstraint")
	guard.CFrame = CFrame.new(0, 0, 1.6)
	blade.CFrame = CFrame.new()
	guardWeld.Part0 = blade
	guardWeld.Part1 = guard
	guardWeld.Parent = blade
	guard.Parent = blade

	-- Клинок вытянут вперёд от кисти; R6-рука длиннее, поэтому смещение ниже.
	local gripOffset = if hand.Name == "RightHand" then CFrame.new(0, -0.15, -1.9) else CFrame.new(0, -1, -1.9)
	local grip = Instance.new("Weld")
	grip.Name = "SwordGrip"
	grip.Part0 = hand
	grip.Part1 = blade
	grip.C0 = gripOffset
	grip:SetAttribute("BaseC0", gripOffset)
	grip.Parent = blade

	-- След клинка между основанием и остриём; включается клиентом во время удара.
	local a0 = Instance.new("Attachment")
	a0.Name = "TrailBase"
	a0.Position = Vector3.new(0, 0, 1.2)
	a0.Parent = blade
	local a1 = Instance.new("Attachment")
	a1.Name = "TrailTip"
	a1.Position = Vector3.new(0, 0, -1.8)
	a1.Parent = blade

	local trail = Instance.new("Trail")
	trail.Name = "SwordTrail"
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = 0.15
	trail.LightEmission = 1
	trail.FaceCamera = false
	trail.Color = ColorSequence.new(trailColor)
	trail.Transparency = NumberSequence.new(0.2, 1)
	trail.Enabled = false
	trail.Parent = blade

	blade.Parent = character
	return blade
end

return SwordBuilder
