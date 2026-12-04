--!nonstrict
-- Постройки деревни: фахверковые дома (и их варианты: кузница, торговец, дом старейшины),
-- рыночные прилавки, огороженная грядка, мельница. Все координаты — локальные (Kit.W переводит в мир).
-- Система здания: перед (дверь) = −Z, ширина W по X, глубина D по Z, y = 0 — верх газона.

local Kit = require(script.Parent.Kit)

local Buildings = {}

local V3 = Vector3.new
local rad = math.rad
local part, folder, beam, gableRoof, steppedRoof =
	Kit.part, Kit.folder, Kit.beam, Kit.gableRoof, Kit.steppedRoof

local FLOOR_H = 9
local BASE_Y = 1 -- верх фундамента

local function rotY(a: number): CFrame
	return CFrame.Angles(0, a, 0)
end

-- CFrame грани коробки: локальная X — вдоль грани, Y — вверх, −Z — наружу
local function faceCF(bcf: CFrame, which: string, w: number, d: number, along: number, y: number): CFrame
	if which == "Front" then
		return bcf * CFrame.new(along, y, -d / 2)
	elseif which == "Back" then
		return bcf * CFrame.new(-along, y, d / 2) * rotY(math.pi)
	elseif which == "Right" then
		return bcf * CFrame.new(w / 2, y, along) * rotY(-math.pi / 2)
	else
		return bcf * CFrame.new(-w / 2, y, -along) * rotY(math.pi / 2)
	end
end

local function deco(o)
	o.Collide = false
	o.Shadow = false
	return o
end

local function window(parent, fcf: CFrame, w: number, h: number, timber: Color3)
	local P = Kit.C.Palette
	part(
		parent,
		deco({
			Name = "Glass",
			Size = V3(w, h, 0.12),
			CFrame = fcf * CFrame.new(0, 0, -0.06),
			Material = Enum.Material.Glass,
			Color = P.Glass,
		})
	)
	local t = { Material = Enum.Material.Wood, Color = timber }
	for _, s in { -1, 1 } do
		local o = table.clone(t)
		o.Name, o.Size, o.CFrame =
			"Frame", V3(0.45, h + 0.9, 0.5), fcf * CFrame.new(s * (w / 2 + 0.22), 0, -0.25)
		part(parent, deco(o))
	end
	local o = table.clone(t)
	o.Name, o.Size, o.CFrame = "Lintel", V3(w + 0.9, 0.45, 0.5), fcf * CFrame.new(0, h / 2 + 0.22, -0.25)
	part(parent, deco(o))
	o = table.clone(t)
	o.Name, o.Size, o.CFrame = "Sill", V3(w + 1.3, 0.45, 0.9), fcf * CFrame.new(0, -h / 2 - 0.22, -0.45)
	part(parent, deco(o))
	o = table.clone(t)
	o.Name, o.Size, o.CFrame = "Mullion", V3(0.22, h, 0.28), fcf * CFrame.new(0, 0, -0.14)
	part(parent, deco(o))
end

local function bays(span: number, odd: boolean): number
	local n = math.max(2, math.floor(span / 5 + 0.5))
	if odd and n % 2 == 0 then
		n += 1
	end
	return n
end

-- Каркас и окна одного этажа на одной грани
local function dressFace(parent, bcf, which, w, d, floor, yc, timber, _isTop, fh: number?)
	local FH = fh or FLOOR_H
	local span = if which == "Front" or which == "Back" then w else d
	local n = bays(span, which == "Front")
	local t = { Material = Enum.Material.Wood, Color = timber }
	-- стойки
	for k = 0, n do
		local a = -span / 2 + span * k / n
		local o = table.clone(t)
		o.Name, o.Size, o.CFrame =
			"Post", V3(0.8, FH, 0.4), faceCF(bcf, which, w, d, a, yc) * CFrame.new(0, 0, -0.2)
		part(parent, deco(o))
	end
	-- ригели
	for _, s in { -1, 1 } do
		local o = table.clone(t)
		o.Name, o.Size, o.CFrame =
			"Rail",
			V3(span + 0.8, 0.8, 0.45),
			faceCF(bcf, which, w, d, 0, yc + s * (FH / 2 - 0.4)) * CFrame.new(0, 0, -0.22)
		part(parent, deco(o))
	end
	-- раскосы в крайних пролётах боковых граней
	if (which == "Left" or which == "Right") and floor == 0 then
		for _, k in { 0, n - 1 } do
			local a0 = -span / 2 + span * k / n
			local a1 = -span / 2 + span * (k + 1) / n
			local p0 = V3(if k == 0 then a0 else a1, -FH / 2 + 0.8, -0.2)
			local p1 = V3(if k == 0 then a1 else a0, FH / 2 - 0.8, -0.2)
			local mid = (p0 + p1) / 2
			local o = table.clone(t)
			o.Name = "Brace"
			o.Size = V3(0.55, (p1 - p0).Magnitude, 0.35)
			o.CFrame = faceCF(bcf, which, w, d, 0, yc)
				* CFrame.lookAt(mid, mid + V3(0, 0, -1), (p1 - p0).Unit)
			part(parent, deco(o))
		end
	end
	-- окна
	local center = (n - 1) / 2
	for k = 0, n - 1 do
		local a = -span / 2 + span * (k + 0.5) / n
		local want
		if which == "Front" then
			if floor == 0 then
				want = k ~= center and k % 2 == 1
			else
				want = k % 2 == 1 or k == center
			end
		elseif which == "Back" then
			want = k % 2 == 1
		else
			want = k == math.floor(n / 2)
		end
		if want and (span / n) >= 3.2 then
			window(parent, faceCF(bcf, which, w, d, a, yc + 0.4), math.min(2.4, span / n - 1.2), 3.2, timber)
		end
	end
	return n
end

Buildings.faceCF = faceCF
Buildings.window = window
Buildings.dressFace = dressFace
Buildings.deco = deco

-- Фахверковый дом. Возвращает модель и высоту верха стен.
function Buildings.house(parent: Instance, spec, bcf: CFrame): (Model, number)
	local C = Kit.C
	local P = C.Palette
	local st = spec.Style or { 1, 1, 1 }
	local plaster = P.Plaster[st[1]] or P.Plaster[1]
	local timber = P.Timber[st[2]] or P.Timber[1]
	local roofC = P.Roof[st[3]] or P.Roof[1]
	local m = folder(parent, spec.Name)
	m:SetAttribute("Kind", spec.Kind or "House")
	local W, D, floors = spec.W, spec.D, spec.Floors or 1

	part(m, {
		Name = "Foundation",
		Size = V3(W + 1.4, BASE_Y + 1, D + 1.4),
		CFrame = bcf * CFrame.new(0, (BASE_Y - 1) / 2, 0),
		Material = Enum.Material.Cobblestone,
		Color = P.Stone,
	})

	local wt, dt = W, D
	for f = 0, floors - 1 do
		local jet = if f > 0 then 1 else 0
		local wf, df = W + jet, D + jet
		local yc = BASE_Y + f * FLOOR_H + FLOOR_H / 2
		part(m, {
			Name = "Walls",
			Size = V3(wf, FLOOR_H, df),
			CFrame = bcf * CFrame.new(0, yc, 0),
			Material = Enum.Material.Plaster,
			Color = plaster,
		})
		for _, which in { "Front", "Back", "Left", "Right" } do
			dressFace(m, bcf, which, wf, df, f, yc, timber, f == floors - 1)
		end
		wt, dt = wf, df
	end
	local yt = BASE_Y + floors * FLOOR_H

	-- дверь, ступень, вывеска
	local dcf = faceCF(bcf, "Front", W, D, 0, BASE_Y + 3.1)
	part(
		m,
		deco({
			Name = "DoorFrame",
			Size = V3(4.2, 6.8, 0.3),
			CFrame = dcf * CFrame.new(0, 0.2, -0.12),
			Material = Enum.Material.Wood,
			Color = timber,
		})
	)
	part(m, {
		Name = "Door",
		Size = V3(3.2, 6.2, 0.4),
		CFrame = dcf * CFrame.new(0, 0, -0.3),
		Material = Enum.Material.WoodPlanks,
		Color = P.Door,
		Shadow = false,
	})
	part(
		m,
		deco({
			Name = "Handle",
			Size = V3(0.3, 0.6, 0.3),
			CFrame = dcf * CFrame.new(1, 0, -0.6),
			Material = Enum.Material.Metal,
			Color = Color3.fromRGB(50, 50, 56),
		})
	)
	part(m, {
		Name = "Step",
		Size = V3(5, 1, 2.2),
		CFrame = bcf * CFrame.new(0, 0.5, -D / 2 - 1.1),
		Material = Enum.Material.Cobblestone,
		Color = P.Stone,
	})
	if spec.Sign then
		local board = part(
			m,
			deco({
				Name = "Sign",
				Size = V3(math.min(W - 3, 10), 1.8, 0.35),
				CFrame = faceCF(bcf, "Front", W, D, 0, BASE_Y + 7.3) * CFrame.new(0, 0, -0.5),
				Material = Enum.Material.WoodPlanks,
				Color = P.Sign,
			})
		)
		Kit.label(board, spec.Sign, Enum.NormalId.Front, P.SignText)
	end

	-- чердак (штукатурка под крышей), крыша, конёк, фронтонный каркас
	local rise = dt * 0.42
	local roofTop = bcf * CFrame.new(0, yt, 0)
	gableRoof(m, roofTop, wt, dt, rise, { Name = "Gable", Material = Enum.Material.Plaster, Color = plaster })
	local riseR = rise * (dt + 3) / dt
	gableRoof(
		m,
		roofTop * CFrame.new(0, 0.35, 0),
		wt + 3,
		dt + 3,
		riseR,
		{ Name = "Roof", Material = Enum.Material.WoodPlanks, Color = roofC }
	)
	part(
		m,
		deco({
			Name = "Ridge",
			Size = V3(wt + 3.6, 0.8, 0.8),
			CFrame = roofTop * CFrame.new(0, riseR + 0.3, 0),
			Material = Enum.Material.Wood,
			Color = timber,
		})
	)
	local t = { Material = Enum.Material.Wood, Color = timber }
	for _, s in { -1, 1 } do
		local x = s * (wt / 2 + 0.2)
		local o = table.clone(t)
		o.Name, o.Size, o.CFrame = "TieBeam", V3(0.45, 0.8, dt + 0.4), roofTop * CFrame.new(x, 0.4, 0)
		part(m, deco(o))
		o = table.clone(t)
		o.Name, o.Size, o.CFrame = "KingPost", V3(0.45, rise, 0.6), roofTop * CFrame.new(x, rise / 2, 0)
		part(m, deco(o))
		for _, sz in { -1, 1 } do
			o = table.clone(t)
			o.Name = "Rafter"
			beam(
				m,
				(roofTop * CFrame.new(x, 0.4, sz * dt / 2)).Position,
				(roofTop * CFrame.new(x, rise, 0)).Position,
				0.45,
				0.6,
				deco(o)
			)
		end
	end
	-- труба
	if spec.Chimney ~= false then
		local ch = roofTop * CFrame.new(wt / 4, 0, dt / 5)
		part(m, {
			Name = "Chimney",
			Size = V3(2.2, rise + 3, 2.2),
			CFrame = ch * CFrame.new(0, (rise + 3) / 2, 0),
			Material = Enum.Material.Brick,
			Color = Color3.fromRGB(150, 98, 82),
			Shadow = true,
		})
		local cap = part(
			m,
			deco({
				Name = "ChimneyCap",
				Size = V3(2.8, 0.5, 2.8),
				CFrame = ch * CFrame.new(0, rise + 3.2, 0),
				Material = Enum.Material.Concrete,
				Color = P.Stone,
			})
		)
		if C.Decor and C.Decor.Smoke then
			Kit.smoke(cap)
		end
	end
	return m, yt
end

-- ── Ферма и мельница ──────────────────────────────────────────────────────

function Buildings.farm(parent)
	local C = Kit.C
	local F = C.Farm
	local m = folder(parent, "Farming Area")
	local c = Kit.unitPos(F.Pos, C.Ground.Kinds.Lawn.Top)
	local w, d = F.Size.X, F.Size.Y
	local wood = Color3.fromRGB(122, 92, 64)
	-- изгородь (проход по центру северной стороны)
	local function fenceLine(a: Vector3, b: Vector3, gap: boolean)
		local len = (b - a).Magnitude
		local dir = (b - a).Unit
		local n = math.max(1, math.floor(len / 4 + 0.5))
		for i = 0, n do
			local p = a + dir * (len * i / n)
			if gap and math.abs(i - n / 2) < 0.9 then
				continue
			end
			part(m, {
				Name = "FencePost",
				Size = V3(0.7, 3.4, 0.7),
				CFrame = CFrame.new(p + V3(0, 1.7, 0)),
				Material = Enum.Material.Wood,
				Color = wood,
			})
		end
		local segs = if gap then { { 0, 0.5 - 3.5 / len }, { 0.5 + 3.5 / len, 1 } } else { { 0, 1 } }
		for _, sgm in segs do
			for _, y in { 1.2, 2.6 } do
				beam(
					m,
					a + dir * (len * sgm[1]) + V3(0, y, 0),
					a + dir * (len * sgm[2]) + V3(0, y, 0),
					0.3,
					0.4,
					{ Name = "Rail", Material = Enum.Material.Wood, Color = wood, Shadow = false }
				)
			end
		end
	end
	local x0, x1, z0, z1 = c.X - w / 2, c.X + w / 2, c.Z - d / 2, c.Z + d / 2
	fenceLine(V3(x0, c.Y, z0), V3(x1, c.Y, z0), F.GateSide == "North")
	fenceLine(V3(x0, c.Y, z1), V3(x1, c.Y, z1), F.GateSide == "South")
	fenceLine(V3(x0, c.Y, z0), V3(x0, c.Y, z1), false)
	fenceLine(V3(x1, c.Y, z0), V3(x1, c.Y, z1), false)
	-- земля и гряды
	part(m, {
		Name = "Soil",
		Size = V3(w - 2, 0.3, d - 2),
		CFrame = CFrame.new(c + V3(0, 0.15, 0)),
		Material = Enum.Material.Ground,
		Color = Color3.fromRGB(104, 80, 58),
		Shadow = false,
	})
	local crops = {
		{ Color3.fromRGB(96, 150, 60), V3(1, 1.4, 1) }, -- капуста/зелень
		{ Color3.fromRGB(214, 186, 86), V3(0.5, 2.4, 0.5) }, -- пшеница
		{ Color3.fromRGB(214, 122, 50), V3(1.4, 1.1, 1.4) }, -- тыквы
	}
	local rows = F.Rows
	for r = 0, rows - 1 do
		local rz = z0 + 3 + (d - 6) * (r + 0.5) / rows
		part(m, {
			Name = "Ridge",
			Size = V3(w - 5, 0.8, 2.6),
			CFrame = CFrame.new(c.X, c.Y + 0.4, rz),
			Material = Enum.Material.Ground,
			Color = Color3.fromRGB(92, 70, 50),
			Shadow = false,
		})
		local crop = crops[r % #crops + 1]
		local n = math.floor((w - 7) / 3)
		for i = 0, n - 1 do
			local px = x0 + 3.5 + (w - 7) * (i + 0.5) / n
			part(
				m,
				deco({
					Name = "Crop",
					Size = crop[2],
					CFrame = CFrame.new(px, c.Y + 0.8 + crop[2].Y / 2, rz)
						* rotY(rad((i * 29 + r * 13) % 40)),
					Material = Enum.Material.SmoothPlastic,
					Color = crop[1],
				})
			)
		end
	end
	-- пугало
	local sc = CFrame.new(c.X + w / 2 - 5, c.Y, c.Z + d / 2 - 4)
	part(m, {
		Name = "ScarecrowPole",
		Size = V3(0.5, 7, 0.5),
		CFrame = sc * CFrame.new(0, 3.5, 0),
		Material = Enum.Material.Wood,
		Color = wood,
	})
	part(
		m,
		deco({
			Name = "ScarecrowArms",
			Size = V3(4.6, 0.4, 0.4),
			CFrame = sc * CFrame.new(0, 5, 0),
			Material = Enum.Material.Wood,
			Color = wood,
		})
	)
	part(
		m,
		deco({
			Name = "ScarecrowBody",
			Size = V3(2, 2.4, 1),
			CFrame = sc * CFrame.new(0, 4.6, 0),
			Material = Enum.Material.Fabric,
			Color = Color3.fromRGB(120, 140, 170),
		})
	)
	part(
		m,
		deco({
			Name = "ScarecrowHead",
			Size = V3(1.3, 1.3, 1.3),
			CFrame = sc * CFrame.new(0, 6.5, 0),
			Material = Enum.Material.Fabric,
			Color = Color3.fromRGB(220, 196, 140),
		})
	)
	part(
		m,
		deco({
			Name = "ScarecrowHat",
			Size = V3(2.4, 0.3, 2.4),
			CFrame = sc * CFrame.new(0, 7.3, 0),
			Material = Enum.Material.Fabric,
			Color = Color3.fromRGB(150, 120, 70),
		})
	)
	return m
end

function Buildings.mill(parent)
	local C = Kit.C
	local Mi = C.Mill
	local P = C.Palette
	local m = folder(parent, "Mill")
	local pos = Kit.unitPos(Mi.Pos, C.Ground.Kinds.Lawn.Top)
	local cf = Kit.facing(pos)
	local b, H = Mi.Base, Mi.Height
	part(m, {
		Name = "Base",
		Size = V3(b + 2, 3, b + 2),
		CFrame = cf * CFrame.new(0, 1.5, 0),
		Material = Enum.Material.Cobblestone,
		Color = P.Stone,
	})
	-- башня из трёх сужающихся ярусов с каркасом
	local tiers = 3
	local th = (H - 3) / tiers
	local timber = P.Timber[1]
	for i = 0, tiers - 1 do
		local s = b * (1 - 0.12 * i)
		local yc = 3 + th * (i + 0.5)
		part(m, {
			Name = "Tier",
			Size = V3(s, th, s),
			CFrame = cf * CFrame.new(0, yc, 0),
			Material = Enum.Material.Plaster,
			Color = P.Plaster[2],
		})
		for _, p in { { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } } do
			part(
				m,
				deco({
					Name = "Corner",
					Size = V3(0.8, th, 0.8),
					CFrame = cf * CFrame.new(p[1] * s / 2, yc, p[2] * s / 2),
					Material = Enum.Material.Wood,
					Color = timber,
				})
			)
		end
		part(
			m,
			deco({
				Name = "Band",
				Size = V3(s + 0.6, 0.7, s + 0.6),
				CFrame = cf * CFrame.new(0, 3 + th * (i + 1), 0),
				Material = Enum.Material.Wood,
				Color = timber,
			})
		)
	end
	local topS = b * (1 - 0.12 * (tiers - 1))
	steppedRoof(
		m,
		cf * CFrame.new(0, H + 0.3, 0),
		topS + 2,
		5,
		1.3,
		{ Name = "Roof", Material = Enum.Material.WoodPlanks, Color = P.Roof[1] }
	)
	part(m, {
		Name = "Door",
		Size = V3(3, 5.6, 0.4),
		CFrame = cf * CFrame.new(0, 5.8, -b / 2 - 0.1),
		Material = Enum.Material.WoodPlanks,
		Color = P.Door,
		Shadow = false,
	})
	-- ступица и 4 крыла на фасаде
	local hub = cf * CFrame.new(0, H - 3, -topS / 2 - 1.6)
	part(
		m,
		deco({
			Name = "Axle",
			Size = V3(3, 1.4, 1.4),
			CFrame = hub * CFrame.new(0, 0, 1) * CFrame.Angles(0, math.pi / 2, 0),
			Shape = Enum.PartType.Cylinder,
			Material = Enum.Material.Wood,
			Color = timber,
		})
	)
	part(
		m,
		deco({
			Name = "Hub",
			Size = V3(1.8, 1.8, 1.2),
			CFrame = hub,
			Material = Enum.Material.Wood,
			Color = timber,
		})
	)
	local L = Mi.BladeLength
	for i = 0, 3 do
		local bcf = hub * CFrame.Angles(0, 0, rad(Mi.BladeAngle + 90 * i))
		part(
			m,
			deco({
				Name = "Spar",
				Size = V3(0.6, L, 0.5),
				CFrame = bcf * CFrame.new(0, L / 2, 0),
				Material = Enum.Material.Wood,
				Color = timber,
			})
		)
		part(
			m,
			deco({
				Name = "Sail",
				Size = V3(3, L - 2.5, 0.15),
				CFrame = bcf * CFrame.new(1.8, L / 2 + 1, 0.1),
				Material = Enum.Material.Fabric,
				Color = Color3.fromRGB(230, 220, 196),
			})
		)
		for k = 1, 3 do
			part(
				m,
				deco({
					Name = "Lath",
					Size = V3(3.2, 0.25, 0.3),
					CFrame = bcf * CFrame.new(1.8, 2.2 + (L - 3) * k / 4, -0.05),
					Material = Enum.Material.Wood,
					Color = timber,
				})
			)
		end
	end
	return m
end

-- ── Раскладка домов вдоль улиц ───────────────────────────────────────────

-- Фиксированные препятствия: { center (локальные стады), radius }
function Buildings.fixedObstacles()
	local C = Kit.C
	local out = {}
	table.insert(out, { V3(0, 0, 0), C.u(C.Layout.PlazaR) + 4 })
	local S = C.Shop
	table.insert(out, { V3(S.Pos.X, 0, S.Pos.Y), math.sqrt(S.W ^ 2 + S.D ^ 2) / 2 + 8 })
	local F = C.Farm
	table.insert(out, { Kit.unitPos(F.Pos), math.sqrt(F.Size.X ^ 2 + F.Size.Y ^ 2) / 2 + 3 })
	table.insert(out, { Kit.unitPos(C.Mill.Pos), C.Mill.Base / 2 + C.Mill.BladeLength * 0.7 })
	local wp = C.Plaza.Well.Pos
	table.insert(out, { V3(wp.X, 0, wp.Y), 6 })
	return out
end

local cachedLayout, cachedFor

-- Детерминированная раскладка: { { Name, W, D, Floors, Style, CF, Radius } }. Одна и та же для домов, деревьев и декора.
function Buildings.layout()
	local C = Kit.C
	if cachedFor == C then
		return cachedLayout
	end
	local H = C.Houses
	local P = C.Palette
	local rnd = Random.new(H.Seed)
	local top = C.Ground.Kinds.Lawn.Top
	local roads = Kit.roads()
	local obstacles = Buildings.fixedObstacles()
	local skip = {}
	for _, i in H.SkipRoads or {} do
		skip[i] = true
	end
	local out = {}
	local curb = C.Ground.CurbWidth

	local function fits(pos: Vector3, look: Vector3, w: number, d: number, r: number): boolean
		local right = V3(-look.Z, 0, look.X)
		local pts = { pos }
		for _, sx in { -1, 1 } do
			for _, sz in { -1, 1 } do
				table.insert(
					pts,
					pos + right * (sx * w / 2) + look * (sz * (d / 2 + (if sz > 0 then 2.4 else 0)))
				)
			end
		end
		for _, p in pts do
			if Kit.ellipseNorm(p.X, p.Z) > H.WallClear then
				return false
			end
			if Kit.roadClearance(p.X, p.Z, roads) < curb + 0.5 then
				return false
			end
		end
		for _, o in obstacles do
			if (V3(pos.X, 0, pos.Z) - V3(o[1].X, 0, o[1].Z)).Magnitude < r + o[2] then
				return false
			end
		end
		return true
	end

	local function add(spec, pos: Vector3, facePoint: Vector3)
		local cf = CFrame.lookAt(V3(pos.X, top, pos.Z), V3(facePoint.X, top, facePoint.Z))
		spec.CF = cf
		spec.Radius = math.sqrt(spec.W ^ 2 + spec.D ^ 2) / 2 + 1.5
		table.insert(out, spec)
		table.insert(obstacles, { pos, spec.Radius })
	end

	for _, e in H.Extra or {} do
		local pos = V3(e.Pos.X, 0, e.Pos.Y)
		local fp = if e.FaceTo then V3(e.FaceTo.X, 0, e.FaceTo.Y) else V3(0, 0, 0)
		add({
			Name = e.Name or "House",
			W = e.W,
			D = e.D,
			Floors = e.Floors or 1,
			Style = e.Style or { 1, 1, 1 },
		}, pos, fp)
	end

	for _, s in roads do
		if skip[s[6]] then
			continue
		end
		local a, b = V3(s[1], 0, s[2]), V3(s[3], 0, s[4])
		local len = (b - a).Magnitude
		local dir = (b - a).Unit
		local normal = V3(-dir.Z, 0, dir.X)
		local t0 = if s[6] == "ring" then len / 2 else C.u(C.Layout.PlazaR) + H.StartAt
		local step = if s[6] == "ring" then len else H.Spacing
		local t = t0
		while t <= len - 4 do
			for _, side in { -1, 1 } do
				if rnd:NextNumber() > H.Keep then
					continue
				end
				local size = H.Sizes[rnd:NextInteger(1, #H.Sizes)]
				local w, d = size[1], size[2]
				local setback = s[5] + curb + H.Gap + 2.4 + d / 2
				local base = a + dir * (t + rnd:NextNumber(-3, 3))
				local pos = base + normal * (side * setback)
				local look = (base - pos).Unit
				local r = math.sqrt(w ^ 2 + d ^ 2) / 2 + 1.5
				if fits(pos, look, w, d, r) then
					add({
						Name = "House",
						W = w,
						D = d,
						Floors = size[3],
						Style = {
							rnd:NextInteger(1, #P.Plaster),
							rnd:NextInteger(1, #P.Timber),
							rnd:NextInteger(1, #P.Roof),
						},
					}, pos, base)
				end
			end
			t += step
		end
	end
	for i, h in out do
		h.Name = string.format("House %02d", i)
	end
	cachedLayout, cachedFor = out, C
	return out
end

-- ── Сборка всех построек ──────────────────────────────────────────────────

function Buildings.build(model: Model)
	local houses = folder(model, "Houses")
	for _, spec in Buildings.layout() do
		Buildings.house(houses, spec, spec.CF)
	end
	Buildings.farm(model)
	Buildings.mill(model)
	return #Buildings.layout()
end

return Buildings
