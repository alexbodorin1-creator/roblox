--!nonstrict

-- Стартовая деревня-хаб по Config/Village (коды_документация.md, разделы 25–26).
-- Папка-модуль: Kit (хелперы), Buildings (дома/грядка/мельница), Shop (магазин + торговец), Props (детали), Nature (деревья/лес/скалы).
-- Запуск из Studio (режим Edit, Command Bar или MCP):
--   require(game.ServerScriptService.Server.Tools.VillageBuilder:Clone()).build()
-- Отдельные шаги (каждый пересоздаёт только свою модель):
--   local VB = require(game.ServerScriptService.Server.Tools.VillageBuilder:Clone())
--   VB.SetupLighting() / VB.BuildTerrainAndRoads() / VB.BuildWallsAndGate() / VB.BuildPlaza()
--   VB.BuildHouses() / VB.BuildShop() / VB.BuildDecor() / VB.BuildFoliage() / VB.BuildWilderness()
--
-- Идемпотентно: build() удаляет Workspace.StarterVillage целиком и собирает заново.
-- Освещение до первого запуска сохраняется в ServerStorage.LightingBackup_BeforeVillage (атрибуты).

local Lighting = game:GetService("Lighting")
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

local VillageBuilder = {}

local Kit = require(script.Kit)
local root, section, commit, W, part, folder = Kit.root, Kit.section, Kit.commit, Kit.W, Kit.part, Kit.folder
local jitter, distToSeg, ring, gableRoof, steppedRoof =
	Kit.jitter, Kit.distToSeg, Kit.ring, Kit.gableRoof, Kit.steppedRoof

local C -- Config/Village, перечитывается при каждом build
local V3 = Vector3.new
local rad = math.rad
local UPRIGHT = CFrame.Angles(0, 0, math.pi / 2) -- ось цилиндра (X) → вертикаль

local function cfg()
	C = freshRequire("Village")
	Kit.init(C)
	return C
end

-- ── 1. Освещение ──────────────────────────────────────────────────────────

local function backupLighting()
	if ServerStorage:FindFirstChild("LightingBackup_BeforeVillage") then
		return
	end
	local b = Instance.new("Configuration")
	b.Name = "LightingBackup_BeforeVillage"
	for k in C.Lighting.Props do
		local ok, v = pcall(function()
			return Lighting[k]
		end)
		if ok then
			b:SetAttribute(k, v)
		end
	end
	for _, fx in Lighting:GetChildren() do
		if fx:IsA("PostEffect") or fx:IsA("Atmosphere") or fx:IsA("Sky") then
			fx:Clone().Parent = b
		end
	end
	b.Parent = ServerStorage
end

local function ensure(className: string): Instance
	local inst = Lighting:FindFirstChildOfClass(className)
	if not inst then
		inst = Instance.new(className)
		inst.Parent = Lighting
	end
	return inst
end

function VillageBuilder.SetupLighting()
	cfg()
	backupLighting()
	local L = C.Lighting
	for k, v in L.Props do
		Lighting[k] = v
	end
	local groups = {
		Atmosphere = L.Atmosphere,
		BloomEffect = L.Bloom,
		ColorCorrectionEffect = L.ColorCorrection,
		SunRaysEffect = L.SunRays,
		Sky = L.Sky, -- текстуры существующего Sky не трогаем, только параметры
	}
	for className, props in groups do
		local inst = ensure(className)
		for k, v in props do
			inst[k] = v
		end
		if inst:IsA("PostEffect") then
			inst.Enabled = true
		end
	end
	local dof = Lighting:FindFirstChildOfClass("DepthOfFieldEffect")
	if dof then
		dof.Enabled = false
	end
end

-- ── 2. Основание и дороги ─────────────────────────────────────────────────

function VillageBuilder.BuildTerrainAndRoads()
	cfg()
	local u = C.u
	local G, L = C.Ground, C.Layout
	local model = section("Ground")
	local Rx, Rz, PlazaR = u(L.Rx), u(L.Rz), u(L.PlazaR)
	local hx, hz = Rx + u(L.Margin), Rz + u(L.Margin)
	local cs = G.Cell
	local nx, nz = math.floor(2 * hx / cs), math.floor(2 * hz / cs)

	local roads = Kit.roads()

	-- классификация ячеек
	local kinds = table.create(nx * nz)
	for j = 0, nz - 1 do
		local z = -hz + (j + 0.5) * cs
		for i = 0, nx - 1 do
			local x = -hx + (i + 0.5) * cs
			local r = math.sqrt(x * x + z * z)
			local k
			if r <= PlazaR then
				k = "Plaza"
			else
				local road, curb = false, false
				for _, s in roads do
					local d = distToSeg(x, z, s[1], s[2], s[3], s[4])
					if d <= s[5] then
						road = true
						break
					elseif d <= s[5] + G.CurbWidth then
						curb = true
					end
				end
				if road then
					k = "Road"
				elseif curb or r <= PlazaR + G.CurbWidth then
					k = "Curb"
				elseif (x / Rx) ^ 2 + (z / Rz) ^ 2 <= 1 then
					k = "Lawn"
				else
					k = "Wild"
				end
			end
			kinds[j * nx + i + 1] = k
		end
	end

	-- жадное слияние в прямоугольники
	local used = table.create(nx * nz, false)
	local count = 0
	local sub = {}
	for name in G.Kinds do
		sub[name] = folder(model, name)
	end
	for j = 0, nz - 1 do
		for i = 0, nx - 1 do
			local idx = j * nx + i + 1
			if used[idx] then
				continue
			end
			local k = kinds[idx]
			local w = 1
			while i + w < nx and not used[idx + w] and kinds[idx + w] == k do
				w += 1
			end
			local h = 1
			while j + h < nz do
				local ok = true
				for a = 0, w - 1 do
					local id2 = (j + h) * nx + i + a + 1
					if used[id2] or kinds[id2] ~= k then
						ok = false
						break
					end
				end
				if not ok then
					break
				end
				h += 1
			end
			for b = 0, h - 1 do
				for a = 0, w - 1 do
					used[(j + b) * nx + i + a + 1] = true
				end
			end
			local spec = G.Kinds[k]
			local cx = -hx + (i + w / 2) * cs
			local cz = -hz + (j + h / 2) * cs
			local th = spec.Top - G.Bottom
			part(sub[k], {
				Name = k,
				Size = V3(w * cs, th, h * cs),
				CFrame = CFrame.new(cx, G.Bottom + th / 2, cz),
				Material = spec.Material,
				Color = jitter(spec.Color, cx, cz, spec.Jitter),
				Shadow = false,
			})
			count += 1
		end
	end

	-- внешние плиты дикой травы: до края видимости, без «обрыва мира» у стен
	local wild = G.Kinds.Wild
	local om = u(L.OuterMargin)
	local th = wild.Top - G.Bottom
	local y = G.Bottom + th / 2
	local outer = {
		{ 0, -hz - om / 2, 2 * (hx + om), om }, -- север
		{ 0, hz + om / 2, 2 * (hx + om), om }, -- юг
		{ -hx - om / 2, 0, om, 2 * hz }, -- запад
		{ hx + om / 2, 0, om, 2 * hz }, -- восток
	}
	for _, o in outer do
		part(sub.Wild, {
			Name = "WildOuter",
			Size = V3(o[3], th, o[4]),
			CFrame = CFrame.new(o[1], y, o[2]),
			Material = wild.Material,
			Color = wild.Color,
			Shadow = false,
		})
		count += 1
	end

	commit(model)
	return count
end

-- ── 3. Центральная площадь ────────────────────────────────────────────────

local function buildTree(parent: Model, base: Vector3)
	local T = C.Plaza.Tree
	local tree = folder(parent, "PlazaTree")
	local S = T.Scale or 1
	local function v(x, y, z)
		return V3(x * S, y * S, z * S)
	end
	local wood = { Material = Enum.Material.Wood, Color = T.Trunk }
	-- массивный ствол из двух ярусов и корни-клинья
	local o = table.clone(wood)
	o.Name, o.Size, o.CFrame = "Trunk", v(5, 14, 5), CFrame.new(base + v(0, 7, 0))
	part(tree, o)
	o = table.clone(wood)
	o.Name, o.Size, o.CFrame =
		"TrunkTop", v(4, 8, 4), CFrame.new(base + v(0.4, 17, -0.3)) * CFrame.Angles(0, rad(20), rad(4))
	part(tree, o)
	for i = 0, 3 do
		o = table.clone(wood)
		o.Name, o.Class = "Root", "WedgePart"
		o.Size = v(3, 3, 4)
		o.CFrame = CFrame.new(base)
			* CFrame.Angles(0, rad(90 * i + 45), 0)
			* CFrame.new(0, 1.5 * S, -4.2 * S)
			* CFrame.Angles(0, math.pi, 0)
		o.Collide = false
		part(tree, o)
	end
	-- ветви
	local branches = { { -35, 30, 9 }, { 25, -40, 10 }, { 140, 35, 8 }, { 220, -30, 8 } }
	for _, b in branches do
		o = table.clone(wood)
		o.Name, o.Collide = "Branch", false
		o.Size = v(1.8, 1.8, b[3])
		o.CFrame = CFrame.new(base + v(0, 17, 0))
			* CFrame.Angles(0, rad(b[1]), 0)
			* CFrame.Angles(rad(b[2]), 0, 0)
			* CFrame.new(0, 0, -b[3] * S / 2)
		part(tree, o)
	end
	-- угловатая крона из пересекающихся брусков
	local leaves = {
		{ v(26, 8, 20), v(0, 24, 0), 10 },
		{ v(18, 10, 24), v(-2, 26, 2), -18 },
		{ v(20, 7, 16), v(7, 29, -4), 32 },
		{ v(16, 8, 16), v(-8, 28, 6), -40 },
		{ v(14, 6, 14), v(1, 33, 0), 15 },
		{ v(10, 5, 12), v(10, 22, 6), 55 },
		{ v(12, 5, 10), v(-11, 22, -6), -25 },
	}
	for i, l in leaves do
		part(tree, {
			Name = "Leaves",
			Size = l[1],
			CFrame = CFrame.new(base + l[2]) * CFrame.Angles(0, rad(l[3]), 0),
			Material = Enum.Material.LeafyGrass,
			Color = T.Leaves[(i - 1) % #T.Leaves + 1],
			Collide = false,
		})
	end
end

local function buildWell(parent: Model, base: Vector3)
	local Wl = C.Plaza.Well
	local well = folder(parent, "Well")
	local stone = { Material = Enum.Material.Cobblestone, Color = Wl.Stone }
	ring(well, base + V3(0, 1.6, 0), 3.4, 1.6, 3.2, 10, stone)
	local cap = table.clone(stone)
	cap.Material, cap.Color = Enum.Material.Concrete, Color3.fromRGB(176, 172, 160)
	ring(well, base + V3(0, 3.4, 0), 3.4, 2, 0.5, 10, cap)
	part(well, {
		Name = "Water",
		Size = V3(0.4, 6, 6),
		CFrame = CFrame.new(base + V3(0, 1.2, 0)) * UPRIGHT,
		Shape = Enum.PartType.Cylinder,
		Material = Enum.Material.Glass,
		Color = Color3.fromRGB(70, 110, 140),
		Transparency = 0.25,
		Collide = false,
		Shadow = false,
	})
	local wood = { Material = Enum.Material.Wood, Color = C.Wall.Timber.Color }
	for _, sx in { -3.6, 3.6 } do
		local o = table.clone(wood)
		o.Name, o.Size, o.CFrame = "Post", V3(0.8, 7, 0.8), CFrame.new(base + V3(sx, 5.5, 0))
		part(well, o)
	end
	local o = table.clone(wood)
	o.Name, o.Size, o.CFrame, o.Collide = "Crank", V3(8, 0.6, 0.6), CFrame.new(base + V3(0, 7.4, 0)), false
	part(well, o)
	part(well, {
		Name = "Rope",
		Size = V3(0.15, 3, 0.15),
		CFrame = CFrame.new(base + V3(0, 5.8, 0)),
		Material = Enum.Material.Fabric,
		Color = Color3.fromRGB(160, 138, 100),
		Collide = false,
		Shadow = false,
	})
	part(well, {
		Name = "Bucket",
		Size = V3(1.2, 1.2, 1.2),
		CFrame = CFrame.new(base + V3(0, 4.1, 0)),
		Material = Enum.Material.WoodPlanks,
		Color = Color3.fromRGB(120, 86, 58),
		Collide = false,
	})
	gableRoof(well, CFrame.new(base + V3(0, 9, 0)) * CFrame.Angles(0, rad(90), 0), 9, 9, 3, {
		Name = "Roof",
		Material = Enum.Material.WoodPlanks,
		Color = Wl.Roof,
	})
	o = table.clone(wood)
	o.Name, o.Size, o.CFrame = "Ridge", V3(0.7, 0.7, 9.6), CFrame.new(base + V3(0, 12.1, 0))
	part(well, o)
end

function VillageBuilder.BuildPlaza()
	cfg()
	local P = C.Plaza
	local G = C.Ground
	local model = section("Plaza")
	local top = G.Kinds.Plaza.Top
	local PlazaR = C.u(C.Layout.PlazaR)

	-- светлое кольцо в мостовой
	local IR = P.InnerRing
	ring(folder(model, "InnerRing"), V3(0, top + 0.04, 0), PlazaR * IR.Radius, IR.Width, 0.12, 40, {
		Name = "Ring",
		Material = Enum.Material.Concrete,
		Color = IR.Color,
		Collide = false,
		Shadow = false,
	})

	-- клумба с деревом
	local Pl = P.Planter
	local planter = folder(model, "Planter")
	ring(planter, V3(0, top + Pl.Height / 2, 0), Pl.Radius, 1.6, Pl.Height, 24, {
		Name = "Rim",
		Material = Enum.Material.Cobblestone,
		Color = Pl.Stone,
	})
	part(planter, {
		Name = "Soil",
		Size = V3(Pl.Height - 0.2, Pl.Radius * 2, Pl.Radius * 2),
		CFrame = CFrame.new(0, top + (Pl.Height - 0.2) / 2, 0) * UPRIGHT,
		Shape = Enum.PartType.Cylinder,
		Material = Enum.Material.Grass,
		Color = Pl.Grass,
		Shadow = false,
	})
	buildTree(model, V3(0, top + Pl.Height - 0.2, 0))

	buildWell(model, V3(P.Well.Pos.X, top, P.Well.Pos.Y))

	-- точка появления: невидимая, без коллизии, лицом к дереву (на север)
	local sp = Instance.new("SpawnLocation")
	sp.Name = "VillageSpawn"
	sp.Anchored = true
	sp.Size = V3(8, 1, 8)
	local spPos = V3(P.Spawn.Pos.X, top - 0.5, P.Spawn.Pos.Y)
	local look = P.Spawn.LookAt or Vector2.new(0, 0)
	sp.CFrame = W(CFrame.lookAt(spPos, V3(look.X, spPos.Y, look.Y)))
	sp.Transparency = 1
	sp.CanCollide = false
	sp.CanQuery = false
	sp.CanTouch = false
	sp.CastShadow = false
	sp.Neutral = true
	sp.Enabled = P.Spawn.Enabled
	sp.Duration = 0
	for _, d in sp:GetChildren() do
		if d:IsA("Decal") then
			d:Destroy()
		end
	end
	sp.Parent = model

	-- маркер безопасной зоны (для PvpService/будущей логики — атрибут, как у SafeZoneBounds хаба)
	model:SetAttribute("SafeZone", true)

	commit(model)
end

-- ── 4. Внешняя стена и ворота ─────────────────────────────────────────────

local ellipsePoint = Kit.ellipsePoint

local function buildTower(parent: Model, cf: CFrame, size: number, height: number)
	local Wa = C.Wall
	local t = folder(parent, "Tower")
	part(t, {
		Name = "Plinth",
		Size = V3(size + 3, 3, size + 3),
		CFrame = cf * CFrame.new(0, 1.5, 0),
		Material = Wa.Plinth.Material,
		Color = Wa.Plinth.Color,
	})
	part(t, {
		Name = "Body",
		Size = V3(size, height, size),
		CFrame = cf * CFrame.new(0, height / 2, 0),
		Material = Wa.Body.Material,
		Color = Wa.Body.Color,
	})
	part(t, {
		Name = "Cap",
		Size = V3(size + 1.6, 1.2, size + 1.6),
		CFrame = cf * CFrame.new(0, height + 0.6, 0),
		Material = Wa.Cap.Material,
		Color = Wa.Cap.Color,
	})
	-- зубцы по углам и серединам
	local h = (size + 1.6) / 2 - 0.8
	for _, p in { { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 }, { 0, -1 }, { 0, 1 }, { -1, 0 }, { 1, 0 } } do
		part(t, {
			Name = "Merlon",
			Size = V3(1.6, 2.4, 1.6) + V3(p[1] == 0 and 1.4 or 0, 0, p[2] == 0 and 1.4 or 0),
			CFrame = cf * CFrame.new(p[1] * h, height + 2.4, p[2] * h),
			Material = Wa.Body.Material,
			Color = Wa.Body.Color,
		})
	end
	-- бойницы: тёмные узкие щели на 4 сторонах
	for i = 0, 3 do
		part(t, {
			Name = "Slit",
			Size = V3(0.9, 3.2, 0.3),
			CFrame = cf * CFrame.Angles(0, rad(90 * i), 0) * CFrame.new(0, height * 0.62, -size / 2 - 0.1),
			Material = Enum.Material.SmoothPlastic,
			Color = Color3.fromRGB(28, 30, 36),
			Collide = false,
			Shadow = false,
		})
	end
	-- блочная крыша на столбах
	local wood = { Material = Wa.Timber.Material, Color = Wa.Timber.Color }
	for _, p in { { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } } do
		local o = table.clone(wood)
		o.Name, o.Size, o.CFrame, o.Collide =
			"RoofPost",
			V3(0.9, 5, 0.9),
			cf * CFrame.new(p[1] * (size / 2 - 1), height + 3.7, p[2] * (size / 2 - 1)),
			false
		part(t, o)
	end
	steppedRoof(
		t,
		cf * CFrame.new(0, height + 6.2, 0),
		size + 2.4,
		5,
		1.4,
		{ Name = "Roof", Material = Wa.Roof.Material, Color = Wa.Roof.Color }
	)
end

local function buildGate(parent: Model)
	local Ga, Wa = C.Gate, C.Wall
	local gate = folder(parent, "VillageGate")
	gate:SetAttribute("Role", "MainEntrance")
	local top = C.Ground.Kinds.Lawn.Top
	local z = C.u(C.Layout.Rz)
	local ts = Ga.TowerSize
	local tx = Ga.Width / 2 + ts / 2
	local H = Ga.Height + 6 -- башни ворот вровень с перемычкой
	local stone = { Material = Wa.Body.Material, Color = Wa.Body.Color }

	for _, s in { -1, 1 } do
		local cf = CFrame.new(s * tx, top, z)
		part(gate, {
			Name = "GateTowerPlinth",
			Size = V3(ts + 2, 3, ts + 4),
			CFrame = cf * CFrame.new(0, 1.5, 0),
			Material = Wa.Plinth.Material,
			Color = Wa.Plinth.Color,
		})
		part(gate, {
			Name = "GateTower",
			Size = V3(ts, H, ts),
			CFrame = cf * CFrame.new(0, H / 2, 0),
			Material = Wa.Body.Material,
			Color = Wa.Body.Color,
		})
		-- угловые контрфорсы снаружи
		for _, sz in { -1, 1 } do
			part(gate, {
				Name = "Buttress",
				Class = "WedgePart",
				Size = V3(3, 10, 3),
				CFrame = cf
					* CFrame.new(s * (ts / 2 - 1.5), 5, sz * (ts / 2 + 1.5))
					* CFrame.Angles(0, if sz > 0 then math.pi else 0, 0),
				Material = Wa.Plinth.Material,
				Color = Wa.Plinth.Color,
			})
		end
		-- знамёна на внешней (южной) и внутренней стороне
		for _, face in { 1, -1 } do
			local bcf = cf * CFrame.new(0, H - 8, face * (ts / 2 + 0.25))
			part(gate, {
				Name = "Banner",
				Size = V3(5, 11, 0.3),
				CFrame = bcf,
				Material = Enum.Material.Fabric,
				Color = Ga.Banner,
				Collide = false,
				Shadow = false,
			})
			part(gate, {
				Name = "BannerTrim",
				Size = V3(5.6, 0.6, 0.5),
				CFrame = bcf * CFrame.new(0, 5.6, 0),
				Material = Enum.Material.Wood,
				Color = Wa.Timber.Color,
				Collide = false,
			})
			part(gate, {
				Name = "BannerEmblem",
				Size = V3(2, 2, 0.4),
				CFrame = bcf * CFrame.new(0, 1, 0) * CFrame.Angles(0, 0, rad(45)),
				Material = Enum.Material.SmoothPlastic,
				Color = Ga.Trim,
				Collide = false,
				Shadow = false,
			})
		end
	end

	-- каменная перемычка над проёмом и угловые «арочные» клинья
	local lintel = table.clone(stone)
	lintel.Name, lintel.Size, lintel.CFrame =
		"Lintel", V3(Ga.Width + 0.2, 6, ts - 2), CFrame.new(0, top + Ga.Height + 3, z)
	part(gate, lintel)
	for _, s in { -1, 1 } do
		part(gate, {
			Name = "ArchCorner",
			Class = "WedgePart",
			Size = V3(ts - 2, 3, 3),
			CFrame = CFrame.new(s * (Ga.Width / 2 - 1.5), top + Ga.Height - 1.5, z)
				* CFrame.Angles(0, rad(-90 * s), 0)
				* CFrame.Angles(0, 0, math.pi),
			Material = Wa.Cap.Material,
			Color = Wa.Cap.Color,
		})
	end
	part(gate, {
		Name = "Keystone",
		Size = V3(2.4, 3, ts - 1.2),
		CFrame = CFrame.new(0, top + Ga.Height + 1.5, z),
		Material = Wa.Cap.Material,
		Color = Wa.Cap.Color,
	})

	-- фахверковая надвратная башня поверх проёма и обеих башен
	local hw = Ga.Width + 2 * ts -- 48
	local hd = ts - 2
	local storyH = 8
	local y0 = top + H
	part(gate, {
		Name = "Floor",
		Size = V3(hw + 1, 1, hd + 2),
		CFrame = CFrame.new(0, y0 + 0.5, z),
		Material = Wa.Timber.Material,
		Color = Wa.Timber.Color,
	})
	part(gate, {
		Name = "UpperWalls",
		Size = V3(hw - 1, storyH, hd),
		CFrame = CFrame.new(0, y0 + 1 + storyH / 2, z),
		Material = Wa.Plaster.Material,
		Color = Wa.Plaster.Color,
	})
	local timber = { Material = Wa.Timber.Material, Color = Wa.Timber.Color, Collide = false }
	for _, face in { -1, 1 } do
		local fz = z + face * (hd / 2 + 0.2)
		-- стойки каркаса
		local n = 8
		for i = 0, n do
			local x = -hw / 2 + 0.5 + (hw - 1) * i / n
			local o = table.clone(timber)
			o.Name, o.Size, o.CFrame = "Post", V3(1, storyH, 0.6), CFrame.new(x, y0 + 1 + storyH / 2, fz)
			part(gate, o)
		end
		-- ригели сверху/снизу и диагональные раскосы в крайних пролётах
		for _, yy in { y0 + 1.4, y0 + 1 + storyH - 0.4 } do
			local o = table.clone(timber)
			o.Name, o.Size, o.CFrame = "Rail", V3(hw, 0.8, 0.7), CFrame.new(0, yy, fz)
			part(gate, o)
		end
		local bay = (hw - 1) / n
		for _, i in { 0, n - 1 } do
			local x0 = -hw / 2 + 0.5 + bay * i
			local a = V3(x0, y0 + 1.4, fz)
			local b = V3(x0 + bay, y0 + storyH + 0.6, fz)
			if i > 0 then
				a, b = V3(x0 + bay, y0 + 1.4, fz), V3(x0, y0 + storyH + 0.6, fz)
			end
			local mid = (a + b) / 2
			local o = table.clone(timber)
			o.Name = "Brace"
			o.Size = V3(0.6, (b - a).Magnitude, 0.6)
			o.CFrame = CFrame.lookAt(mid, mid + V3(0, 0, 1), (b - a).Unit)
			part(gate, o)
		end
		-- окна: утопленное тёмное стекло с переплётом
		for _, x in { -bay * 1.5, bay * 1.5 } do
			part(gate, {
				Name = "Window",
				Size = V3(3.4, 3.4, 0.3),
				CFrame = CFrame.new(x, y0 + 1 + storyH / 2, fz - face * 0.25),
				Material = Enum.Material.Glass,
				Color = Color3.fromRGB(44, 56, 70),
				Collide = false,
				Shadow = false,
			})
			for _, sz in { V3(0.3, 3.6, 0.4), V3(3.6, 0.3, 0.4) } do
				local o = table.clone(timber)
				o.Name, o.Size, o.CFrame = "Mullion", sz, CFrame.new(x, y0 + 1 + storyH / 2, fz)
				part(gate, o)
			end
			local o = table.clone(timber)
			o.Name, o.Size, o.CFrame = "Sill", V3(4.2, 0.5, 0.9), CFrame.new(x, y0 + 1 + storyH / 2 - 2, fz)
			part(gate, o)
		end
	end
	-- двускатная крыша (конёк вдоль X) с фронтонами
	local roofBase = CFrame.new(0, y0 + 1 + storyH, z)
	gableRoof(
		gate,
		roofBase,
		hw + 3,
		hd + 4,
		7,
		{ Name = "Roof", Material = Wa.Roof.Material, Color = Wa.Roof.Color }
	)
	local o = table.clone(timber)
	o.Name, o.Size, o.CFrame = "Ridge", V3(hw + 4, 0.9, 0.9), roofBase * CFrame.new(0, 7.1, 0)
	part(gate, o)

	-- вывеска над проёмом снаружи
	local sign = part(gate, {
		Name = "Sign",
		Size = V3(13, 2.6, 0.5),
		CFrame = CFrame.new(0, top + Ga.Height + 3, z + (ts - 2) / 2 + 0.3),
		Material = Enum.Material.WoodPlanks,
		Color = Color3.fromRGB(96, 68, 48),
		Collide = false,
	})
	local sg = Instance.new("SurfaceGui")
	sg.Face = Enum.NormalId.Back -- снаружи (юг, +Z)
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = 40
	sg.LightInfluence = 1
	local tl = Instance.new("TextLabel")
	tl.Size = UDim2.fromScale(1, 1)
	tl.BackgroundTransparency = 1
	tl.Text = Ga.SignText
	tl.TextScaled = true
	tl.Font = Enum.Font.Fantasy
	tl.TextColor3 = Ga.Trim
	tl.Parent = sg
	sg.Parent = sign

	-- створки: распахнуты внутрь деревни
	local doors = folder(gate, "Doors")
	local leafW = Ga.Width / 2
	for _, s in { -1, 1 } do
		local hinge = CFrame.new(s * Ga.Width / 2, top + Ga.Height / 2, z - (ts - 2) / 2 + 0.6)
		local leafCf = hinge
			* CFrame.Angles(0, rad(-s * Ga.Door.OpenAngle), 0)
			* CFrame.new(-s * leafW / 2, 0, 0)
		part(doors, {
			Name = "Leaf",
			Size = V3(leafW, Ga.Height - 0.4, 0.8),
			CFrame = leafCf,
			Material = Ga.Door.Material,
			Color = Ga.Door.Color,
		})
		for _, yy in { -Ga.Height * 0.32, 0, Ga.Height * 0.32 } do
			part(doors, {
				Name = "Band",
				Size = V3(leafW - 0.4, 0.6, 1),
				CFrame = leafCf * CFrame.new(0, yy, 0),
				Material = Enum.Material.Metal,
				Color = Ga.Iron,
				Collide = false,
			})
		end
	end
end

function VillageBuilder.BuildWallsAndGate()
	cfg()
	local Wa, Ga = C.Wall, C.Gate
	local model = section("OuterWall")
	local segs = folder(model, "Segments")
	local top = C.Ground.Kinds.Lawn.Top
	local N = Wa.Segments
	local T, H = Wa.Thickness, Wa.Height
	local gapX = Ga.Width / 2 + Ga.TowerSize - 1.5

	for i = 0, N - 1 do
		local t0, t1 = 2 * math.pi * i / N, 2 * math.pi * (i + 1) / N
		local a, b = ellipsePoint(t0), ellipsePoint(t1)
		local mid = (a + b) / 2
		if mid.Z > 0 and math.abs(mid.X) < gapX then
			continue -- проём под ворота
		end
		local dir = (b - a).Unit
		local len = (b - a).Magnitude + 0.8
		local cf = CFrame.lookAt(mid + V3(0, top, 0), mid + V3(0, top, 0) + dir)
		local out = if cf.RightVector:Dot(mid.Unit) > 0 then 1 else -1
		local seg = folder(segs, "Wall")
		part(seg, {
			Name = "Plinth",
			Size = V3(T + 3, 3, len),
			CFrame = cf * CFrame.new(0, 1.5, 0),
			Material = Wa.Plinth.Material,
			Color = Wa.Plinth.Color,
		})
		part(seg, {
			Name = "Body",
			Size = V3(T, H, len),
			CFrame = cf * CFrame.new(0, H / 2, 0),
			Material = Wa.Body.Material,
			Color = jitter(Wa.Body.Color, mid.X, mid.Z, 0.03),
		})
		part(seg, {
			Name = "Cap",
			Size = V3(T + 1.2, 1, len),
			CFrame = cf * CFrame.new(0, H + 0.5, 0),
			Material = Wa.Cap.Material,
			Color = Wa.Cap.Color,
		})
		part(seg, {
			Name = "Merlon",
			Size = V3(1.4, 2.6, len * 0.5),
			CFrame = cf * CFrame.new(out * ((T + 1.2) / 2 - 0.7), H + 2.3, 0),
			Material = Wa.Body.Material,
			Color = Wa.Body.Color,
		})
		-- низкий внутренний парапет, чтобы стена читалась и изнутри
		part(seg, {
			Name = "Parapet",
			Size = V3(0.8, 1, len),
			CFrame = cf * CFrame.new(-out * ((T + 1.2) / 2 - 0.4), H + 1.5, 0),
			Material = Wa.Cap.Material,
			Color = Wa.Cap.Color,
			Collide = false,
		})
	end

	local towers = folder(model, "Towers")
	for _, deg in Wa.Towers.Angles do
		local t = rad(deg)
		local p = ellipsePoint(t)
		local tangent = V3(-C.u(C.Layout.Rx) * math.sin(t), 0, C.u(C.Layout.Rz) * math.cos(t)).Unit
		buildTower(
			towers,
			CFrame.lookAt(p + V3(0, top, 0), p + V3(0, top, 0) + tangent),
			Wa.Towers.Size,
			Wa.Towers.Height
		)
	end

	buildGate(model)
	commit(model)
end

-- ── 5. Постройки, магазин, детали, природа ───────────────────────────────

local Buildings = require(script.Buildings)
local Props = require(script.Props)
local Shop = require(script.Shop)
local Nature = require(script.Nature)

-- Жилые дома вдоль улиц, грядка, мельница
function VillageBuilder.BuildHouses()
	cfg()
	local model = section("Buildings")
	local n = Buildings.build(model)
	commit(model)
	return n
end

-- Большой магазин у точки появления (единственная торговая постройка)
function VillageBuilder.BuildShop()
	cfg()
	local model = section("Shop")
	Shop.build(model)
	commit(model)
end

-- Фонари, скамьи, указатели, жаровни, мелочи у домов и грядки
function VillageBuilder.BuildDecor()
	cfg()
	local model = section("Decor")
	local n = Props.build(model)
	commit(model)
	return n
end

-- Деревья, кусты, валуны и цветы на газонах (обходят дороги, площадь, магазин и дома)
function VillageBuilder.BuildFoliage()
	cfg()
	local model = section("Foliage")
	local n = Nature.buildFoliage(model)
	commit(model)
	return n
end

-- Лес за стеной, кольцо скал, дальний лес, горы, выход
function VillageBuilder.BuildWilderness()
	cfg()
	local model = section("Wilderness - No Passage")
	Nature.buildWilderness(model)
	commit(model)
end

-- ── Полная сборка ─────────────────────────────────────────────────────────

function VillageBuilder.build(opts: { lighting: boolean? }?)
	opts = opts or {}
	cfg()
	local old = workspace:FindFirstChild("StarterVillage")
	if old then
		old:Destroy()
	end
	if opts.lighting ~= false then
		VillageBuilder.SetupLighting()
	end
	local cells = VillageBuilder.BuildTerrainAndRoads()
	VillageBuilder.BuildWallsAndGate()
	VillageBuilder.BuildPlaza()
	local houses = VillageBuilder.BuildHouses()
	VillageBuilder.BuildShop()
	VillageBuilder.BuildDecor()
	VillageBuilder.BuildFoliage()
	VillageBuilder.BuildWilderness()
	local n = 0
	for _, d in root():GetDescendants() do
		if d:IsA("BasePart") then
			n += 1
		end
	end
	local msg = string.format(
		"[VillageBuilder] StarterVillage собрана: %d деталей (основание %d, домов %d)",
		n,
		cells,
		houses
	)
	print(msg)
	return msg
end

return VillageBuilder
