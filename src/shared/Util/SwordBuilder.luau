--!nonstrict

-- Общий для сервера (меч, видимый всем) и клиента (локальная заглушка,
-- если серверный меч не появился).

-- Строит визуальную модель одноручного меча и приваривает её к правой руке.
-- Меч чисто косметический: хитбокс считается конусом в CombatService.
-- Клиенты находят его по имени "Sword", сустав — "SwordGrip", след — "SwordTrail".
--
-- Два варианта внешнего вида:
--   * look.ModelAssetId > 0 — 3D-модель из Blender (MeshPart Blade/Guard/Grip/Pommel).
--     Сервер грузит ассет через InsertService и кладёт шаблон в
--     ReplicatedStorage.WeaponModels.<assetId>; клиент берёт шаблон оттуда.
--   * иначе (или если модель не загрузилась) — меч из двух Part.
-- В обоих случаях корень — невидимая/видимая Part "Sword" с одной и той же сваркой,
-- поэтому анимации (AnimationController) и след работают одинаково.

local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local SwordBuilder = {}

SwordBuilder.SwordName = "Sword"
SwordBuilder.ModelFolderName = "WeaponModels"

-- Кисть находится в точке (0, 0, GRIP_Z) системы корня меча; клинок направлен по −Z.
local GRIP_Z = 1.9
local MESH_PARTS = { "Blade", "Guard", "Grip", "Pommel" }

local templates: { [number]: Model | false } = {} -- false — загрузка не удалась
local loading: { [number]: boolean } = {}

local function findHand(character: Model): BasePart?
	return character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm")
end

local function setCosmetic(part: BasePart)
	part.Anchored = false
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Massless = true
	part.CastShadow = true
end

-- Самая длинная ось детали в мировых координатах.
local function longAxis(part: BasePart): Vector3
	local s = part.Size
	if s.X >= s.Y and s.X >= s.Z then
		return part.CFrame.RightVector
	elseif s.Y >= s.Z then
		return part.CFrame.UpVector
	end
	return part.CFrame.LookVector
end

-- Ассет → шаблон, у которого детали лежат в системе «хвата»:
-- начало координат — центр Grip, клинок по −Z, гарда поперёк по X.
-- Ориентация вычисляется по самим деталям, поэтому не зависит от осей FBX-импорта.
local function buildTemplate(assetId: number): Model?
	local ok, container = pcall(InsertService.LoadAsset, InsertService, assetId)
	if not ok or not container then
		warn(("[SwordBuilder] не удалось загрузить модель %d: %s"):format(assetId, tostring(container)))
		return nil
	end

	local found: { [string]: MeshPart } = {}
	for _, d in container:GetDescendants() do
		if d:IsA("MeshPart") then
			for _, key in MESH_PARTS do
				if not found[key] and string.find(d.Name, key, 1, true) then
					found[key] = d
				end
			end
		end
	end
	if not (found.Blade and found.Grip and found.Guard) then
		warn(("[SwordBuilder] в модели %d нет деталей Blade/Grip/Guard"):format(assetId))
		container:Destroy()
		return nil
	end

	local gripPos = found.Grip.Position
	local z = -(found.Blade.Position - gripPos).Unit
	local guardAxis = longAxis(found.Guard)
	local x = (guardAxis - z * guardAxis:Dot(z)).Unit
	local y = z:Cross(x)
	local frame = CFrame.fromMatrix(gripPos, x, y, z)

	local template = Instance.new("Model")
	template.Name = tostring(assetId)
	for _, key in MESH_PARTS do
		local src = found[key]
		if src then
			local part = src:Clone()
			part.Name = key
			for _, child in part:GetChildren() do
				if not child:IsA("SurfaceAppearance") then
					child:Destroy()
				end
			end
			setCosmetic(part)
			part.CFrame = frame:ToObjectSpace(src.CFrame)
			part.Parent = template
		end
	end
	container:Destroy()
	return template
end

local function modelFolder(create: boolean): Folder?
	local folder = ReplicatedStorage:FindFirstChild(SwordBuilder.ModelFolderName)
	if not folder and create then
		folder = Instance.new("Folder")
		folder.Name = SwordBuilder.ModelFolderName
		folder.Parent = ReplicatedStorage
	end
	return folder
end

-- Шаблон модели. На сервере при первом обращении грузит ассет (yield), на клиенте
-- только ищет готовый шаблон в ReplicatedStorage.
function SwordBuilder.getTemplate(assetId: number): Model?
	local cached = templates[assetId]
	if cached ~= nil then
		return cached or nil
	end

	if not RunService:IsServer() then
		local folder = modelFolder(false)
		local template = folder and folder:FindFirstChild(tostring(assetId))
		return if template and template:IsA("Model") then template else nil
	end

	if loading[assetId] then
		while loading[assetId] do
			task.wait()
		end
		return templates[assetId] or nil
	end
	loading[assetId] = true
	local template = buildTemplate(assetId)
	if template then
		template.Parent = modelFolder(true)
	end
	templates[assetId] = template or false
	loading[assetId] = nil
	return template
end

-- Заранее загрузить модели (сервер, при старте), чтобы первое экипирование не ждало сеть.
function SwordBuilder.preload(looks: { any })
	for _, look in looks do
		local id = look and look.ModelAssetId
		if type(id) == "number" and id > 0 then
			task.spawn(SwordBuilder.getTemplate, id)
		end
	end
end

local function attachMesh(blade: BasePart, template: Model, look: any)
	local gripFrame = CFrame.new(0, 0, GRIP_Z)
	for _, src in template:GetChildren() do
		if src:IsA("BasePart") then
			local part = src:Clone()
			if part.Name == "Blade" then
				part.Material = look.BladeMaterial or Enum.Material.Metal
				part.Color = look.BladeColor
			elseif part.Name == "Grip" then
				part.Material = Enum.Material.Leather
				part.Color = look.GripColor or Color3.fromRGB(46, 34, 28)
			else
				part.Material = Enum.Material.Metal
				part.Color = look.GuardColor
			end
			part.CFrame = blade.CFrame * gripFrame * src.CFrame
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = blade
			weld.Part1 = part
			weld.Parent = part
			part.Parent = blade
		end
	end
end

-- look (необязательно): { BladeColor, GuardColor, BladeMaterial, ModelAssetId, GripColor } из Config/Weapons.
function SwordBuilder.equip(character: Model, trailColor: Color3, look: any?): BasePart?
	local existing = character:FindFirstChild(SwordBuilder.SwordName)
	if existing then
		existing:Destroy()
	end

	local hand = findHand(character)
	if not hand then
		return nil
	end

	local modelId = look and look.ModelAssetId
	local template = if type(modelId) == "number" and modelId > 0 then SwordBuilder.getTemplate(modelId) else nil
	-- getTemplate мог уступить поток: меч могли успеть надеть повторно.
	existing = character:FindFirstChild(SwordBuilder.SwordName)
	if existing then
		existing:Destroy()
	end
	if not character.Parent then
		return nil
	end

	local blade = Instance.new("Part")
	blade.Name = SwordBuilder.SwordName
	blade.Size = Vector3.new(0.18, 0.35, 3.6)
	blade.Material = (look and look.BladeMaterial) or Enum.Material.Metal
	blade.Color = (look and look.BladeColor) or Color3.fromRGB(205, 210, 220)
	setCosmetic(blade)
	blade.CFrame = CFrame.new()

	if template then
		-- Корень остаётся носителем сварки и следа, видна только меш-модель.
		blade.Transparency = 1
		blade.CastShadow = false
		attachMesh(blade, template, look)
	else
		local guard = Instance.new("Part")
		guard.Name = "Guard"
		guard.Size = Vector3.new(0.9, 0.2, 0.2)
		guard.Material = Enum.Material.Metal
		guard.Color = (look and look.GuardColor) or Color3.fromRGB(60, 60, 70)
		setCosmetic(guard)

		local guardWeld = Instance.new("WeldConstraint")
		guard.CFrame = CFrame.new(0, 0, 1.6)
		guardWeld.Part0 = blade
		guardWeld.Part1 = guard
		guardWeld.Parent = blade
		guard.Parent = blade
	end

	-- Клинок вытянут вперёд от кисти; R6-рука длиннее, поэтому смещение ниже.
	local gripOffset = if hand.Name == "RightHand" then CFrame.new(0, -0.15, -GRIP_Z) else CFrame.new(0, -1, -GRIP_Z)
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
