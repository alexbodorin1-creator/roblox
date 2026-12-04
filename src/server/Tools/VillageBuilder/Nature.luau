--!nonstrict
-- Природа деревни: блочные деревья и кусты на газонах, густой лес за стеной, кольцо скал
-- (непроходимая граница), декоративный лес и горный хребет за скалами, выход по главной дороге.

local Kit = require(script.Parent.Kit)
local Buildings = require(script.Parent.Buildings)

local Nature = {}

local V3 = Vector3.new
local rad = math.rad
local part, folder = Kit.part, Kit.folder

-- Препятствия для посадки: { center: Vector3 (локальные стады), radius } — площадь, магазин, грядка, мельница, колодец, дома
function Nature.obstacles(): { { any } }
	local out = Buildings.fixedObstacles()
	for _, h in Buildings.layout() do
		table.insert(out, { h.CF.Position, h.Radius + 3.5 }) -- запас под бочки, поленницу и клумбы
	end
	return out
end

local function clearOf(x: number, z: number, obstacles, roads, roadClear: number, plazaR: number): boolean
	if math.sqrt(x * x + z * z) < plazaR then
		return false
	end
	for _, s in roads do
		if Kit.distToSeg(x, z, s[1], s[2], s[3], s[4]) < s[5] + roadClear then
			return false
		end
	end
	for _, o in obstacles do
		local c = o[1]
		if (V3(x, 0, z) - V3(c.X, 0, c.Z)).Magnitude < o[2] then
			return false
		end
	end
	return true
end

-- Низкополигональное дерево: ствол + 2–4 пересекающихся бруска кроны
function Nature.tree(
	parent,
	pos: Vector3,
	rnd: Random,
	scale: number,
	leaves: { Color3 },
	trunkC: Color3,
	collide: boolean?
)
	local t = folder(parent, "Tree")
	local h = rnd:NextNumber(7, 10) * scale
	local tw = rnd:NextNumber(1.4, 2) * scale
	part(t, {
		Name = "Trunk",
		Size = V3(tw, h, tw),
		CFrame = CFrame.new(pos + V3(0, h / 2, 0)) * CFrame.Angles(0, rnd:NextNumber(0, math.pi), 0),
		Material = Enum.Material.Wood,
		Color = trunkC,
		Collide = collide ~= false,
	})
	local n = rnd:NextInteger(2, 4)
	local base = leaves[rnd:NextInteger(1, #leaves)]
	for i = 1, n do
		local sx = rnd:NextNumber(6, 10) * scale
		local sz = rnd:NextNumber(6, 10) * scale
		local sy = rnd:NextNumber(3.5, 6) * scale
		local off = V3(
			rnd:NextNumber(-1.5, 1.5) * scale,
			h + (i - 1) * 1.6 * scale - 0.5 * scale,
			rnd:NextNumber(-1.5, 1.5) * scale
		)
		local shade = if i % 2 == 0 then leaves[rnd:NextInteger(1, #leaves)] else base
		part(t, {
			Name = "Leaves",
			Size = V3(sx * (1 - 0.15 * (i - 1)), sy, sz * (1 - 0.15 * (i - 1))),
			CFrame = CFrame.new(pos + off) * CFrame.Angles(0, rnd:NextNumber(0, math.pi), 0),
			Material = Enum.Material.LeafyGrass,
			Color = shade,
			Collide = false,
		})
	end
	return t
end

function Nature.bush(parent, pos: Vector3, rnd: Random, leaves: { Color3 })
	local b = folder(parent, "Bush")
	for i = 1, rnd:NextInteger(1, 2) do
		local s = rnd:NextNumber(2.2, 3.6)
		part(b, {
			Name = "Bush",
			Size = V3(s * 1.3, s * 0.8, s),
			CFrame = CFrame.new(pos + V3(rnd:NextNumber(-1, 1), s * 0.4, rnd:NextNumber(-1, 1)))
				* CFrame.Angles(0, rnd:NextNumber(0, math.pi), 0),
			Material = Enum.Material.LeafyGrass,
			Color = leaves[rnd:NextInteger(1, #leaves)],
			Collide = false,
			Shadow = i == 1,
		})
	end
end

-- Деревья и кусты внутри стены
function Nature.buildFoliage(model: Model)
	local C = Kit.C
	local F = C.Foliage
	local rnd = Random.new(F.Seed)
	local top = C.Ground.Kinds.Lawn.Top
	local obstacles = Nature.obstacles()
	local roads = Kit.roads()
	local plazaR = C.u(C.Layout.PlazaR) + 6
	local trees = folder(model, "Trees")
	local Rx, Rz = C.u(C.Layout.Rx), C.u(C.Layout.Rz)
	local sp = F.Spacing
	local count = 0
	for x = -Rx, Rx, sp do
		for z = -Rz, Rz, sp do
			local px = x + rnd:NextNumber(-sp * 0.4, sp * 0.4)
			local pz = z + rnd:NextNumber(-sp * 0.4, sp * 0.4)
			local keep = rnd:NextNumber() < F.Keep
			if not keep or Kit.ellipseNorm(px, pz) > F.WallClear then
				continue
			end
			if not clearOf(px, pz, obstacles, roads, F.RoadClear, plazaR) then
				continue
			end
			if rnd:NextNumber() < F.BushChance then
				Nature.bush(trees, V3(px, top, pz), rnd, F.Leaves)
			else
				Nature.tree(trees, V3(px, top, pz), rnd, rnd:NextNumber(0.9, 1.2), F.Leaves, F.Trunk)
			end
			count += 1
		end
	end

	-- валуны и цветочные пятна на газонах
	local D = C.Decor
	local extra = folder(model, "LawnDetails")
	local function spot(): Vector3?
		for _ = 1, 30 do
			local x, z = rnd:NextNumber(-Rx, Rx), rnd:NextNumber(-Rz, Rz)
			if Kit.ellipseNorm(x, z) < F.WallClear and clearOf(x, z, obstacles, roads, 3, plazaR) then
				return V3(x, top, z)
			end
		end
		return nil
	end
	for _ = 1, D.Boulders do
		local p = spot()
		if p then
			local s = rnd:NextNumber(2, 4.5)
			local rock = Color3.fromRGB(128, 126, 124):Lerp(Color3.fromRGB(150, 146, 138), rnd:NextNumber())
			part(extra, {
				Name = "Boulder",
				Size = V3(s * 1.4, s, s * 1.1),
				CFrame = CFrame.new(p + V3(0, s * 0.35, 0)) * CFrame.Angles(
					rad(rnd:NextNumber(-12, 12)),
					rnd:NextNumber(0, math.pi),
					rad(rnd:NextNumber(-12, 12))
				),
				Material = Enum.Material.Slate,
				Color = rock,
			})
			if rnd:NextNumber() < 0.6 then
				part(extra, {
					Name = "Pebble",
					Size = V3(s * 0.6, s * 0.45, s * 0.5),
					CFrame = CFrame.new(p + V3(s * 0.9, s * 0.15, s * 0.4))
						* CFrame.Angles(0, rnd:NextNumber(0, math.pi), rad(10)),
					Material = Enum.Material.Slate,
					Color = rock,
					Collide = false,
					Shadow = false,
				})
			end
		end
	end
	for _ = 1, D.FlowerPatches do
		local p = spot()
		if p then
			local col = D.FlowerColors[rnd:NextInteger(1, #D.FlowerColors)]
			for _ = 1, rnd:NextInteger(4, 7) do
				local o = V3(rnd:NextNumber(-2.4, 2.4), 0, rnd:NextNumber(-2.4, 2.4))
				part(extra, {
					Name = "Flower",
					Size = V3(0.6, 0.5, 0.6),
					CFrame = CFrame.new(p + o + V3(0, 0.45, 0))
						* CFrame.Angles(0, rnd:NextNumber(0, math.pi), 0),
					Material = Enum.Material.SmoothPlastic,
					Color = col,
					Collide = false,
					Shadow = false,
				})
			end
		end
	end
	return count
end

-- Лес за стеной, скалы, дальний лес, горы, выход
function Nature.buildWilderness(model: Model)
	local C = Kit.C
	local Wd = C.Wilderness
	local rnd = Random.new(Wd.Seed)
	local top = C.Ground.Kinds.Wild.Top
	local Rx, Rz = C.u(C.Layout.Rx), C.u(C.Layout.Rz)
	local leaves = {
		Color3.fromRGB(62, 92, 52),
		Color3.fromRGB(54, 82, 48),
		Color3.fromRGB(72, 102, 58),
		Color3.fromRGB(58, 88, 60),
	}
	local trunkC = Color3.fromRGB(86, 66, 52)
	local inCorridor = function(x, z)
		return z > 0 and math.abs(x) < Wd.RoadGap
	end

	-- густой лес между стеной и скалами
	local forest = folder(model, "Dense Forest")
	local sp = Wd.ForestSpacing
	local ext = Wd.ForestTo + 0.05
	for x = -Rx * ext, Rx * ext, sp do
		for z = -Rz * ext, Rz * ext, sp do
			local px = x + rnd:NextNumber(-sp * 0.45, sp * 0.45)
			local pz = z + rnd:NextNumber(-sp * 0.45, sp * 0.45)
			local n = Kit.ellipseNorm(px, pz)
			if n < Wd.ForestFrom or n > Wd.ForestTo or inCorridor(px, pz) then
				continue
			end
			Nature.tree(forest, V3(px, top, pz), rnd, rnd:NextNumber(1.2, 1.7), leaves, trunkC, true)
		end
	end

	-- кольцо скал (граница карты); проём — ущелье под главную дорогу
	local cliffs = folder(model, "Cliffs")
	local N = Wd.CliffSegments
	for i = 0, N - 1 do
		local t = 2 * math.pi * (i + 0.5) / N
		local p = Kit.ellipsePoint(t, Wd.CliffScale)
		if inCorridor(p.X, p.Z) or (p.Z > 0 and math.abs(p.X) < Wd.RoadGap + 10) then
			continue
		end
		local a = Kit.ellipsePoint(2 * math.pi * i / N, Wd.CliffScale)
		local b = Kit.ellipsePoint(2 * math.pi * (i + 1) / N, Wd.CliffScale)
		local len = (b - a).Magnitude + 8
		local cf = CFrame.lookAt(p + V3(0, top, 0), p + V3(0, top, 0) + (b - a))
		local h = rnd:NextNumber(Wd.CliffHeight[1], Wd.CliffHeight[2])
		local rock = function()
			return Wd.Rock[rnd:NextInteger(1, #Wd.Rock)]
		end
		part(cliffs, {
			Name = "Cliff",
			Size = V3(22, h, len),
			CFrame = cf * CFrame.new(0, h / 2 - 2, 0) * CFrame.Angles(0, rad(rnd:NextNumber(-6, 6)), 0),
			Material = Enum.Material.Slate,
			Color = rock(),
		})
		local h2 = h * rnd:NextNumber(0.35, 0.6)
		local out = if cf.RightVector:Dot(p.Unit) > 0 then 1 else -1
		part(cliffs, {
			Name = "CliffTop",
			Size = V3(14, h2, len * 0.7),
			CFrame = cf
				* CFrame.new(out * 3, h + h2 / 2 - 3, rnd:NextNumber(-3, 3))
				* CFrame.Angles(0, rad(rnd:NextNumber(-12, 12)), 0),
			Material = Enum.Material.Rock,
			Color = rock(),
		})
		-- ступень-уступ со стороны деревни
		part(cliffs, {
			Name = "Ledge",
			Size = V3(10, h * 0.45, len * 0.8),
			CFrame = cf * CFrame.new(-out * 12, h * 0.225 - 1, 0),
			Material = Enum.Material.Slate,
			Color = rock(),
		})
		-- деревья на гребне скал
		for _ = 1, rnd:NextInteger(1, 2) do
			local tp = cf * CFrame.new(-out * rnd:NextNumber(5, 9), h - 2, rnd:NextNumber(-len / 3, len / 3))
			Nature.tree(cliffs, tp.Position, rnd, rnd:NextNumber(1.1, 1.5), leaves, trunkC, false)
		end
		part(cliffs, {
			Name = "Moss",
			Size = V3(10.4, 1, len * 0.8),
			CFrame = cf * CFrame.new(-out * 12, h * 0.45 - 0.6, 0),
			Material = Enum.Material.Grass,
			Color = leaves[3],
			Collide = false,
			Shadow = false,
		})
	end

	-- декоративный лес за скалами (без коллизий и теней, крупные кроны)
	local far = folder(model, "Far Forest")
	local FF = Wd.FarForest
	for x = -Rx * FF.To, Rx * FF.To, FF.Spacing do
		for z = -Rz * FF.To, Rz * FF.To, FF.Spacing do
			local px = x + rnd:NextNumber(-10, 10)
			local pz = z + rnd:NextNumber(-10, 10)
			local n = Kit.ellipseNorm(px, pz)
			if n < FF.From or n > FF.To then
				continue
			end
			local s = rnd:NextNumber(24, 34)
			local h = rnd:NextNumber(10, 18)
			part(far, {
				Name = "Canopy",
				Size = V3(s, s * 0.55, s * rnd:NextNumber(0.8, 1.1)),
				CFrame = CFrame.new(px, top + h, pz) * CFrame.Angles(0, rnd:NextNumber(0, math.pi), 0),
				Material = Enum.Material.LeafyGrass,
				Color = leaves[rnd:NextInteger(1, #leaves)],
				Collide = false,
				Shadow = false,
			})
			part(far, {
				Name = "CanopyTop",
				Size = V3(s * 0.6, s * 0.4, s * 0.6),
				CFrame = CFrame.new(
					px + rnd:NextNumber(-3, 3),
					top + h + s * 0.4,
					pz + rnd:NextNumber(-3, 3)
				) * CFrame.Angles(0, rnd:NextNumber(0, math.pi), 0),
				Material = Enum.Material.LeafyGrass,
				Color = leaves[rnd:NextInteger(1, #leaves)],
				Collide = false,
				Shadow = false,
			})
		end
	end

	-- горный хребет на севере (−Z)
	local mts = folder(model, "Mountain Range")
	local M = Wd.Mountains
	for i = 0, M.Count - 1 do
		local t = rad(195 + 150 * (i + rnd:NextNumber(-0.3, 0.3)) / (M.Count - 1))
		local p = Kit.ellipsePoint(t, rnd:NextNumber(M.From, M.To))
		local h = rnd:NextNumber(M.Height[1], M.Height[2])
		local w = rnd:NextNumber(M.Width[1], M.Width[2])
		local cf = CFrame.new(p + V3(0, top, 0)) * CFrame.Angles(0, rnd:NextNumber(0, math.pi), 0)
		local rock = Wd.Rock[rnd:NextInteger(1, #Wd.Rock)]
		local steps = M.Steps
		local sh = h / steps
		for k = 0, steps - 1 do
			local f = 1 - k / steps * 0.85
			part(mts, {
				Name = "Peak",
				Size = V3(w * f, sh + 0.5, w * 0.8 * f),
				CFrame = cf
					* CFrame.new(rnd:NextNumber(-3, 3) * k, sh * (k + 0.5) - 1, rnd:NextNumber(-3, 3) * k)
					* CFrame.Angles(0, rad(k * 11), 0),
				Material = if k < 2 then Enum.Material.Slate else Enum.Material.Rock,
				Color = rock,
				Collide = false,
				Shadow = false,
			})
		end
		if h > (M.Height[1] + M.Height[2]) / 2 then
			local f = 1 - (steps - 1) / steps * 0.85
			part(mts, {
				Name = "Snow",
				Size = V3(w * f * 0.9, 3, w * 0.8 * f * 0.9),
				CFrame = cf * CFrame.new(0, h + 0.5, 0) * CFrame.Angles(0, rad((steps - 1) * 11), 0),
				Material = Enum.Material.Snow,
				Color = Color3.fromRGB(236, 240, 246),
				Collide = false,
				Shadow = false,
			})
		end
	end

	-- выход: маркер в конце дороги и невидимый барьер за ним
	local exit = folder(model, "Exit")
	local ez = C.u(Wd.ExitZ)
	local marker = part(exit, {
		Name = "VillageExit",
		Size = V3(24, 12, 4),
		CFrame = CFrame.new(0, top + 6, ez),
		Transparency = 1,
		Collide = false,
		Shadow = false,
	})
	marker:SetAttribute("Interactable", "VillageExit")
	local bw = Wd.RoadGap + 52
	for _, b in { { 0, ez + 8, bw * 2, 2 }, { -bw, ez - 10, 2, 40 }, { bw, ez - 10, 2, 40 } } do
		part(exit, {
			Name = "ExitBarrier",
			Size = V3(b[3], 60, b[4]),
			CFrame = CFrame.new(b[1], top + 30, b[2]),
			Transparency = 1,
			Shadow = false,
		})
	end
end

return Nature
