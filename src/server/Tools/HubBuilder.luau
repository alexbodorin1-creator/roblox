--!nonstrict

-- Круглый город-хаб по Config/Hub (коды_документация.md, раздел 21).
-- Запуск из Studio (порядок важен: пол хаба нужен TownBuilder для посадки моделей):
--   require(game.ServerScriptService.Server.Tools.BlockTownBuilder:Clone()).build({ terrain = false })
--   require(game.ServerScriptService.Server.Tools.HubBuilder:Clone()).build()
--   require(game.ServerScriptService.Server.Tools.TownBuilder:Clone()).build()
--
-- Идемпотентно: папки World.SafeZone.Hub и World.Environment.StartGlade пересоздаются, старый
-- прямоугольный город один раз уезжает в ServerStorage.MapBackup_BeforeRoundHub, NPC переносятся
-- с запоминанием поворота (атрибут HubFront), деревья пересаживаются в клумбы.
--
-- Оптимизация: по умолчанию деталь без тени и без коллизии (CanQuery = CanCollide);
-- тени и коллизии включаются явно только у крупных форм (стены, башни, здания, пол, валуны).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local function isEditMode(): boolean
	return RunService:IsStudio() and not RunService:IsRunning()
end

local ConfigFolder = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config")
local function freshRequire(name: string)
	local m = ConfigFolder:WaitForChild(name)
	return require(if isEditMode() then m:Clone() else m)
end

local HubBuilder = {}

local Hub, Materials
local rad = math.rad
local V3 = Vector3.new
local CF = CFrame.new
local function Ry(deg: number): CFrame
	return CFrame.Angles(0, rad(deg), 0)
end
local UPRIGHT = CFrame.Angles(0, 0, math.pi / 2) -- ось цилиндра (X) → вертикаль

---------------------------------------------------------------------------
-- Детали
---------------------------------------------------------------------------

local function applyStyle(p: BasePart, key: string)
	p:SetAttribute("MaterialKey", key)
	local st = Materials.Styles[key]
	if st then
		p.Material = st.Material
		if st.Color then
			p.Color = st.Color
		end
		p.Reflectance = st.Reflectance or 0
		if st.Transparency ~= nil then
			p.Transparency = st.Transparency
		end
	end
end

-- opts: Collide, Shadow, Shape, Class, Color, Material, Transparency, Name
local function part(parent: Instance, name: string, size: Vector3, cf: CFrame, key: string?, opts): BasePart
	opts = opts or {}
	local p = Instance.new(opts.Class or "Part")
	if opts.Shape then
		p.Shape = opts.Shape
	end
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CanCollide = opts.Collide == true
	p.CanQuery = opts.Collide == true
	p.CanTouch = false
	p.CastShadow = opts.Shadow == true
	if key then
		applyStyle(p, key)
	end
	if opts.Color then
		p.Color = opts.Color
	end
	if opts.Material then
		p.Material = opts.Material
	end
	if opts.Transparency then
		p.Transparency = opts.Transparency
	end
	p.Parent = parent
	return p
end

-- Вертикальный цилиндр: cf — центр, height — высота.
local function cylV(parent, name, radius, height, cf, key, opts)
	opts = opts or {}
	opts.Shape = Enum.PartType.Cylinder
	return part(parent, name, V3(height, radius * 2, radius * 2), cf * UPRIGHT, key, opts)
end

-- Горизонтальный цилиндр вдоль локальной X.
local function cylX(parent, name, radius, length, cf, key, opts)
	opts = opts or {}
	opts.Shape = Enum.PartType.Cylinder
	return part(parent, name, V3(length, radius * 2, radius * 2), cf, key, opts)
end

-- Диск пола с верхом на высоте top.
local function disc(parent, name, center: Vector2, radius, top, thickness, key)
	return cylV(
		parent,
		name,
		radius,
		thickness,
		CF(center.X, top - thickness / 2, center.Y),
		key,
		{ Collide = true }
	)
end

local function model(parent: Instance, name: string): Model
	local m = Instance.new("Model")
	m.Name = name
	m.Parent = parent
	return m
end

local function folder(parent: Instance, name: string): Folder
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

-- Надпись на грани детали.
local function label(p: BasePart, face: Enum.NormalId, text: string, color: Color3?, ppu: number?)
	local g = Instance.new("SurfaceGui")
	g.Face = face
	g.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	g.PixelsPerStud = ppu or 40
	g.LightInfluence = 1
	g.Parent = p
	local t = Instance.new("TextLabel")
	t.Size = UDim2.fromScale(1, 1)
	t.BackgroundTransparency = 1
	t.Text = text
	t.TextScaled = true
	t.Font = Enum.Font.GothamBlack
	t.TextColor3 = color or Color3.fromRGB(255, 236, 196)
	t.TextStrokeTransparency = 0.55
	t.TextStrokeColor3 = Color3.fromRGB(40, 28, 20)
	t.Parent = g
	return g
end

---------------------------------------------------------------------------
-- Геометрия хаба
---------------------------------------------------------------------------

local groundFilter = {}
local function groundAt(x: number, z: number, fallback: number?): number
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = groundFilter
	local hit = workspace:Raycast(V3(x, 400, z), V3(0, -800, 0), params)
	return if hit then hit.Position.Y else (fallback or 2)
end

-- Система «лицом к центру» на (r, θ) со сдвигом lx вдоль окружности, a — доворот, y — высота.
local function frame(r, th, lx, a, y): CFrame
	local p = Hub.at(r, th, lx or 0, 0)
	return CF(p.X, y or 0, p.Y) * Ry(Hub.facing(th, a))
end

-- Опустить/поднять систему на землю под её началом.
local function grounded(cf: CFrame, fallback: number?): CFrame
	local p = cf.Position
	return cf + V3(0, groundAt(p.X, p.Z, fallback) - p.Y, 0)
end

-- Угол поворота (как Facing) для взгляда из from в to в той же плоскости.
local function faceTo(from: Vector2, to: Vector2): number
	local d = to - from
	return math.deg(math.atan2(-d.X, -d.Y))
end

local function path(list)
	local node = workspace
	for _, name in list do
		node = node and node:FindFirstChild(name)
	end
	return node
end

local function ensurePath(list): Instance
	local node = workspace
	for _, name in list do
		local child = node:FindFirstChild(name)
		if not child then
			child = Instance.new("Folder")
			child.Name = name
			child.Parent = node
		end
		node = child
	end
	return node
end

---------------------------------------------------------------------------
-- Бэкап старого города
---------------------------------------------------------------------------

local function retireOld(): number
	local backup = ServerStorage:FindFirstChild(Hub.BackupName)
	if not backup then
		backup = Instance.new("Folder")
		backup.Name = Hub.BackupName
		backup.Parent = ServerStorage
	end
	local moved = 0
	for _, p in Hub.Retire do
		local inst = path(p)
		if inst then
			inst.Name = table.concat(p, ".", 2)
			inst.Parent = backup
			moved += 1
		end
	end
	local props = path({ "World", "Environment", "Props" })
	if props then
		for _, group in props:GetChildren() do
			for _, child in group:GetChildren() do
				local pos
				if child:IsA("BasePart") then
					pos = child.Position
				elseif child:IsA("Model") then
					pos = child:GetPivot().Position
				end
				if pos and (Vector2.new(pos.X, pos.Z) - Hub.Center).Magnitude < Hub.RetirePropsRadius then
					child:SetAttribute("BackupFrom", group:GetFullName())
					child.Parent = backup
					moved += 1
				end
			end
		end
	end
	return moved
end

---------------------------------------------------------------------------
-- Пол и площадь
---------------------------------------------------------------------------

local function buildFloor(root: Instance): Instance
	local F = Hub.Floor
	local f = folder(root, "Floor")
	local C = Hub.Center
	disc(f, "Lawn", C, F.Lawn.Radius, F.Lawn.Top, 1.4, F.Lawn.Key)
	disc(f, "RingRoad", C, F.Ring.Radius, F.Ring.Top, 0.6, F.Ring.Key)
	-- проспекты к воротам (сквозь проём и чуть наружу) и короткий — к гильдии
	local function avenue(th, r0, r1)
		local len = r1 - r0
		local cf = frame((r0 + r1) / 2, th, 0, 0, F.AvenueTop - 0.3)
		part(f, "Avenue_" .. th, V3(F.AvenueWidth, 0.6, len), cf, F.Ring.Key, { Collide = true })
	end
	for _, g in Hub.Gates do
		avenue(g.Th, F.Ring.Radius - 2, Hub.Wall.Radius + 7)
	end
	avenue(180, F.Ring.Radius - 2, 62)
	for _, c in F.Courts do
		disc(f, c.Name, Hub.pos(c.R, c.Th), c.Radius, F.AvenueTop, 0.6, F.Ring.Key)
	end
	-- площадь: каменный и бронзовый обод, светлая мостовая, внутренний круг
	for i, ring in Hub.Plaza.Rings do
		disc(f, "Plaza_" .. i, C, ring.Radius, ring.Top, 0.6, ring.Key)
	end
	-- бронзовые полосы на порогах ворот: здесь кончается SAFE ZONE
	for _, g in Hub.Gates do
		part(
			f,
			"SafeLine_" .. g.Name,
			V3(Hub.GateSize.Opening, 0.08, 0.8),
			frame(Hub.Wall.Radius - 2.4, g.Th, 0, 0, F.AvenueTop + 0.04),
			"Bronze"
		)
	end
	return f
end

local function buildMonument(root: Instance): Model
	local P = Hub.Plaza
	local C = Hub.Center
	local m = model(root, "CrystalMonument")
	m:SetAttribute("Interactable", "TeleportGate")
	local y0 = P.Top
	local b = P.Basin
	cylV(
		m,
		"Basin",
		b.Radius,
		b.Height,
		CF(C.X, y0 + b.Height / 2, C.Y),
		"HubStoneRim",
		{ Collide = true, Shadow = true }
	)
	cylV(m, "BasinLip", b.Radius + 0.3, 0.3, CF(C.X, y0 + b.Height - 0.2, C.Y), "Bronze")
	cylV(m, "Water", b.WaterRadius, 0.3, CF(C.X, y0 + b.Height + 0.05, C.Y), "Water")
	local top = y0 + b.Height
	cylV(m, "Pedestal", 3, 2, CF(C.X, top + 1, C.Y), "HubStoneRim", { Collide = true, Shadow = true })
	cylV(m, "PedestalBand", 3.2, 0.4, CF(C.X, top + 2.2, C.Y), "Bronze")
	cylV(m, "PedestalTop", 2.2, 1.6, CF(C.X, top + 3.2, C.Y), "HubWallCap", { Collide = true })
	cylV(m, "Socket", 1.4, 0.5, CF(C.X, top + 4.25, C.Y), "Bronze")
	-- кристалл парит над постаментом: призма + острия + осколки на орбите
	local cr = P.Crystal
	local glass = { Material = Enum.Material.Glass, Color = cr.Color, Transparency = 0.12 }
	local cy = y0 + cr.FloatY
	local core =
		part(m, "Crystal", V3(cr.Width, cr.Height - 1.5, cr.Width), CF(C.X, cy, C.Y) * Ry(45), nil, glass)
	core.Reflectance = 0.25
	local tilt = CFrame.Angles(rad(45), 0, rad(35.26))
	local tipTop = part(
		m,
		"CrystalTip",
		V3(1.9, 1.9, 1.9),
		CF(C.X, cy + (cr.Height - 1.5) / 2, C.Y) * Ry(45) * tilt,
		nil,
		glass
	)
	local tipBottom = part(
		m,
		"CrystalTip",
		V3(1.9, 1.9, 1.9),
		CF(C.X, cy - (cr.Height - 1.5) / 2, C.Y) * Ry(45) * tilt,
		nil,
		glass
	)
	tipTop.Reflectance, tipBottom.Reflectance = 0.25, 0.25
	for i = 0, 2 do
		local a = i * 120
		local p = C + Vector2.new(math.sin(rad(a)), math.cos(rad(a))) * 3.6
		part(
			m,
			"Shard",
			V3(0.8, 1.6, 0.8),
			CF(p.X, cy - 0.5 + i * 0.6, p.Y) * Ry(a) * CFrame.Angles(rad(15), 0, rad(20)),
			nil,
			glass
		)
	end
	local light = Instance.new("PointLight")
	light.Color = cr.Color
	light.Range = 16
	light.Brightness = 0.9
	light.Shadows = false
	light.Parent = core
	return m
end

---------------------------------------------------------------------------
-- Стена, башни, ворота
---------------------------------------------------------------------------

local function nearGate(th: number, limit: number): boolean
	for _, g in Hub.Gates do
		local d = math.abs(((th - g.Th + 180) % 360) - 180)
		if d < limit then
			return true
		end
	end
	return false
end

local function buildWall(root: Instance): Instance
	local W = Hub.Wall
	local f = folder(root, "Wall")
	local seg = 2 * W.Radius * math.sin(rad(W.SegmentDeg / 2)) + 0.55
	local top = W.Bottom + W.Height
	local count = 0
	for i = 0, math.floor(360 / W.SegmentDeg) - 1 do
		local th = W.SegmentDeg / 2 + i * W.SegmentDeg
		if nearGate(th, 5.5) then
			continue
		end
		local base = frame(W.Radius, th, 0, 0, 0)
		part(
			f,
			"Wall",
			V3(seg, W.Height, W.Thickness),
			base * CF(0, W.Bottom + W.Height / 2, 0),
			W.Key,
			{ Collide = true, Shadow = true }
		)
		part(
			f,
			"Cap",
			V3(seg + 0.3, 0.8, W.Thickness + 0.8),
			base * CF(0, top + 0.4, 0),
			W.CapKey,
			{ Collide = true, Shadow = true }
		)
		part(
			f,
			"Merlon",
			W.Merlon,
			base * CF(0, top + 0.8 + W.Merlon.Y / 2, 0),
			W.Key,
			{ Collide = true, Shadow = true }
		)
		count += 1
	end
	f:SetAttribute("Segments", count)
	return f
end

local function buildTower(parent: Instance, th: number)
	local T = Hub.Towers
	local p = Hub.pos(T.CenterR, th)
	local m = model(parent, "Tower_" .. th)
	local b = Hub.Wall.Bottom
	local function at(y)
		return CF(p.X, y, p.Y)
	end
	cylV(m, "Body", T.Radius, T.Height, at(b + T.Height / 2), T.Key, { Collide = true, Shadow = true })
	local y = b + T.Height
	cylV(m, "Crown", T.Radius + 0.7, 1.2, at(y + 0.6), Hub.Wall.CapKey, { Collide = true, Shadow = true })
	y += 1.2
	-- ступенчатая коническая крыша
	for i, r in { T.Radius + 0.4, T.Radius - 0.9, T.Radius - 2.2, T.Radius - 3.5, 0.9 } do
		local h = if i == 1 then 1.2 else 1.4
		cylV(m, "Roof", r, h, at(y + h / 2), T.RoofKey, { Shadow = i <= 2 })
		y += h
	end
	part(m, "Finial", V3(1, 1, 1), at(y + 0.4), "Bronze", { Shape = Enum.PartType.Ball })
	cylV(m, "FlagPole", 0.12, 3, at(y + 2), "ForgedMetal")
	part(m, "Flag", V3(0.12, 1.2, 2), at(y + 2.9) * Ry(Hub.facing(th) + 90) * CF(0, 0, 1.1), "ClothBanner")
end

local function buildGate(parent: Instance, g)
	local G = Hub.GateSize
	local W = Hub.Wall
	local m = model(parent, g.Name)
	local base = frame(W.Radius, g.Th, 0, 0, W.Bottom)
	local px = G.Opening / 2 + G.Pillar.X / 2
	local ph = G.Pillar.Y
	for _, s in { -1, 1 } do
		part(m, "Pillar", G.Pillar, base * CF(s * px, ph / 2, 0), W.CapKey, { Collide = true, Shadow = true })
		part(
			m,
			"PillarCap",
			V3(G.Pillar.X + 0.8, 0.8, G.Pillar.Z + 0.8),
			base * CF(s * px, ph + 0.4, 0),
			"Bronze",
			{ Shadow = true }
		)
		-- знамёна на обеих сторонах столбов
		for _, side in { -1, 1 } do
			part(
				m,
				"Banner",
				V3(2.8, 7, 0.2),
				base * CF(s * px, 9, side * (G.Pillar.Z / 2 + 0.12)),
				"ClothBanner"
			)
		end
	end
	local lintelBottom = G.ArchCenterY + G.ArchRadius
	local lintelH = ph - lintelBottom
	local lintel = part(
		m,
		"Lintel",
		V3(G.Opening + 0.2, lintelH, G.Pillar.Z + 0.4),
		base * CF(0, lintelBottom + lintelH / 2, 0),
		W.Key,
		{ Collide = true, Shadow = true }
	)
	-- ступенчатая арка: полосы по 1 стаду заполняют углы между столбами и полукругом
	local half = G.Opening / 2
	for k = 0, math.ceil(G.ArchRadius) - 1 do
		local yc = G.ArchCenterY + 0.5 + k
		local dy = yc - G.ArchCenterY
		local w = math.sqrt(math.max(G.ArchRadius ^ 2 - dy ^ 2, 0))
		local fill = half - w
		if fill > 0.15 then
			for _, s in { -1, 1 } do
				part(
					m,
					"Arch",
					V3(fill, 1, G.Pillar.Z),
					base * CF(s * (w + fill / 2), yc, 0),
					W.CapKey,
					{ Collide = true, Shadow = true }
				)
			end
		end
	end
	part(m, "Keystone", V3(1.6, 1.8, G.Pillar.Z + 0.6), base * CF(0, lintelBottom + 0.2, 0), "Bronze")
	-- зубцы на перемычке
	for _, x in { -8, 0, 8 } do
		part(
			m,
			"Merlon",
			V3(3, 2, G.Pillar.Z),
			base * CF(x, ph + 1, 0),
			W.Key,
			{ Collide = true, Shadow = true }
		)
	end
	-- таблички: внутрь — куда ведут ворота, наружу — название города
	local plaqueY = lintelBottom + lintelH / 2
	local zIn = -(G.Pillar.Z / 2 + 0.35)
	local inner =
		part(m, "PlaqueInner", V3(G.Opening - 1.5, lintelH - 1.2, 0.3), base * CF(0, plaqueY, zIn), "Bronze")
	label(inner, Enum.NormalId.Front, g.Inner)
	local outer =
		part(m, "PlaqueOuter", V3(G.Opening - 1.5, lintelH - 1.2, 0.3), base * CF(0, plaqueY, -zIn), "Bronze")
	label(outer, Enum.NormalId.Back, g.Outer)
	m:SetAttribute("ZoneBoundary", "SafeZone → CombatArea")
	return lintel
end

---------------------------------------------------------------------------
-- Фонарь: кованый корпус, стекло, тёплая сердцевина (без Neon) + PointLight
---------------------------------------------------------------------------

local function buildLamp(parent: Instance, cf: CFrame, key: boolean): Model
	local m = model(parent, if key then "Lamp_Key" else "Lamp")
	m:SetAttribute("LampKey", key)
	local function at(x, y, z)
		return cf * CF(x, y, z)
	end
	part(m, "Plinth", V3(1.8, 0.6, 1.8), at(0, 0.3, 0), "HubTower", { Collide = true })
	cylV(m, "Foot", 0.6, 0.9, at(0, 1.05, 0), "ForgedMetal")
	cylV(m, "Post", 0.24, 7, at(0, 5, 0), "ForgedMetal", { Collide = true })
	cylV(m, "Collar", 0.36, 0.3, at(0, 3.2, 0), "Bronze")
	part(m, "Neck", V3(0.8, 0.3, 0.8), at(0, 8.45, 0), "ForgedMetal")
	part(m, "Base", V3(1.6, 0.2, 1.6), at(0, 8.7, 0), "ForgedMetal")
	-- стекло и тёплая сердцевина: свет плавно уходит от центра к краям
	part(m, "Glass", V3(1.25, 1.6, 1.25), at(0, 9.6, 0), "LampGlass")
	local core = part(m, "Core", V3(0.55, 1, 0.55), at(0, 9.55, 0), "LampCore")
	-- каркас: стойки по углам и поперечины на гранях
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			part(m, "Frame", V3(0.16, 1.7, 0.16), at(sx * 0.66, 9.6, sz * 0.66), "ForgedMetal")
		end
		part(m, "Bar", V3(1.3, 0.12, 0.12), at(0, 9.6, sx * 0.66), "ForgedMetal")
		part(m, "Bar", V3(0.12, 0.12, 1.3), at(sx * 0.66, 9.6, 0), "ForgedMetal")
	end
	-- ступенчатая крышка и верхнее кольцо
	part(m, "Cap", V3(1.8, 0.22, 1.8), at(0, 10.5, 0), "ForgedMetal")
	part(m, "Cap", V3(1.3, 0.22, 1.3), at(0, 10.72, 0), "ForgedMetal")
	part(m, "Cap", V3(0.8, 0.22, 0.8), at(0, 10.94, 0), "ForgedMetal")
	for i = 0, 3 do
		local a = i * 90 + 45
		local r = 0.3
		part(
			m,
			"Ring",
			V3(0.46, 0.1, 0.1),
			at(0, 11.4, 0) * CFrame.Angles(0, 0, rad(a)) * CF(0, r, 0),
			"ForgedMetal"
		)
	end
	local L = Hub.Lamp.Light
	local light = Instance.new("PointLight")
	light.Color = L.Color
	light.Range = if key then L.KeyRange else L.Range
	light.Brightness = if key then L.KeyBrightness else L.Brightness
	light.Shadows = key
	light:SetAttribute("DN_Brightness", light.Brightness)
	light.Parent = core
	return m
end

-- Маленький настенный фонарь (у дверей гильдии).
local function buildWallLantern(parent: Instance, cf: CFrame)
	local m = model(parent, "WallLantern")
	m:SetAttribute("LampKey", false)
	part(m, "Bracket", V3(0.2, 0.2, 0.9), cf * CF(0, 0.6, 0.45), "ForgedMetal")
	part(m, "Glass", V3(0.8, 1.1, 0.8), cf, "LampGlass")
	local core = part(m, "Core", V3(0.35, 0.7, 0.35), cf, "LampCore")
	part(m, "Cap", V3(1, 0.2, 1), cf * CF(0, 0.65, 0), "ForgedMetal")
	part(m, "Base", V3(0.9, 0.15, 0.9), cf * CF(0, -0.62, 0), "ForgedMetal")
	local light = Instance.new("PointLight")
	light.Color = Hub.Lamp.Light.Color
	light.Range = 10
	light.Brightness = 0.7
	light.Shadows = false
	light:SetAttribute("DN_Brightness", 0.7)
	light.Parent = core
end

---------------------------------------------------------------------------
-- Рынок
---------------------------------------------------------------------------

local GOODS_COLORS = {
	Color3.fromRGB(206, 72, 72),
	Color3.fromRGB(84, 160, 210),
	Color3.fromRGB(110, 190, 110),
	Color3.fromRGB(226, 176, 72),
}

local function buildStall(parent: Instance, cf: CFrame, spec)
	local m = model(parent, "Stall_" .. spec.Goods)
	local function at(x, y, z)
		return cf * CF(x, y, z)
	end
	part(m, "Counter", V3(7, 3, 2.4), at(0, 1.5, -1.2), "WoodPlanks", { Collide = true, Shadow = true })
	part(m, "CounterTop", V3(7.4, 0.3, 2.8), at(0, 3.15, -1.2), "WarmWood", { Shadow = true })
	part(m, "BackWall", V3(7, 5, 0.3), at(0, 2.5, 2.8), "DarkWood", { Collide = true, Shadow = true })
	part(m, "Shelf", V3(6.6, 0.25, 1), at(0, 3.6, 2.2), "WarmWood")
	for _, x in { -3.4, 3.4 } do
		part(m, "Post", V3(0.45, 7, 0.45), at(x, 3.5, -2.4), "DarkWood", { Collide = true })
		part(m, "Post", V3(0.45, 7.6, 0.45), at(x, 3.8, 2.8), "DarkWood", { Collide = true })
	end
	-- полосатый тент с фестонами
	local tilt = CFrame.Angles(rad(-12), 0, 0)
	for i = 0, 5 do
		local x = -3.125 + i * 1.25
		local key = if i % 2 == 0 then spec.Awning else "AwningCream"
		part(m, "Awning", V3(1.25, 0.2, 6.4), at(x, 7.35, 0.2) * tilt, key, { Shadow = true })
		part(m, "Valance", V3(1.25, 0.7, 0.12), at(x, 6.4, -2.95), key)
	end
	if spec.Sign then
		local sign = part(m, "Sign", V3(4.2, 1, 0.2), at(0, 8.4, -2.4), "WarmWood")
		label(sign, Enum.NormalId.Front, spec.Sign)
	end
	-- товар
	if spec.Goods == "Potions" then
		for i = 0, 7 do
			local c = GOODS_COLORS[i % 3 + 1]
			cylV(
				m,
				"Flask",
				0.25,
				0.8,
				at(-2.8 + i * 0.8, 3.7, -1.2),
				nil,
				{ Material = Enum.Material.Glass, Color = c, Transparency = 0.15 }
			)
			cylV(m, "Cork", 0.12, 0.2, at(-2.8 + i * 0.8, 4.2, -1.2), "WarmWood")
		end
		for i = 0, 4 do
			local c = GOODS_COLORS[(i + 1) % 3 + 1]
			part(
				m,
				"Bottle",
				V3(0.5, 0.7, 0.5),
				at(-2.4 + i * 1.2, 4.08, 2.2),
				nil,
				{ Material = Enum.Material.Glass, Color = c, Transparency = 0.15 }
			)
		end
	elseif spec.Goods == "Sacks" then
		for i = 0, 3 do
			cylV(m, "Sack", 0.55, 1.2, at(-2.4 + i * 1.6, 3.9, -1.2), "Burlap")
			cylV(
				m,
				"Grain",
				0.45,
				0.1,
				at(-2.4 + i * 1.6, 4.52, -1.2),
				nil,
				{ Material = Enum.Material.Sand, Color = Color3.fromRGB(226, 196, 120) }
			)
		end
		for i = 0, 2 do
			cylV(m, "Sack", 0.7, 1.6, at(4.6, 0.8, -1.6 + i * 1.5), "Burlap", { Collide = i == 1 })
		end
	else
		for i = 0, 2 do
			local x = -2.3 + i * 2.3
			part(m, "Box", V3(1.8, 0.8, 1.6), at(x, 3.7, -1.2), "WoodPlanks")
			for j = 0, 2 do
				local c = if (i + j) % 2 == 0
					then Color3.fromRGB(214, 84, 60)
					else Color3.fromRGB(236, 160, 64)
				part(
					m,
					"Fruit",
					V3(0.5, 0.5, 0.5),
					at(x - 0.5 + j * 0.5, 4.3, -1.2 + (j - 1) * 0.3),
					nil,
					{ Shape = Enum.PartType.Ball, Material = Enum.Material.SmoothPlastic, Color = c }
				)
			end
		end
	end
	return m
end

local function buildCart(parent: Instance, cf: CFrame, cargo: string)
	local m = model(parent, "Cart")
	local function at(x, y, z)
		return cf * CF(x, y, z)
	end
	part(m, "Bed", V3(5, 0.5, 3), at(0, 1.9, 0), "WoodPlanks", { Collide = true, Shadow = true })
	for _, s in { -1, 1 } do
		part(m, "Side", V3(5, 0.8, 0.25), at(0, 2.55, s * 1.4), "WarmWood")
		part(m, "Side", V3(0.25, 0.8, 3), at(s * 2.4, 2.55, 0), "WarmWood")
		cylX(m, "Wheel", 1.25, 0.35, at(0.6, 1.25, s * 1.75) * Ry(90), "DarkWood", { Shadow = true })
		cylX(m, "Hub", 0.3, 0.5, at(0.6, 1.25, s * 1.95) * Ry(90), "ForgedMetal")
		part(
			m,
			"Shaft",
			V3(4.5, 0.25, 0.25),
			at(-4.4, 1.2, s * 0.9) * CFrame.Angles(0, 0, rad(12)),
			"DarkWood"
		)
	end
	if cargo == "Sacks" then
		for i = 0, 2 do
			cylV(m, "Sack", 0.6, 1.3, at(-1.4 + i * 1.4, 2.8, 0.3 * (i - 1)), "Burlap")
		end
	else
		part(m, "Crate", V3(1.6, 1.4, 1.6), at(-1, 2.85, -0.4), "WoodPlanks")
		part(m, "Crate", V3(1.4, 1.2, 1.4), at(1.1, 2.75, 0.5) * Ry(15), "WoodPlanks")
		part(m, "Ingot", V3(1, 0.3, 0.5), at(1.1, 3.5, 0.5), "Brass")
	end
end

local function buildMarket(root: Instance)
	local M = Hub.Market
	local f = folder(root, "Market")
	local zf = frame(M.R, M.Th, 0, 0, 0)
	for _, s in M.Stalls do
		local a = faceTo(s.Local, s.FaceTo)
		buildStall(f, grounded(zf * CF(s.Local.X, 0, s.Local.Y) * Ry(a)), s)
	end
	buildCart(f, grounded(zf * CF(M.Cart.Local.X, 0, M.Cart.Local.Y) * Ry(M.Cart.Angle)), "Sacks")
end

---------------------------------------------------------------------------
-- Лавка «SHOP» с торговцем (Config/Hub.Shop)
---------------------------------------------------------------------------

-- Звенья цепи от top вниз до bottom (вертикально, звенья через одно повёрнуты на 90°).
local function chain(parent: Instance, top: CFrame, length: number)
	local links = math.max(2, math.floor(length / 0.32))
	local step = length / links
	for i = 0, links - 1 do
		local cf = top * CF(0, -step * (i + 0.5), 0) * Ry(if i % 2 == 0 then 0 else 90)
		part(parent, "ChainLink", V3(0.08, step + 0.06, 0.2), cf, "ForgedMetal")
	end
end

-- Стилизованный NPC-торговец: R15 из HumanoidDescription + фартук, волосы, повязка (детали на сварке).
-- Idle-анимацию и поворот головы к игроку запускает ShopService (тег Shop.MerchantTag).
local function buildMerchant(parent: Instance, cf: CFrame, spec, shopId: string): Model?
	local desc = Instance.new("HumanoidDescription")
	desc.HeadColor = spec.Skin
	desc.TorsoColor = spec.Shirt
	desc.LeftArmColor = spec.Shirt
	desc.RightArmColor = spec.Shirt
	desc.LeftLegColor = spec.Pants
	desc.RightLegColor = spec.Pants
	local ok, rig = pcall(function()
		return game:GetService("Players"):CreateHumanoidModelFromDescription(desc, Enum.HumanoidRigType.R15)
	end)
	if not ok or not rig then
		warn("[Хаб] торговец не создан: " .. tostring(rig))
		return nil
	end
	rig.Name = "Merchant"
	for _, name in { "Animate", "Body Colors" } do
		local c = rig:FindFirstChild(name)
		if c then
			c:Destroy()
		end
	end
	for _, d in rig:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = false
			d.CanTouch = false
			d.CanQuery = false
			if d.Name == "LeftHand" or d.Name == "RightHand" then
				d.Color = spec.Skin
			end
		end
	end
	local humanoid = rig:FindFirstChildOfClass("Humanoid")
	humanoid.DisplayName = spec.Name
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.Viewer
	humanoid.NameDisplayDistance = 40
	if not humanoid:FindFirstChildOfClass("Animator") then
		Instance.new("Animator").Parent = humanoid
	end
	local root = rig:FindFirstChild("HumanoidRootPart")
	root.Anchored = true

	-- ставим на пол: низ рамки модели — в cf.Y
	rig:PivotTo(cf)
	local bcf, bsize = rig:GetBoundingBox()
	rig:PivotTo(rig:GetPivot() + V3(0, cf.Y - (bcf.Y - bsize.Y / 2), 0))

	-- одежда: детали привариваются к своим частям тела
	local function wear(name: string, limb: string, size: Vector3, offset: CFrame, opts)
		local host = rig:FindFirstChild(limb)
		if not host then
			return
		end
		local p = part(rig, name, size, host.CFrame * offset, nil, opts)
		p.Anchored = false
		p.Massless = true
		local w = Instance.new("WeldConstraint")
		w.Part0, w.Part1 = host, p
		w.Parent = p
	end
	local ut, lt, head = rig.UpperTorso, rig.LowerTorso, rig.Head
	local leather = { Color = spec.Apron, Material = Enum.Material.Leather }
	-- фартук: грудка, юбка до колен, карман и лямки
	wear(
		"ApronBib",
		"UpperTorso",
		V3(ut.Size.X * 0.62, ut.Size.Y * 0.7, 0.1),
		CF(0, -ut.Size.Y * 0.12, -ut.Size.Z / 2 - 0.05),
		leather
	)
	wear(
		"ApronSkirt",
		"LowerTorso",
		V3(lt.Size.X * 0.9, 1.9, 0.1),
		CF(0, -0.75, -lt.Size.Z / 2 - 0.07),
		leather
	)
	wear(
		"ApronPocket",
		"LowerTorso",
		V3(0.8, 0.45, 0.06),
		CF(0, -0.55, -lt.Size.Z / 2 - 0.15),
		{ Color = spec.Apron:Lerp(Color3.new(), 0.25), Material = Enum.Material.Leather }
	)
	for _, sx in { -1, 1 } do
		wear(
			"ApronStrap",
			"UpperTorso",
			V3(0.14, ut.Size.Y * 0.55, 0.06),
			CF(sx * ut.Size.X * 0.26, ut.Size.Y * 0.26, -ut.Size.Z / 2 - 0.06),
			leather
		)
	end
	wear(
		"Belt",
		"LowerTorso",
		V3(lt.Size.X + 0.06, 0.22, lt.Size.Z + 0.06),
		CF(0, 0.08, 0),
		{ Color = Color3.fromRGB(58, 40, 30), Material = Enum.Material.Leather }
	)
	wear(
		"Buckle",
		"LowerTorso",
		V3(0.3, 0.26, 0.06),
		CF(0, 0.08, -lt.Size.Z / 2 - 0.05),
		{ Color = Color3.fromRGB(196, 158, 86), Material = Enum.Material.Metal }
	)
	-- волосы, повязка и короткая борода
	local hair = { Color = spec.Hair, Material = Enum.Material.SmoothPlastic }
	wear(
		"Hair",
		"Head",
		V3(head.Size.X + 0.08, head.Size.Y * 0.36, head.Size.Z + 0.08),
		CF(0, head.Size.Y * 0.36, 0.02),
		hair
	)
	wear(
		"HairBack",
		"Head",
		V3(head.Size.X + 0.06, head.Size.Y * 0.55, 0.22),
		CF(0, head.Size.Y * 0.08, head.Size.Z / 2 + 0.06),
		hair
	)
	wear(
		"Bandana",
		"Head",
		V3(head.Size.X + 0.12, 0.2, head.Size.Z + 0.12),
		CF(0, head.Size.Y * 0.2, 0),
		{ Color = Color3.fromRGB(150, 62, 48), Material = Enum.Material.Fabric }
	)
	wear(
		"Beard",
		"Head",
		V3(head.Size.X * 0.62, 0.32, 0.12),
		CF(0, -head.Size.Y * 0.38, -head.Size.Z / 2 - 0.02),
		hair
	)
	-- нарукавники кузнеца
	for _, limb in { "LeftLowerArm", "RightLowerArm" } do
		local la = rig:FindFirstChild(limb)
		wear("Bracer", limb, la.Size + V3(0.08, -0.25, 0.08), CF(0, -0.05, 0), leather)
	end

	rig:SetAttribute("ShopId", shopId)
	rig:SetAttribute("IdleAnimation", spec.IdleAnimation)
	rig.Parent = parent
	game:GetService("CollectionService"):AddTag(rig, "ShopMerchant")
	return rig
end

local function buildShop(root: Instance): string
	local S = Hub.Shop
	local m = model(root, "ShopHouse")
	local cf = grounded(frame(S.R, S.Th, S.X, 0, 0))
	local function at(x, y, z)
		return cf * CF(x, y, z)
	end
	local W, D = S.Width, S.Depth
	local hw, hd = W / 2, D / 2
	local solid = { Collide = true, Shadow = true }
	local floorY = 1.2
	local wallTop = floorY + 8

	-- цоколь, пол, ступень
	part(m, "Plinth", V3(W + 1.2, 1, D + 1.2), at(0, 0.5, 0), "HubTower", solid)
	part(m, "Floor", V3(W, 0.2, D), at(0, floorY - 0.1, 0), "WoodPlanks", { Collide = true })
	part(m, "Step", V3(W - 4, 0.5, 1.4), at(0, 0.25, -hd - 1.3), "HubStoneRim", { Collide = true })

	-- стены: каменная юбка + дощатая обшивка, фасад открыт
	part(m, "BackWall", V3(W, 8, 0.5), at(0, floorY + 4, hd - 0.25), "WoodPlanks", solid)
	part(m, "BackSkirt", V3(W + 0.3, 2.2, 0.7), at(0, floorY + 1.1, hd - 0.25), "HubWall", solid)
	for _, sx in { -1, 1 } do
		part(m, "SideWall", V3(0.5, 8, D - 0.8), at(sx * (hw - 0.25), floorY + 4, 0.4), "WoodPlanks", solid)
		part(m, "SideSkirt", V3(0.7, 2.2, D - 0.8), at(sx * (hw - 0.25), floorY + 1.1, 0.4), "HubWall", solid)
		part(m, "SideBeam", V3(0.2, 0.45, D - 0.8), at(sx * (hw + 0.02), floorY + 5.2, 0.4), "DarkWood")
		-- угловые столбы каркаса
		for _, z in { -hd + 0.4, hd - 0.3 } do
			part(m, "Post", V3(0.8, 8.6, 0.8), at(sx * (hw - 0.1), floorY + 4.3, z), "DarkWood", solid)
		end
	end
	part(m, "Lintel", V3(W + 0.8, 0.9, 0.9), at(0, wallTop + 0.4, -hd + 0.4), "DarkWood", solid)
	part(m, "TopPlate", V3(W + 0.8, 0.6, 0.6), at(0, wallTop + 0.3, hd - 0.3), "DarkWood", { Shadow = true })

	-- двускатная черепичная крыша (конёк вдоль фасада) и фронтоны
	local eave = wallTop + 0.85
	local slope = rad(26)
	local halfD = hd + 0.9
	local rise = halfD * math.tan(slope)
	local len = halfD / math.cos(slope) + 0.6
	for _, s in { -1, 1 } do
		part(
			m,
			"Roof",
			V3(W + 1.6, 0.5, len),
			at(0, eave + rise / 2, s * halfD / 2) * CFrame.Angles(s * slope, 0, 0),
			"RoofRed",
			solid
		)
	end
	part(m, "Ridge", V3(W + 1.8, 0.5, 0.7), at(0, eave + rise + 0.15, 0), "DarkWood")
	for i = 0, 3 do
		local h = rise / 4
		local depth = D * (1 - (i + 0.5) / 4)
		for _, x in { -hw + 0.25, hw - 0.25 } do
			part(
				m,
				"Gable",
				V3(0.5, h, depth),
				at(x, eave + h * (i + 0.5) - 0.3, 0),
				"Plaster",
				{ Shadow = true }
			)
		end
	end

	-- тент-козырёк: терракотовые и кремовые полосы, фестоны и кисточки, кованые укосины
	local awnDepth, awnDrop = 3.8, 1.3
	local tilt = math.atan2(awnDrop, awnDepth)
	local strips = 10
	local sw = W / strips
	for i = 0, strips - 1 do
		local x = -hw + sw * (i + 0.5)
		local key = S.Awning[i % 2 + 1]
		part(
			m,
			"Awning",
			V3(sw, 0.16, math.sqrt(awnDepth ^ 2 + awnDrop ^ 2) + 0.1),
			at(x, wallTop - 0.05 - awnDrop / 2, -hd - awnDepth / 2) * CFrame.Angles(-tilt, 0, 0),
			key,
			{ Shadow = true }
		)
		part(m, "Valance", V3(sw, 0.55, 0.08), at(x, wallTop - awnDrop - 0.3, -hd - awnDepth - 0.02), key)
		part(
			m,
			"Scallop",
			V3(0.08, sw * 0.7, sw * 0.7),
			at(x, wallTop - awnDrop - 0.58, -hd - awnDepth - 0.02) * Ry(90),
			key,
			{ Shape = Enum.PartType.Cylinder }
		)
	end
	for _, sx in { -1, 1 } do
		local from = at(sx * (hw - 0.4), floorY + 5.6, -hd + 0.4).Position
		local to = at(sx * (hw - 0.4), wallTop - awnDrop - 0.05, -hd - awnDepth + 0.2).Position
		part(
			m,
			"AwningBrace",
			V3(0.14, 0.14, (to - from).Magnitude),
			CFrame.lookAt((from + to) / 2, to),
			"ForgedMetal"
		)
		buildWallLantern(m, at(sx * (hw - 0.1), floorY + 6.2, -hd - 0.35))
	end

	-- вывеска SHOP на цепях: кованая перекладина на двух стойках над козырьком
	local signZ = -hd + 0.9
	local barY = eave + rise + 1.7
	for _, sx in { -1, 1 } do
		part(
			m,
			"SignPost",
			V3(0.22, barY - eave + 0.6, 0.22),
			at(sx * 3.7, (barY + eave) / 2 + 0.1, signZ),
			"ForgedMetal"
		)
		part(
			m,
			"SignFinial",
			V3(0.42, 0.42, 0.42),
			at(sx * 3.7, barY + 0.55, signZ),
			"Bronze",
			{ Shape = Enum.PartType.Ball }
		)
		part(
			m,
			"SignStrut",
			V3(0.12, 1.1, 0.12),
			at(sx * 3.25, barY - 0.4, signZ) * CFrame.Angles(0, 0, sx * rad(45)),
			"ForgedMetal"
		)
	end
	part(m, "SignBar", V3(7.8, 0.22, 0.22), at(0, barY, signZ), "ForgedMetal")
	local signH = 2.3
	local signTop = barY - 0.75
	for _, sx in { -1, 1 } do
		chain(m, at(sx * 2.6, barY - 0.1, signZ), barY - 0.1 - signTop)
	end
	local signCF = at(0, signTop - signH / 2, signZ)
	local board = part(m, "SignBoard", V3(6.6, signH, 0.35), signCF, "DarkWood", { Shadow = true })
	for _, sy in { -1, 1 } do
		part(m, "SignTrim", V3(6.9, 0.16, 0.45), signCF * CF(0, sy * (signH / 2 + 0.02), 0), "ForgedMetal")
	end
	for _, sx in { -1, 1 } do
		part(m, "SignTrim", V3(0.16, signH + 0.2, 0.45), signCF * CF(sx * 3.37, 0, 0), "ForgedMetal")
		for _, sy in { -1, 1 } do
			for _, sz in { -1, 1 } do
				part(
					m,
					"Rivet",
					V3(0.16, 0.16, 0.16),
					signCF * CF(sx * 3.05, sy * 0.85, sz * 0.2),
					"Bronze",
					{ Shape = Enum.PartType.Ball }
				)
			end
		end
	end
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		local g = Instance.new("SurfaceGui")
		g.Name = "SignText"
		g.Face = face
		g.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		g.PixelsPerStud = 60
		g.LightInfluence = 0.35
		g.Parent = board
		local t = Instance.new("TextLabel")
		t.BackgroundTransparency = 1
		t.AnchorPoint = Vector2.new(0.5, 0.5)
		t.Position = UDim2.fromScale(0.5, 0.52)
		t.Size = UDim2.fromScale(0.78, 0.74)
		t.Text = S.Sign
		t.TextScaled = true
		t.FontFace = Font.new("rbxasset://fonts/families/Merriweather.json", Enum.FontWeight.Heavy)
		t.TextColor3 = Color3.fromRGB(242, 214, 150)
		t.Parent = g
		local st = Instance.new("UIStroke")
		st.Color = Color3.fromRGB(46, 30, 20)
		st.Thickness = 3
		st.Parent = t
		local grad = Instance.new("UIGradient")
		grad.Rotation = 90
		grad.Color = ColorSequence.new(Color3.fromRGB(255, 236, 190), Color3.fromRGB(212, 168, 83))
		grad.Parent = t
	end

	-- прилавок
	local counterZ = -hd + 1.9
	part(m, "Counter", V3(W - 3, 2.4, 1.4), at(-0.3, floorY + 1.2, counterZ), "WoodPlanks", solid)
	part(
		m,
		"CounterTop",
		V3(W - 2.4, 0.3, 1.9),
		at(-0.3, floorY + 2.55, counterZ - 0.1),
		"WarmWood",
		{ Collide = true, Shadow = true }
	)
	part(m, "CounterBase", V3(W - 2.8, 0.5, 1.5), at(-0.3, floorY + 0.25, counterZ), "HubWall")
	for _, x in { -4.6, -1.5, 1.5, 4.0 } do
		part(m, "CounterTrim", V3(0.3, 2.0, 0.12), at(x, floorY + 1.3, counterZ - 0.72), "DarkWood")
	end
	local topY = floorY + 2.7
	-- на прилавке: клинок на подставке, зелья, книга учёта, мешочек с монетами
	part(m, "BladeStand", V3(2.6, 0.2, 0.6), at(-3.6, topY + 0.1, counterZ - 0.1), "DarkWood")
	part(m, "Blade", V3(2.6, 0.08, 0.34), at(-3.5, topY + 0.32, counterZ - 0.1), "Steel")
	part(m, "Guard", V3(0.14, 0.14, 0.8), at(-2.15, topY + 0.32, counterZ - 0.1), "Brass")
	part(m, "Grip", V3(0.7, 0.16, 0.16), at(-1.7, topY + 0.32, counterZ - 0.1), "DarkWood")
	for i, c in { Color3.fromRGB(206, 72, 72), Color3.fromRGB(84, 160, 210), Color3.fromRGB(206, 72, 72) } do
		cylV(
			m,
			"Flask",
			0.22,
			0.7,
			at(1.6 + i * 0.55, topY + 0.35, counterZ),
			nil,
			{ Material = Enum.Material.Glass, Color = c, Transparency = 0.15 }
		)
		cylV(m, "Cork", 0.1, 0.18, at(1.6 + i * 0.55, topY + 0.78, counterZ), "WarmWood")
	end
	part(m, "Ledger", V3(1, 0.18, 0.75), at(-0.6, topY + 0.09, counterZ - 0.2) * Ry(12), "Paper")
	part(m, "LedgerCover", V3(1.04, 0.06, 0.79), at(-0.6, topY + 0.02, counterZ - 0.2) * Ry(12), "ClothRust")
	part(
		m,
		"CoinPouch",
		V3(0.5, 0.45, 0.5),
		at(4.4, topY + 0.22, counterZ),
		"Burlap",
		{ Shape = Enum.PartType.Ball }
	)
	for i = 0, 2 do
		cylV(m, "Coin", 0.16, 0.05, at(4.0 - i * 0.12, topY + 0.03 + i * 0.05, counterZ - 0.4), "Brass")
	end

	-- задняя стена: полка с зельями, щит со скрещёнными клинками, стойка с мечами, бочки
	local backZ = hd - 0.55
	part(m, "Shelf", V3(W - 3, 0.25, 0.8), at(0, floorY + 3.6, backZ - 0.1), "WarmWood")
	for i = 0, 6 do
		local c = GOODS_COLORS[i % 3 + 1]
		part(
			m,
			"Bottle",
			V3(0.45, 0.7, 0.45),
			at(-3.6 + i * 1.2, floorY + 4.08, backZ - 0.1),
			nil,
			{ Material = Enum.Material.Glass, Color = c, Transparency = 0.15 }
		)
	end
	local crest = at(0, floorY + 6.2, backZ + 0.15)
	cylX(m, "Shield", 1.15, 0.2, crest * Ry(90), "ClothRust", { Shadow = true })
	cylX(m, "ShieldRim", 1.25, 0.14, crest * CF(0, 0, 0.05) * Ry(90), "Bronze")
	for _, a in { 40, -40 } do
		local s = crest * CF(0, 0, -0.2) * CFrame.Angles(0, 0, rad(a))
		part(m, "WallBlade", V3(0.14, 3.6, 0.36), s * CF(0, 0.3, 0), "Steel")
		part(m, "WallGuard", V3(0.9, 0.14, 0.2), s * CF(0, -1.55, 0), "Brass")
		part(m, "WallGrip", V3(0.16, 0.75, 0.16), s * CF(0, -2.0, 0), "DarkWood")
	end
	local rack = at(hw - 1.4, floorY, 1.2)
	part(m, "RackBase", V3(1.2, 0.3, 2.6), rack * CF(0, 0.15, 0), "DarkWood")
	part(m, "RackRail", V3(1.2, 0.2, 2.6), rack * CF(0, 2.3, 0), "DarkWood")
	for i = 0, 2 do
		local s = rack * CF(0, 1.8, -0.8 + i * 0.8) * CFrame.Angles(0, 0, rad(-6))
		part(m, "RackBlade", V3(0.12, 3, 0.32), s * CF(0, 0.4, 0), "Steel")
		part(m, "RackGuard", V3(0.18, 0.12, 0.8), s * CF(0, -1.1, 0), "Brass")
	end
	for i, z in { 0.6, 1.9 } do
		cylV(
			m,
			"Barrel",
			0.65,
			1.6,
			at(-hw + 1.3, floorY + 0.8, z),
			"WarmWood",
			{ Collide = i == 1, Shadow = true }
		)
		cylV(m, "Hoop", 0.68, 0.12, at(-hw + 1.3, floorY + 1.2, z), "ForgedMetal")
	end
	part(m, "Crate", V3(1.2, 1, 1.2), at(-hw + 1.3, floorY + 2.1, 1.2) * Ry(10), "WoodPlanks")
	-- тёплый свет внутри
	local glow =
		part(m, "InteriorLight", V3(0.4, 0.4, 0.4), at(0, wallTop - 0.8, 0.5), nil, { Transparency = 1 })
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 196, 128)
	light.Range = 14
	light.Brightness = 0.8
	light.Shadows = false
	light:SetAttribute("DN_Brightness", 0.8)
	light.Parent = glow

	-- торговец за прилавком и якорь окна магазина (ShopService вешает на него ProximityPrompt)
	local merchant = buildMerchant(m, at(-0.3, floorY, counterZ + 1.8), S.Merchant, S.ShopId)
	local anchor =
		part(m, "ShopAnchor", V3(1, 1, 1), at(-0.3, floorY + 4.2, counterZ - 0.6), nil, { Transparency = 1 })
	anchor:SetAttribute("ShopId", S.ShopId)
	game:GetService("CollectionService"):AddTag(anchor, "ShopStall")
	return ("лавка SHOP: торговец %s, якорь %s"):format(
		if merchant then "есть" else "НЕ СОЗДАН",
		anchor:GetFullName()
	)
end

---------------------------------------------------------------------------
-- Кузня
---------------------------------------------------------------------------

local function buildSmithy(root: Instance)
	local S = Hub.Smithy
	local f = folder(root, "Smithy")
	local zf = frame(S.R, S.Th, 0, 0, 0)
	local function local_(v: Vector2, a: number?)
		return grounded(zf * CF(v.X, 0, v.Y) * Ry(a or faceTo(v, Vector2.zero)))
	end

	-- горн: каменный очаг, угли, огонь, вытяжка и труба, навес
	do
		local cf = local_(S.Forge)
		local m = model(f, "Forge")
		local function at(x, y, z)
			return cf * CF(x, y, z)
		end
		part(m, "Hearth", V3(6, 3, 4.5), at(0, 1.5, 0.5), "HubTower", { Collide = true, Shadow = true })
		part(m, "HearthRim", V3(6.4, 0.4, 4.9), at(0, 3.2, 0.5), "Bronze")
		local coals = part(m, "Coals", V3(3.6, 0.4, 2.6), at(0, 3.4, 0.3), "GlowForge")
		local fire = Instance.new("Fire")
		fire.Size = 4
		fire.Heat = 7
		fire.Color = Color3.fromRGB(255, 140, 60)
		fire.SecondaryColor = Color3.fromRGB(255, 220, 120)
		fire.Parent = coals
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(255, 150, 80)
		light.Range = 14
		light.Brightness = 1.4
		light.Shadows = false
		light.Parent = coals
		part(m, "Hood", V3(5, 1.2, 3.6), at(0, 7.2, 1), "Brick", { Shadow = true })
		part(m, "Chimney", V3(2.4, 7, 2.4), at(0, 11.3, 1.6), "Brick", { Shadow = true })
		part(m, "ChimneyCap", V3(3, 0.5, 3), at(0, 15, 1.6), "HubWallCap")
		for _, x in { -3.6, 3.6 } do
			part(m, "Post", V3(0.5, 8, 0.5), at(x, 4, -2.6), "DarkWood", { Collide = true })
		end
		part(
			m,
			"Roof",
			V3(9, 0.4, 6.5),
			at(0, 8.4, 0.2) * CFrame.Angles(rad(-14), 0, 0),
			"RoofBrown",
			{ Shadow = true }
		)
		part(m, "Bellows", V3(1.6, 0.8, 2.2), at(3.8, 1.2, 1), "DarkWood")
	end

	-- наковальня на пне
	do
		local cf = local_(S.Anvil, 30)
		local m = model(f, "Anvil")
		cylV(m, "Stump", 1.2, 1.6, cf * CF(0, 0.8, 0), "WarmWood", { Collide = true, Shadow = true })
		part(m, "Foot", V3(1.6, 0.4, 1.1), cf * CF(0, 1.8, 0), "ForgedMetal")
		part(m, "Waist", V3(0.9, 0.6, 0.7), cf * CF(0, 2.3, 0), "ForgedMetal")
		part(m, "Face", V3(2.4, 0.6, 1.1), cf * CF(0, 2.9, 0), "ForgedMetal", { Shadow = true })
		part(m, "Horn", V3(1, 0.45, 0.6), cf * CF(-1.6, 2.95, 0), "ForgedMetal")
		part(m, "Hammer", V3(0.25, 0.25, 1.4), cf * CF(0.4, 3.35, 0) * Ry(20), "DarkWood")
		part(m, "HammerHead", V3(0.5, 0.4, 0.4), cf * CF(0.65, 3.35, -0.6), "ForgedMetal")
	end

	-- оружейная стойка с клинками
	do
		local cf = local_(S.Rack)
		local m = model(f, "WeaponRack")
		for _, x in { -2.6, 2.6 } do
			part(m, "Post", V3(0.4, 4.6, 0.4), cf * CF(x, 2.3, 0), "DarkWood", { Collide = true })
		end
		part(m, "Rail", V3(5.6, 0.3, 0.5), cf * CF(0, 1.1, 0), "WarmWood")
		part(m, "Rail", V3(5.6, 0.3, 0.5), cf * CF(0, 3.9, 0), "WarmWood")
		for i = 0, 3 do
			local x = -1.8 + i * 1.2
			local s = cf * CF(x, 2.6, -0.35) * CFrame.Angles(rad(-8), 0, 0)
			part(m, "Blade", V3(0.16, 3.2, 0.45), s * CF(0, 0.3, 0), "Steel")
			part(m, "Guard", V3(0.25, 0.14, 1), s * CF(0, -1.35, 0), "Brass")
			part(m, "Grip", V3(0.18, 0.8, 0.18), s * CF(0, -1.85, 0), "DarkWood")
		end
	end

	-- точило
	do
		local cf = local_(S.Grindstone)
		local m = model(f, "Grindstone")
		cylX(m, "Wheel", 1.1, 0.5, cf * CF(0, 1.9, 0) * Ry(90), "HubStoneRim", { Shadow = true })
		for _, z in { -0.6, 0.6 } do
			part(m, "Leg", V3(0.3, 2, 0.3), cf * CF(0, 1, z), "DarkWood")
		end
		part(m, "Base", V3(1.4, 0.4, 2), cf * CF(0, 0.2, 0), "DarkWood", { Collide = true })
	end

	-- бочка для закалки
	do
		local cf = local_(S.Quench, 0)
		local m = model(f, "QuenchTub")
		cylV(m, "Tub", 1.2, 2, cf * CF(0, 1, 0), "WarmWood", { Collide = true, Shadow = true })
		cylV(m, "Hoop", 1.25, 0.2, cf * CF(0, 1.6, 0), "ForgedMetal")
		cylV(m, "Water", 1.05, 0.1, cf * CF(0, 1.98, 0), "Water")
	end

	buildCart(f, grounded(zf * CF(S.Cart.Local.X, 0, S.Cart.Local.Y) * Ry(S.Cart.Angle)), "Crates")
end

---------------------------------------------------------------------------
-- Гильдия / таверна и доска заданий
---------------------------------------------------------------------------

local function buildGuildHall(root: Instance)
	local H = Hub.Quest.Hall
	local m = model(root, "GuildHall")
	local cf = grounded(frame(H.R, H.Th, 0, 0, 0))
	local function at(x, y, z)
		return cf * CF(x, y, z)
	end
	local w, d = H.Width, H.Depth
	local fz = -d / 2 -- фасад (к центру города)
	local solid = { Collide = true, Shadow = true }
	part(m, "Foundation", V3(w + 1, 1, d + 1), at(0, 0.3, 0), "HubTower", solid)
	part(m, "Ground", V3(w, 8.5, d), at(0, 5, 0), "HubWall", solid)
	part(m, "Floor2", V3(w + 0.8, 7, d + 0.8), at(0, 12.75, 0), "Plaster", solid)
	part(m, "Ledge", V3(w + 1.4, 0.6, d + 1.4), at(0, 9.3, 0), "DarkWood", { Shadow = true })
	-- фахверк на фасаде и задней стене
	for _, side in { -1, 1 } do
		local z = side * (d / 2 + 0.55)
		for i = 0, 6 do
			part(m, "Beam", V3(0.6, 7, 0.3), at(-w / 2 + i * (w / 6), 12.75, z), "DarkWood")
		end
		part(m, "Beam", V3(w + 0.8, 0.6, 0.3), at(0, 15.95, z), "DarkWood")
	end
	-- окна (ночью светятся: WindowGlass)
	for _, x in { -11, -6, 6, 11 } do
		part(m, "Window", V3(2.4, 3, 0.2), at(x, 5.2, fz - 0.1), "WindowGlass")
		part(m, "Sill", V3(3, 0.3, 0.6), at(x, 3.55, fz - 0.3), "WarmWood")
	end
	for _, x in { -11.67, -2.33, 2.33, 11.67 } do
		part(m, "Window", V3(2.4, 2.8, 0.2), at(x, 12.6, fz - 0.5), "WindowGlass")
	end
	-- дверь, ступени, вывеска, фонари у входа
	part(m, "Door", V3(4, 6.4, 0.3), at(0, 3.7, fz - 0.15), "DarkWood")
	part(m, "DoorFrame", V3(5, 0.6, 0.5), at(0, 7.1, fz - 0.2), "Bronze")
	part(m, "Step", V3(8, 0.5, 2.6), at(0, 0.25, fz - 1.3), "HubStoneRim", { Collide = true })
	local sign = part(m, "Sign", V3(16, 2.2, 0.4), at(0, 8.4, fz - 0.9), "WarmWood", { Shadow = true })
	label(sign, Enum.NormalId.Front, H.Sign)
	for _, x in { -3.4, 3.4 } do
		buildWallLantern(m, at(x, 6, fz - 1.1))
	end
	-- двускатная крыша и ступенчатые фронтоны
	local roofTop = 16.25
	local slope = math.rad(32)
	local halfD = d / 2 + 0.6
	local len = halfD / math.cos(slope) + 0.8
	local rise = halfD * math.tan(slope)
	for _, s in { -1, 1 } do
		local c = at(0, roofTop + rise / 2, s * halfD / 2) * CFrame.Angles(s * slope, 0, 0)
		part(m, "Roof", V3(w + 2, 0.8, len), c, "RoofRed", { Collide = true, Shadow = true })
	end
	local steps = 5
	for i = 0, steps - 1 do
		local h = rise / steps
		local depth = d * (1 - (i + 0.5) / steps)
		for _, x in { -w / 2, w / 2 } do
			part(
				m,
				"Gable",
				V3(0.6, h, depth),
				at(x, roofTop + h * (i + 0.5), 0),
				"Plaster",
				{ Shadow = true }
			)
		end
	end
	part(m, "Ridge", V3(w + 2.2, 0.6, 0.8), at(0, roofTop + rise + 0.2, 0), "DarkWood")
	part(m, "Chimney", V3(2.2, 6, 2.2), at(9, roofTop + rise, 3), "Brick", { Shadow = true })
	-- знамёна гильдии по сторонам двери
	for _, x in { -7.5, 7.5 } do
		part(m, "Banner", V3(2.4, 5, 0.15), at(x, 12.4, fz - 0.75), "ClothBanner")
	end
end

local function buildQuestBoard(root: Instance)
	local B = Hub.Quest.Board
	local m = model(root, "QuestBoard")
	m:SetAttribute("NpcRole", "EventBoard")
	local cf = grounded(frame(B.R, B.Th, B.X, 0, 0))
	local function at(x, y, z)
		return cf * CF(x, y, z)
	end
	for _, x in { -3.6, 3.6 } do
		part(m, "Post", V3(0.5, 6.4, 0.5), at(x, 3.2, 0), "DarkWood", { Collide = true, Shadow = true })
	end
	part(m, "Board", V3(7, 4.2, 0.4), at(0, 3.9, 0), "WarmWood", { Collide = true, Shadow = true })
	part(m, "Trim", V3(7.6, 0.4, 0.55), at(0, 6.05, 0), "DarkWood")
	part(m, "Trim", V3(7.6, 0.4, 0.55), at(0, 1.75, 0), "DarkWood")
	for _, s in { -1, 1 } do
		part(
			m,
			"Roof",
			V3(8.4, 0.25, 1.5),
			at(0, 6.75, s * 0.55) * CFrame.Angles(s * rad(28), 0, 0),
			"RoofRed",
			{ Shadow = true }
		)
	end
	local header = part(m, "Header", V3(5.2, 0.9, 0.2), at(0, 5.4, -0.3), "Bronze")
	label(header, Enum.NormalId.Front, B.Title)
	-- записки и свитки
	local notes = {
		{ -2.4, 4.2, 6 },
		{ -0.9, 4.4, -4 },
		{ 0.7, 4.1, 3 },
		{ 2.3, 4.3, -7 },
		{ -1.8, 2.8, -3 },
		{ 0.2, 2.7, 5 },
		{ 2.1, 2.9, 2 },
	}
	local tints =
		{ Color3.fromRGB(240, 228, 196), Color3.fromRGB(236, 214, 170), Color3.fromRGB(250, 238, 214) }
	for i, n in notes do
		part(
			m,
			"Note",
			V3(1.1, 1.3, 0.06),
			at(n[1], n[2], -0.24) * CFrame.Angles(0, 0, rad(n[3])),
			"Paper",
			{ Color = tints[i % 3 + 1] }
		)
		part(m, "Pin", V3(0.14, 0.14, 0.1), at(n[1], n[2] + 0.5, -0.3), "Bronze")
	end
	part(m, "Ledge", V3(7, 0.25, 0.7), at(0, 1.55, -0.45), "WarmWood")
	for i = 0, 1 do
		cylX(m, "Scroll", 0.2, 1.4, at(-1.4 + i * 2.6, 1.85, -0.5), "Paper")
		cylX(m, "Ribbon", 0.22, 0.2, at(-1.4 + i * 2.6, 1.85, -0.5), "AwningRed")
	end
	-- точка под стартового квестового NPC
	local q = Hub.Quest.QuestGiver
	local spot = part(
		root,
		"QuestGiverSpot",
		V3(2, 1, 2),
		grounded(frame(q.R, q.Th, q.X, 0, 0)) * CF(0, 0.5, 0),
		nil,
		{ Transparency = 1 }
	)
	spot:SetAttribute("NpcRole", "QuestGiver")
end

---------------------------------------------------------------------------
-- Декор
---------------------------------------------------------------------------

local function buildSignpost(parent: Instance, spec)
	local m = model(parent, "Signpost")
	local p = Hub.at(spec.R, spec.Th, spec.X, 0)
	local g = groundAt(p.X, p.Y)
	local base = CF(p.X, g, p.Y)
	part(m, "Post", V3(0.45, 7, 0.45), base * CF(0, 3.5, 0), "DarkWood", { Collide = true, Shadow = true })
	part(m, "Top", V3(0.7, 0.4, 0.7), base * CF(0, 7.2, 0), "Bronze")
	part(m, "Foot", V3(1.4, 0.4, 1.4), base * CF(0, 0.2, 0), "HubTower")
	for i, entry in spec.To do
		local text, target = entry[1], entry[2]
		local y = 6.3 - (i - 1) * 0.95
		local here = Vector3.new(p.X, g + y, p.Y)
		local dir = Vector3.new(target.X - p.X, 0, target.Y - p.Y)
		if dir.Magnitude < 0.1 then
			dir = Vector3.new(0, 0, -1)
		end
		dir = dir.Unit
		-- ось X доски — к цели; доска торчит от столба в сторону цели
		local cf = CFrame.fromMatrix(here + dir * 1.6, dir, Vector3.yAxis)
		local board = part(m, "Arrow", V3(3.2, 0.75, 0.18), cf, "WarmWood")
		label(board, Enum.NormalId.Front, "← " .. text, nil, 50)
		label(board, Enum.NormalId.Back, text .. " →", nil, 50)
		part(m, "Tip", V3(0.5, 0.5, 0.16), cf * CF(1.7, 0, 0) * CFrame.Angles(0, 0, rad(45)), "WarmWood")
	end
end

local function buildWell(parent: Instance)
	local W = Hub.Decor.Well
	local p = Hub.pos(W.R, W.Th)
	local cf = CF(p.X, groundAt(p.X, p.Y), p.Y) * Ry(Hub.facing(W.Th))
	local m = model(parent, "Well")
	cylV(m, "Ring", 2.6, 2.4, cf * CF(0, 1.2, 0), "HubStoneRim", { Collide = true, Shadow = true })
	cylV(m, "Rim", 2.8, 0.3, cf * CF(0, 2.45, 0), "HubWallCap")
	cylV(m, "Water", 2.1, 0.1, cf * CF(0, 2.3, 0), "Water")
	for _, x in { -2.3, 2.3 } do
		part(m, "Post", V3(0.4, 4.6, 0.4), cf * CF(x, 4.6, 0), "DarkWood", { Collide = true })
	end
	cylX(m, "Axle", 0.18, 5, cf * CF(0, 5.2, 0), "DarkWood")
	part(m, "Crank", V3(0.15, 0.9, 0.15), cf * CF(2.7, 4.9, 0), "ForgedMetal")
	part(m, "Rope", V3(0.08, 2, 0.08), cf * CF(0, 4.15, 0), "Burlap")
	cylV(m, "Bucket", 0.45, 0.7, cf * CF(0, 2.9, 0), "WarmWood")
	for _, s in { -1, 1 } do
		part(
			m,
			"Roof",
			V3(5.8, 0.25, 2.2),
			cf * CF(0, 7.4, s * 0.85) * CFrame.Angles(s * rad(35), 0, 0),
			"RoofRed",
			{ Shadow = true }
		)
	end
end

local function buildPlanters(parent: Instance): number
	local decor = path({ "World", "SafeZone", "Decor" })
	local trees = {}
	if decor then
		for _, c in decor:GetChildren() do
			if c:IsA("Model") and c.Name == "Tree" then
				table.insert(trees, c)
			end
		end
	end
	local moved = 0
	for i, spec in Hub.Decor.Planters do
		local p = Hub.pos(spec.R, spec.Th)
		local g = groundAt(p.X, p.Y)
		local m = model(parent, "Planter")
		cylV(m, "Stone", 3.3, 1.2, CF(p.X, g + 0.6, p.Y), "HubStoneRim", { Collide = true, Shadow = true })
		cylV(m, "Rim", 3.45, 0.2, CF(p.X, g + 1.2, p.Y), "Bronze")
		cylV(m, "Soil", 2.8, 0.1, CF(p.X, g + 1.26, p.Y), "HubLawn")
		local tree = trees[i]
		if tree then
			local cf, size = tree:GetBoundingBox()
			local bottom = cf.Y - size.Y / 2
			tree:PivotTo(tree:GetPivot() + Vector3.new(p.X - cf.X, g + 1.0 - bottom, p.Y - cf.Z))
			moved += 1
		end
	end
	return moved
end

---------------------------------------------------------------------------
-- Поляна за главными воротами
---------------------------------------------------------------------------

local function buildGlade(root: Instance): number
	local G = Hub.Glade
	local spawns = ensurePath({ "World", "Spawns", "Enemies" })
	for i, v in G.Dummies do
		local g = groundAt(v.X, v.Y)
		local m = model(root, "TrainingSpot_" .. i)
		cylV(m, "Mat", 3.6, 0.4, CF(v.X, g + 0.2, v.Y), "HubPaving", { Collide = true })
		cylV(m, "MatRim", 3.8, 0.3, CF(v.X, g + 0.15, v.Y), "Bronze")
		local name = "Dummy_" .. i
		local point = spawns:FindFirstChild(name) or Instance.new("Part")
		point.Name = name
		point.Size = V3(2, 1, 2)
		point.Anchored = true
		point.CanCollide = false
		point.CanQuery = false
		point.CanTouch = false
		point.Transparency = 1
		point.CFrame = CF(v.X, g + 1, v.Y)
		point.Parent = spawns
	end
	-- табличка «Тренировка» между манекенами
	do
		local v = (G.Dummies[1] + G.Dummies[2]) / 2
		local g = groundAt(v.X, v.Y)
		local m = model(root, "TrainingSign")
		part(m, "Post", V3(0.4, 4, 0.4), CF(v.X, g + 2, v.Y), "DarkWood", { Collide = true })
		local b = part(m, "Board", V3(4.4, 1.2, 0.2), CF(v.X, g + 3.6, v.Y) * Ry(180), "WarmWood")
		label(b, Enum.NormalId.Front, "ТРЕНИРОВКА")
		label(b, Enum.NormalId.Back, "ТРЕНИРОВКА")
	end
	-- стилизованные валуны: 2–3 повёрнутых блока
	for i, v in G.Boulders do
		local rng = Random.new(i * 7919)
		local g = groundAt(v.X, v.Y)
		local m = model(root, "Boulder")
		for k = 1, 2 + i % 2 do
			local s = V3(rng:NextNumber(3.5, 6), rng:NextNumber(2.5, 4.5), rng:NextNumber(3.5, 5.5))
				* (if k == 1 then 1 else 0.65)
			local off = if k == 1
				then Vector3.zero
				else V3(rng:NextNumber(-2.5, 2.5), 0, rng:NextNumber(-2.5, 2.5))
			local rot = CFrame.Angles(
				rad(rng:NextNumber(-12, 12)),
				rad(rng:NextNumber(0, 90)),
				rad(rng:NextNumber(-12, 12))
			)
			part(
				m,
				"Rock",
				s,
				CF(v.X + off.X, g + s.Y * 0.4, v.Y + off.Z) * rot,
				"StoneBlue",
				{ Collide = true, Shadow = true }
			)
		end
	end
	-- руины: обломанные колонны и упавшая колонна
	for _, c in G.Columns do
		local g = groundAt(c.At.X, c.At.Y)
		local m = model(root, "RuinColumn")
		part(
			m,
			"Base",
			V3(3.2, 0.8, 3.2),
			CF(c.At.X, g + 0.4, c.At.Y),
			"HubWallCap",
			{ Collide = true, Shadow = true }
		)
		cylV(
			m,
			"Shaft",
			1.1,
			c.Height,
			CF(c.At.X, g + 0.8 + c.Height / 2, c.At.Y),
			"HubWall",
			{ Collide = true, Shadow = true }
		)
		part(
			m,
			"Break",
			V3(1.8, 0.8, 1.6),
			CF(c.At.X, g + 0.8 + c.Height, c.At.Y) * CFrame.Angles(rad(14), rad(30), rad(-10)),
			"HubWall",
			{ Shadow = true }
		)
	end
	do
		local F = G.Fallen
		local g = groundAt(F.At.X, F.At.Y)
		local m = model(root, "FallenColumn")
		local cf = CF(F.At.X, g + 1, F.At.Y) * Ry(F.Angle)
		cylX(m, "Shaft", 1.1, F.Length, cf, "HubWall", { Collide = true, Shadow = true })
		part(
			m,
			"Capital",
			V3(1.2, 3, 3),
			cf * CF(F.Length / 2 + 0.5, 0.4, 0),
			"HubWallCap",
			{ Collide = true, Shadow = true }
		)
	end
	return #G.Dummies
end

---------------------------------------------------------------------------
-- NPC, точка появления, безопасная зона
---------------------------------------------------------------------------

local function relocateNpcs(): { string }
	local done = {}
	for _, spec in Hub.Npcs do
		local m = path(spec.Path)
		if not m then
			table.insert(done, "⚠ нет " .. table.concat(spec.Path, "."))
			continue
		end
		local front = m:GetAttribute("HubFront") or spec.Front
		local want = Hub.facing(spec.Th)
		local target = Hub.at(spec.R, spec.Th, spec.X, 0)
		local pivot = m:GetPivot()
		m:PivotTo(CF(pivot.Position) * Ry(want - front) * pivot.Rotation)
		local cf, size = m:GetBoundingBox()
		local g = groundAt(target.X, target.Y)
		m:PivotTo(m:GetPivot() + V3(target.X - cf.X, g - (cf.Y - size.Y / 2), target.Y - cf.Z))
		m:SetAttribute("HubFront", want)
		table.insert(done, m.Name)
	end
	return done
end

local function placeSpawn()
	local spawn = path({ "World", "Spawns", "Players", "SpawnLocation" })
	if not spawn then
		return "нет SpawnLocation"
	end
	local p = Hub.Center + Hub.Plaza.SpawnOffset
	-- невидимая и без коллизии, верх вровень с мостовой: игрок появляется прямо на площади
	spawn.CFrame = CF(p.X, Hub.Plaza.Top - spawn.Size.Y / 2 + 0.02, p.Y) * Ry(180) -- лицом к фонтану
	spawn.Transparency = 1
	spawn.CanCollide = false
	spawn.CanQuery = false
	spawn.CastShadow = false
	for _, d in spawn:GetDescendants() do
		if d:IsA("Decal") or d:IsA("Texture") then
			d.Transparency = 1
		end
	end
	return ("точка появления (%.0f, %.0f)"):format(p.X, p.Y)
end

local function buildSafeZone(root: Instance)
	local S = Hub.SafeZone
	local f = folder(root, "SafeZoneBounds")
	local step = S.Radius * 2 / S.Strips
	for i = 0, S.Strips - 1 do
		local z0 = -S.Radius + i * step
		local z1 = z0 + step
		local far = math.max(math.abs(z0), math.abs(z1))
		local half = math.sqrt(math.max(S.Radius ^ 2 - far ^ 2, 0))
		if half > 1 then
			local cf = CF(Hub.Center.X, S.Height / 2 - 5, Hub.Center.Y + (z0 + z1) / 2)
			local p = part(f, "SafeZoneBounds", V3(half * 2, S.Height, step), cf, nil, { Transparency = 1 })
			p:SetAttribute("SafeZone", true)
		end
	end
end

---------------------------------------------------------------------------
-- Сборка
---------------------------------------------------------------------------

function HubBuilder.build(): string
	Hub = freshRequire("Hub")
	Materials = freshRequire("Materials")
	local lines = {}
	local t0 = os.clock()

	table.insert(
		lines,
		("в бэкап (ServerStorage.%s): %d объектов старого города"):format(
			Hub.BackupName,
			retireOld()
		)
	)

	local parentPath = table.clone(Hub.FolderPath)
	local name = table.remove(parentPath)
	local parent = ensurePath(parentPath)
	local old = parent:FindFirstChild(name)
	if old then
		old:Destroy()
	end
	local root = Instance.new("Folder")
	root.Name = name

	-- пол — первым и сразу в мир: по нему рейкастом садится всё остальное
	local floor = buildFloor(root)
	root.Parent = parent
	groundFilter = { floor }
	local blocks = path({ "World", "SafeZone", "BlockTown", "Blocks" })
	if blocks then
		table.insert(groundFilter, blocks)
	end
	local landscape = path({ "World", "Landscape" })
	if landscape then
		table.insert(groundFilter, landscape)
	end
	task.wait()

	buildMonument(folder(root, "Plaza"))
	table.insert(lines, placeSpawn())
	local wall = buildWall(root)
	local towers = folder(root, "Towers")
	for _, th in Hub.Towers.At do
		buildTower(towers, th)
	end
	local gates = folder(root, "Gates")
	for _, g in Hub.Gates do
		buildGate(gates, g)
	end
	task.wait()

	local lamps = folder(root, "Lamps")
	local keyCount = 0
	for _, l in Hub.Lamps do
		local p = Hub.at(l.R, l.Th, l.X, 0)
		buildLamp(lamps, CF(p.X, groundAt(p.X, p.Y), p.Y) * Ry(Hub.facing(l.Th)), l.Key)
		if l.Key then
			keyCount += 1
		end
	end
	task.wait()

	buildMarket(root)
	table.insert(lines, buildShop(root))
	buildSmithy(root)
	local quest = folder(root, "Quest")
	buildGuildHall(quest)
	buildQuestBoard(quest)
	task.wait()

	local decor = folder(root, "Decor")
	for _, s in Hub.Decor.Signposts do
		buildSignpost(decor, s)
	end
	buildWell(decor)
	local trees = buildPlanters(decor)
	buildSafeZone(root)
	local npcs = relocateNpcs()

	-- поляна за воротами
	local gp = table.clone(Hub.GladePath)
	local gname = table.remove(gp)
	local gparent = ensurePath(gp)
	local gold = gparent:FindFirstChild(gname)
	if gold then
		gold:Destroy()
	end
	local glade = Instance.new("Folder")
	glade.Name = gname
	glade.Parent = gparent
	local dummies = buildGlade(glade)

	-- статистика
	local parts, shadows, colliders = 0, 0, 0
	for _, r in { root, glade } do
		for _, d in r:GetDescendants() do
			if d:IsA("BasePart") then
				parts += 1
				if d.CastShadow then
					shadows += 1
				end
				if d.CanCollide then
					colliders += 1
				end
			end
		end
	end
	table.insert(
		lines,
		("стена: %d сегментов, башен %d, ворот %d"):format(
			wall:GetAttribute("Segments"),
			#Hub.Towers.At,
			#Hub.Gates
		)
	)
	table.insert(
		lines,
		("фонарей %d (с тенями %d), клумб с деревьями %d, NPC перенесено: %s"):format(
			#Hub.Lamps,
			keyCount,
			trees,
			table.concat(npcs, ", ")
		)
	)
	table.insert(
		lines,
		("поляна: точек манекенов %d, валунов %d, колонн %d"):format(
			dummies,
			#Hub.Glade.Boulders,
			#Hub.Glade.Columns + 1
		)
	)
	table.insert(
		lines,
		("деталей %d: с тенью %d, с коллизией %d; %.1f с → %s"):format(
			parts,
			shadows,
			colliders,
			os.clock() - t0,
			root:GetFullName()
		)
	)

	if isEditMode() then
		pcall(function()
			game:GetService("ChangeHistoryService"):SetWaypoint("HubBuilder.build")
		end)
	end
	local text = "[Хаб] " .. table.concat(lines, "\n[Хаб] ")
	print(text)
	return text
end

return HubBuilder
