--!nonstrict
-- Детали деревни: фонари вдоль улиц и на площади (ночью разгораются циклом суток: MaterialKey LampCore/LampGlass),
-- скамьи и цветы у дерева, указатели, жаровни у ворот (GlowForge), бочки/ящики/дрова и клумбы у домов,
-- стога и телега у грядки. Позиции считаются от раскладки домов, чтобы ничего не стояло в дверях и на дорогах.

local Kit = require(script.Parent.Kit)
local Buildings = require(script.Parent.Buildings)

local Props = {}

local V3 = Vector3.new
local rad = math.rad
local part, folder = Kit.part, Kit.folder
local deco = Buildings.deco

local IRON = Color3.fromRGB(46, 46, 54)
local WOOD = Color3.fromRGB(120, 86, 58)

local function rotY(a: number): CFrame
	return CFrame.Angles(0, rad(a), 0)
end

local function cylV(parent, name, d, h, cf, o)
	o = table.clone(o or {})
	o.Name = name
	o.Size = V3(h, d, d)
	o.CFrame = cf * Kit.UPRIGHT
	o.Shape = Enum.PartType.Cylinder
	return part(parent, o)
end

-- Кованый фонарь: перед (−Z) — сторона, куда вынесен плафон. cf — точка на земле.
function Props.lamp(parent, cf: CFrame, height: number)
	local l = folder(parent, "Lamp")
	part(l, {
		Name = "Base",
		Size = V3(1.6, 1, 1.6),
		CFrame = cf * CFrame.new(0, 0.5, 0),
		Material = Enum.Material.Cobblestone,
		Color = Color3.fromRGB(128, 128, 134),
	})
	part(l, {
		Name = "Post",
		Size = V3(0.5, height, 0.5),
		CFrame = cf * CFrame.new(0, height / 2 + 1, 0),
		Material = Enum.Material.Metal,
		Color = IRON,
	})
	part(
		l,
		deco({
			Name = "Collar",
			Size = V3(0.8, 0.3, 0.8),
			CFrame = cf * CFrame.new(0, 2.2, 0),
			Material = Enum.Material.Metal,
			Color = IRON,
		})
	)
	local top = height + 1
	part(
		l,
		deco({
			Name = "Arm",
			Size = V3(0.3, 0.3, 2.2),
			CFrame = cf * CFrame.new(0, top - 0.3, -1),
			Material = Enum.Material.Metal,
			Color = IRON,
		})
	)
	part(
		l,
		deco({
			Name = "Finial",
			Size = V3(0.5, 0.5, 0.5),
			CFrame = cf * CFrame.new(0, top + 0.1, 0),
			Shape = Enum.PartType.Ball,
			Material = Enum.Material.Metal,
			Color = IRON,
		})
	)
	local hang = cf * CFrame.new(0, top - 1.5, -1.9)
	part(
		l,
		deco({
			Name = "Cap",
			Size = V3(1.3, 0.3, 1.3),
			CFrame = hang * CFrame.new(0, 0.85, 0),
			Material = Enum.Material.Metal,
			Color = IRON,
		})
	)
	part(
		l,
		deco({
			Name = "CapTop",
			Size = V3(0.7, 0.3, 0.7),
			CFrame = hang * CFrame.new(0, 1.15, 0),
			Material = Enum.Material.Metal,
			Color = IRON,
		})
	)
	local shell = part(
		l,
		deco({
			Name = "LampGlass",
			Size = V3(1.05, 1.4, 1.05),
			CFrame = hang,
			Material = Enum.Material.Glass,
			Color = Color3.fromRGB(255, 224, 176),
			Transparency = 0.55,
		})
	)
	shell:SetAttribute("MaterialKey", "LampGlass")
	local core = part(
		l,
		deco({
			Name = "LampCore",
			Size = V3(0.55, 0.8, 0.55),
			CFrame = hang,
			Material = Enum.Material.Glass,
			Color = Color3.fromRGB(150, 112, 74),
			Transparency = 0.2,
		})
	)
	core:SetAttribute("MaterialKey", "LampCore")
	part(
		l,
		deco({
			Name = "Bottom",
			Size = V3(1.1, 0.2, 1.1),
			CFrame = hang * CFrame.new(0, -0.8, 0),
			Material = Enum.Material.Metal,
			Color = IRON,
		})
	)
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 180, 100)
	light.Range = 14
	light.Brightness = 0.9
	light.Shadows = false
	light.Parent = core
	return l
end

function Props.bench(parent, cf: CFrame)
	local b = folder(parent, "Bench")
	for _, x in { -2.2, 2.2 } do
		part(b, {
			Name = "Leg",
			Size = V3(0.8, 1.6, 1.6),
			CFrame = cf * CFrame.new(x, 0.8, 0),
			Material = Enum.Material.Cobblestone,
			Color = Color3.fromRGB(140, 140, 146),
		})
	end
	part(b, {
		Name = "Seat",
		Size = V3(6, 0.4, 1.8),
		CFrame = cf * CFrame.new(0, 1.8, 0),
		Material = Enum.Material.WoodPlanks,
		Color = Color3.fromRGB(150, 110, 74),
	})
	part(
		b,
		deco({
			Name = "Back",
			Size = V3(6, 1.2, 0.3),
			CFrame = cf * CFrame.new(0, 3, 0.85) * CFrame.Angles(rad(-10), 0, 0),
			Material = Enum.Material.WoodPlanks,
			Color = Color3.fromRGB(150, 110, 74),
		})
	)
	for _, x in { -2.2, 2.2 } do
		part(
			b,
			deco({
				Name = "BackPost",
				Size = V3(0.3, 1.8, 0.3),
				CFrame = cf * CFrame.new(x, 2.6, 0.8),
				Material = Enum.Material.Wood,
				Color = WOOD,
			})
		)
	end
	return b
end

-- Указатель: стрелки { текст, направление (градусы в системе cf) }
function Props.signpost(parent, cf: CFrame, arrows)
	local s = folder(parent, "Signpost")
	part(s, {
		Name = "Post",
		Size = V3(0.6, 8, 0.6),
		CFrame = cf * CFrame.new(0, 4, 0),
		Material = Enum.Material.Wood,
		Color = WOOD,
	})
	part(
		s,
		deco({
			Name = "PostCap",
			Class = "WedgePart",
			Size = V3(0.7, 0.5, 0.7),
			CFrame = cf * CFrame.new(0, 8.25, 0),
			Material = Enum.Material.Wood,
			Color = WOOD,
		})
	)
	for i, a in arrows do
		local acf = cf * CFrame.new(0, 7.2 - (i - 1) * 1.2, 0) * rotY(a[2]) * CFrame.new(1.9, 0, 0)
		local board = part(
			s,
			deco({
				Name = "Arrow",
				Size = V3(3.4, 0.9, 0.2),
				CFrame = acf,
				Material = Enum.Material.WoodPlanks,
				Color = Color3.fromRGB(176, 138, 92),
			})
		)
		part(
			s,
			deco({
				Name = "ArrowTip",
				Class = "WedgePart",
				Size = V3(0.2, 0.9, 0.7),
				CFrame = acf * CFrame.new(2.05, 0, 0) * CFrame.Angles(0, rad(90), rad(90)),
				Material = Enum.Material.WoodPlanks,
				Color = Color3.fromRGB(176, 138, 92),
			})
		)
		for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
			local g = Kit.label(board, a[1], face, Color3.fromRGB(56, 36, 24), 50)
			g.LightInfluence = 1
		end
	end
	return s
end

function Props.brazier(parent, cf: CFrame)
	local b = folder(parent, "Brazier")
	part(b, {
		Name = "Pedestal",
		Size = V3(2, 3, 2),
		CFrame = cf * CFrame.new(0, 1.5, 0),
		Material = Enum.Material.Cobblestone,
		Color = Color3.fromRGB(120, 120, 126),
	})
	part(b, {
		Name = "Bowl",
		Size = V3(3, 0.9, 3),
		CFrame = cf * CFrame.new(0, 3.45, 0),
		Material = Enum.Material.Metal,
		Color = IRON,
	})
	local fire = part(
		b,
		deco({
			Name = "Fire",
			Size = V3(1.8, 1.4, 1.8),
			CFrame = cf * CFrame.new(0, 4.4, 0) * rotY(45),
			Material = Enum.Material.Neon,
			Color = Color3.fromRGB(255, 128, 40),
		})
	)
	fire:SetAttribute("MaterialKey", "GlowForge")
	local l = Instance.new("PointLight")
	l.Color = Color3.fromRGB(255, 150, 70)
	l.Range = 16
	l.Brightness = 1.4
	l.Shadows = false
	l.Parent = fire
	local f = Instance.new("Fire")
	f.Size = 3
	f.Heat = 6
	f.Color = Color3.fromRGB(255, 140, 50)
	f.SecondaryColor = Color3.fromRGB(200, 60, 20)
	f.Parent = fire
	return b
end

-- Бочка, ящик, поленница, клумба
local function barrel(parent, cf: CFrame)
	cylV(
		parent,
		"Barrel",
		2,
		2.6,
		cf * CFrame.new(0, 1.3, 0),
		{ Material = Enum.Material.WoodPlanks, Color = Color3.fromRGB(128, 90, 60) }
	)
	for _, y in { 0.5, 2.1 } do
		cylV(
			parent,
			"Hoop",
			2.1,
			0.2,
			cf * CFrame.new(0, y, 0),
			deco({ Material = Enum.Material.Metal, Color = Color3.fromRGB(58, 58, 64) })
		)
	end
end

local function woodpile(parent, cf: CFrame)
	for row = 0, 2 do
		for i = 0, 2 - row do
			part(
				parent,
				deco({
					Name = "Log",
					Size = V3(3.4, 0.9, 0.9),
					CFrame = cf * CFrame.new(0, 0.45 + row * 0.8, (i - (2 - row) / 2) * 0.95),
					Shape = Enum.PartType.Cylinder,
					Material = Enum.Material.Wood,
					Color = Color3.fromRGB(128, 94, 64),
				})
			)
		end
	end
end

local function flowerBed(parent, cf: CFrame, rnd: Random, colors)
	part(
		parent,
		deco({
			Name = "Bed",
			Size = V3(2.6, 0.6, 1.2),
			CFrame = cf * CFrame.new(0, 0.3, 0),
			Material = Enum.Material.WoodPlanks,
			Color = Color3.fromRGB(120, 84, 56),
		})
	)
	for i = -1, 1 do
		part(
			parent,
			deco({
				Name = "Leaves",
				Size = V3(0.8, 0.5, 0.8),
				CFrame = cf * CFrame.new(i * 0.8, 0.8, 0) * rotY(rnd:NextNumber(0, 90)),
				Material = Enum.Material.LeafyGrass,
				Color = Color3.fromRGB(86, 126, 62),
			})
		)
		part(
			parent,
			deco({
				Name = "Flower",
				Size = V3(0.5, 0.4, 0.5),
				CFrame = cf * CFrame.new(i * 0.8, 1.15, 0) * rotY(rnd:NextNumber(0, 90)),
				Material = Enum.Material.SmoothPlastic,
				Color = colors[rnd:NextInteger(1, #colors)],
			})
		)
	end
end

-- Точка (локальные стады) не мешает домам: не в габарите, не перед дверью
local function clearOfHouses(p: Vector3, houses, margin: number): boolean
	for _, h in houses do
		local l = h.CF:PointToObjectSpace(V3(p.X, h.CF.Y, p.Z))
		if math.abs(l.X) < h.W / 2 + margin and l.Z > -h.D / 2 - 3.4 - margin and l.Z < h.D / 2 + margin then
			return false
		end
	end
	return true
end

function Props.build(model: Model)
	local C = Kit.C
	local Dc = C.Decor
	local rnd = Random.new(Dc.Seed)
	local top = C.Ground.Kinds.Lawn.Top
	local plazaTop = C.Ground.Kinds.Plaza.Top
	local houses = Buildings.layout()
	local roads = Kit.roads()
	local fixed = Buildings.fixedObstacles()
	local plazaR = C.u(C.Layout.PlazaR)
	local curb = C.Ground.CurbWidth

	local function freeSpot(p: Vector3, r: number, skipPlaza: boolean?): boolean
		if Kit.ellipseNorm(p.X, p.Z) > 0.93 then
			return false
		end
		if not clearOfHouses(p, houses, r) then
			return false
		end
		for i, o in fixed do
			if i == 1 and skipPlaza then
				continue
			end
			if (V3(p.X, 0, p.Z) - V3(o[1].X, 0, o[1].Z)).Magnitude < o[2] + r - (if i == 1 then 4 else 0) then
				return false
			end
		end
		return true
	end

	-- фонари вдоль улиц, через одну сторону
	local lamps = folder(model, "Lamps")
	local L = Dc.Lamps
	local placed = {}
	local function farFromLamps(p: Vector3): boolean
		for _, q in placed do
			if (q - p).Magnitude < L.Spacing * 0.55 then
				return false
			end
		end
		return true
	end
	local side = 1
	for _, s in roads do
		local a, b = V3(s[1], 0, s[2]), V3(s[3], 0, s[4])
		local len = (b - a).Magnitude
		local dir = (b - a).Unit
		local normal = V3(-dir.Z, 0, dir.X)
		local t = if s[6] == "ring" then len * 0.25 else plazaR + 8
		while t < len - 2 do
			side = -side
			local p = a + dir * t + normal * (side * (s[5] + curb + L.Offset))
			if Kit.roadClearance(p.X, p.Z, roads) > curb + 0.8 and freeSpot(p, 3.5) and farFromLamps(p) then
				Props.lamp(
					lamps,
					CFrame.lookAt(V3(p.X, top, p.Z), V3(p.X, top, p.Z) - normal * side),
					L.Height
				)
				table.insert(placed, p)
			end
			t += if s[6] == "ring" then len else L.Spacing
		end
	end
	-- фонари на площади: между радиальными дорогами, у края мостовой
	local radial = {}
	for _, s in roads do
		if s[6] ~= "ring" then
			table.insert(radial, s)
		end
	end
	for i = 0, Dc.PlazaLamps - 1 do
		local ang = rad(22.5 + 360 * i / Dc.PlazaLamps)
		local p = V3(math.cos(ang), 0, math.sin(ang)) * (plazaR - 3)
		if
			Kit.roadClearance(p.X, p.Z, radial) > 1.5
			and (V3(p.X, 0, p.Z) - V3(C.Plaza.Spawn.Pos.X, 0, C.Plaza.Spawn.Pos.Y)).Magnitude > 8
		then
			Props.lamp(lamps, CFrame.lookAt(V3(p.X, plazaTop, p.Z), V3(0, plazaTop, 0)), L.Height)
		end
	end

	-- площадь: скамьи у дерева, цветы по краю клумбы
	local plaza = folder(model, "PlazaDecor")
	local benchR = C.Plaza.Planter.Radius + 6
	local spawnAng = math.deg(math.atan2(C.Plaza.Spawn.Pos.Y, C.Plaza.Spawn.Pos.X))
	local wellP = C.Plaza.Well.Pos
	for i = 0, Dc.Benches - 1 do
		local deg = spawnAng + 30 + 300 * (i + 0.5) / Dc.Benches
		local p = V3(math.cos(rad(deg)), 0, math.sin(rad(deg))) * benchR
		if (V3(p.X, 0, p.Z) - V3(wellP.X, 0, wellP.Y)).Magnitude < 9 then
			continue
		end
		-- спинка (+Z) к дереву: смотрим наружу
		Props.bench(plaza, CFrame.lookAt(V3(p.X, plazaTop, p.Z), V3(p.X * 2, plazaTop, p.Z * 2)))
	end
	local soilTop = plazaTop + C.Plaza.Planter.Height - 0.2
	for i = 0, 27 do
		local ang = rad(360 * i / 28 + rnd:NextNumber(-4, 4))
		local r = C.Plaza.Planter.Radius - 1.6 - rnd:NextNumber(0, 0.8)
		part(
			plaza,
			deco({
				Name = "Flower",
				Size = V3(0.7, 0.6, 0.7),
				CFrame = CFrame.new(math.cos(ang) * r, soilTop + 0.3, math.sin(ang) * r)
					* rotY(rnd:NextNumber(0, 90)),
				Material = Enum.Material.SmoothPlastic,
				Color = Dc.FlowerColors[rnd:NextInteger(1, #Dc.FlowerColors)],
			})
		)
	end

	-- указатели: у площади к магазину и у ворот
	local S = C.Shop
	local shopDir = math.deg(math.atan2(S.Pos.Y, S.Pos.X))
	local signs = folder(model, "Signposts")
	local sp1 = V3(math.cos(rad(shopDir - 22)), 0, math.sin(rad(shopDir - 22))) * (plazaR + 3)
	local cf1 = CFrame.new(sp1.X, top, sp1.Z)
	Props.signpost(signs, cf1, {
		{ "МАГАЗИН", -shopDir },
		{ "ВОРОТА", -90 },
		{ "ПЛОЩАДЬ", -math.deg(math.atan2(-sp1.Z, -sp1.X)) },
	})
	local gz = C.u(C.Layout.Rz) - 22
	Props.signpost(
		signs,
		CFrame.new(12, top, gz),
		{ { "ПЛОЩАДЬ", 90 }, { "МАГАЗИН", -math.deg(math.atan2(S.Pos.Y - gz, S.Pos.X - 12)) } }
	)

	-- жаровни по сторонам дороги у ворот (внутри)
	local braz = folder(model, "Braziers")
	for _, sx in { -1, 1 } do
		Props.brazier(braz, CFrame.new(sx * 13, top, C.u(C.Layout.Rz) - 12))
	end

	-- у домов: бочка/ящики сбоку, поленница с другой стороны, клумбы у двери
	local yard = folder(model, "HouseProps")
	for _, h in houses do
		local cf = h.CF
		local sx = if rnd:NextNumber() < 0.5 then -1 else 1
		local p1 = cf * CFrame.new(sx * (h.W / 2 + 1.8), 0, -h.D / 2 + 2.2)
		barrel(yard, p1)
		if rnd:NextNumber() < 0.6 then
			part(yard, {
				Name = "Crate",
				Size = V3(1.8, 1.8, 1.8),
				CFrame = p1 * CFrame.new(0, 0.9, 2.4) * rotY(rnd:NextNumber(-20, 20)),
				Material = Enum.Material.WoodPlanks,
				Color = Color3.fromRGB(150, 112, 74),
			})
		end
		if rnd:NextNumber() < 0.7 then
			woodpile(yard, cf * CFrame.new(-sx * (h.W / 2 + 1.4), 0, h.D / 4))
		end
		for _, fx in { -1, 1 } do
			flowerBed(yard, cf * CFrame.new(fx * 3.6, 0, -h.D / 2 - 1.2), rnd, Dc.FlowerColors)
		end
	end

	-- у грядки: стога и телега
	local F = C.Farm
	local fc = Kit.unitPos(F.Pos, top)
	local farmDecor = folder(model, "FarmDecor")
	for i, o in { { -F.Size.X / 2 - 4, -4 }, { -F.Size.X / 2 - 4.5, 2 }, { -F.Size.X / 2 - 3.5, 7.5 } } do
		local hcf = CFrame.new(fc + V3(o[1], 0, o[2])) * rotY(i * 23)
		part(farmDecor, {
			Name = "Hay",
			Size = V3(4, 2.6, 3),
			CFrame = hcf * CFrame.new(0, 1.3, 0),
			Material = Enum.Material.Grass,
			Color = Color3.fromRGB(206, 178, 92),
		})
		if i == 2 then
			part(
				farmDecor,
				deco({
					Name = "HayTop",
					Size = V3(3, 1.6, 2.4),
					CFrame = hcf * CFrame.new(0, 3.3, 0) * rotY(18),
					Material = Enum.Material.Grass,
					Color = Color3.fromRGB(214, 188, 104),
				})
			)
		end
	end
	local cart = CFrame.new(fc + V3(F.Size.X / 2 - 6, 0, -F.Size.Y / 2 - 5)) * rotY(-20)
	part(farmDecor, {
		Name = "CartBed",
		Size = V3(6, 0.6, 3.4),
		CFrame = cart * CFrame.new(0, 2.2, 0),
		Material = Enum.Material.WoodPlanks,
		Color = Color3.fromRGB(140, 104, 70),
	})
	for _, sz in { -1, 1 } do
		part(
			farmDecor,
			deco({
				Name = "CartSide",
				Size = V3(6, 1.2, 0.3),
				CFrame = cart * CFrame.new(0, 3, sz * 1.6),
				Material = Enum.Material.WoodPlanks,
				Color = Color3.fromRGB(130, 96, 64),
			})
		)
		part(
			farmDecor,
			deco({
				Name = "Wheel",
				Size = V3(0.4, 3, 3),
				CFrame = cart * CFrame.new(0.6, 1.5, sz * 2) * CFrame.Angles(0, math.pi / 2, 0),
				Shape = Enum.PartType.Cylinder,
				Material = Enum.Material.Wood,
				Color = Color3.fromRGB(96, 70, 50),
			})
		)
		part(
			farmDecor,
			deco({
				Name = "Shaft",
				Size = V3(4.4, 0.3, 0.3),
				CFrame = cart * CFrame.new(-5, 1.6, sz * 1) * CFrame.Angles(0, 0, rad(-12)),
				Material = Enum.Material.Wood,
				Color = WOOD,
			})
		)
	end
	part(
		farmDecor,
		deco({
			Name = "CartHay",
			Size = V3(5.4, 1, 3),
			CFrame = cart * CFrame.new(0, 3, 0),
			Material = Enum.Material.Grass,
			Color = Color3.fromRGB(206, 178, 92),
		})
	)

	return #placed
end

Props.freeSpotHouses = clearOfHouses

return Props
