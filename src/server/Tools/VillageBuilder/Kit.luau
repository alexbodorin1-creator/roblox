--!nonstrict
-- Общие хелперы сборщика деревни (VillageBuilder). Kit.init(C) вызывается перед каждой сборкой.

local Kit = {}
local C
local V3 = Vector3.new
local rad = math.rad
local UPRIGHT = CFrame.Angles(0, 0, math.pi / 2)
Kit.UPRIGHT = UPRIGHT

function Kit.init(cfg)
	C = cfg
	Kit.C = cfg
end

function Kit.root(): Folder
	local f = workspace:FindFirstChild("StarterVillage")
	if not f then
		f = Instance.new("Folder")
		f.Name = "StarterVillage"
		f.Parent = workspace
	end
	return f
end

-- Новая модель-раздел вне DataModel; в мир попадает через Kit.commit()
function Kit.section(name: string): Model
	local m = Instance.new("Model")
	m.Name = name
	return m
end

function Kit.commit(m: Model)
	local r = Kit.root()
	local old = r:FindFirstChild(m.Name)
	if old then
		old:Destroy()
	end
	m.Parent = r
	task.wait()
end

-- Локальная CFrame деревни → мировая
function Kit.W(cf: CFrame): CFrame
	return CFrame.new(C.Origin) * cf
end

type PartOpts = {
	Name: string?,
	Size: Vector3,
	CFrame: CFrame, -- локальная (относительно Origin)
	Material: Enum.Material?,
	Color: Color3?,
	Shape: Enum.PartType?,
	Collide: boolean?,
	Shadow: boolean?,
	Transparency: number?,
	Class: string?,
}

function Kit.part(parent: Instance, o: PartOpts): BasePart
	local p = Instance.new(o.Class or "Part")
	p.Name = o.Name or "Part"
	p.Anchored = true
	p.Size = o.Size
	p.CFrame = Kit.W(o.CFrame)
	p.Material = o.Material or Enum.Material.SmoothPlastic
	p.Color = o.Color or Color3.new(1, 1, 1)
	if o.Shape and p:IsA("Part") then
		p.Shape = o.Shape
	end
	local collide = if o.Collide == nil then true else o.Collide
	p.CanCollide = collide
	p.CanQuery = collide
	p.CanTouch = false
	p.CastShadow = if o.Shadow == nil then true else o.Shadow
	p.Transparency = o.Transparency or 0
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

function Kit.folder(parent: Instance, name: string): Model
	local m = Instance.new("Model")
	m.Name = name
	m.Parent = parent
	return m
end

-- Стабильный разброс яркости по позиции (без random — пересборка даёт тот же вид)
function Kit.jitter(c: Color3, x: number, z: number, amt: number): Color3
	local n = math.noise(x * 0.031, z * 0.031, 7.3) + 0.5 * math.noise(x * 0.11, z * 0.11, 1.7)
	local k = 1 + n * amt * 2
	return Color3.new(math.clamp(c.R * k, 0, 1), math.clamp(c.G * k, 0, 1), math.clamp(c.B * k, 0, 1))
end

function Kit.distToSeg(px, pz, ax, az, bx, bz): number
	local dx, dz = bx - ax, bz - az
	local len2 = dx * dx + dz * dz
	local t = if len2 > 0 then math.clamp(((px - ax) * dx + (pz - az) * dz) / len2, 0, 1) else 0
	local cx, cz = ax + dx * t - px, az + dz * t - pz
	return math.sqrt(cx * cx + cz * cz)
end

-- Брусок между двумя точками (локальные XZ) на высоте y
function Kit.beam(parent, a: Vector3, b: Vector3, thick: number, height: number, o)
	local mid = (a + b) / 2
	local len = (b - a).Magnitude
	o = table.clone(o or {})
	o.Size = V3(thick, height, len)
	o.CFrame = CFrame.lookAt(mid, mid + (b - a))
	return Kit.part(parent, o)
end

-- Кольцо из сегментов (окружность в плане)
function Kit.ring(parent, center: Vector3, radius: number, width: number, height: number, count: number, o)
	for i = 0, count - 1 do
		local a0 = rad(360 * i / count)
		local a1 = rad(360 * (i + 1) / count)
		local pa = center + V3(math.cos(a0) * radius, 0, math.sin(a0) * radius)
		local pb = center + V3(math.cos(a1) * radius, 0, math.sin(a1) * radius)
		local dir = (pb - pa).Unit
		Kit.beam(parent, pa - dir * 0.3, pb + dir * 0.3, width, height, o)
	end
end

-- Двускатная крыша: конёк вдоль локальной X. cf — центр основания крыши.
function Kit.gableRoof(parent, cf: CFrame, length: number, depth: number, rise: number, o)
	local half = depth / 2
	local front = table.clone(o)
	front.Class = "WedgePart"
	front.Size = V3(length, rise, half)
	front.CFrame = cf * CFrame.new(0, rise / 2, half / 2) * CFrame.Angles(0, math.pi, 0)
	Kit.part(parent, front)
	local back = table.clone(front)
	back.CFrame = cf * CFrame.new(0, rise / 2, -half / 2)
	Kit.part(parent, back)
end

-- Ступенчатая «пирамида» (блочная крыша башни)
function Kit.steppedRoof(parent, cf: CFrame, base: number, steps: number, stepH: number, o)
	for i = 0, steps - 1 do
		local s = base * (1 - i / steps)
		local p = table.clone(o)
		p.Size = V3(s, stepH, s)
		p.CFrame = cf * CFrame.new(0, stepH * (i + 0.5), 0)
		Kit.part(parent, p)
	end
end

-- Точка зоны/постройки: единицы карты → локальные стады
function Kit.unitPos(v: Vector2, y: number?): Vector3
	return V3(C.u(v.X), y or 0, C.u(v.Y))
end

-- Локальная CFrame «лицом к цели» (перед = −Z модели); по умолчанию — к центру площади
function Kit.facing(pos: Vector3, target: Vector3?): CFrame
	local t = target or V3(0, pos.Y, 0)
	t = V3(t.X, pos.Y, t.Z)
	if (t - pos).Magnitude < 1e-3 then
		return CFrame.new(pos)
	end
	return CFrame.lookAt(pos, t)
end

-- Отрезки дорог в стадах: { ax, az, bx, bz, halfWidth, id } (id — номер радиальной дороги или "ring")
function Kit.roads()
	local out = {}
	for i, r in C.Layout.Roads do
		table.insert(out, { C.u(r[1]), C.u(r[2]), C.u(r[3]), C.u(r[4]), C.u(r[5]) / 2, i })
	end
	local ring = C.Layout.Ring
	if ring then
		local n = ring.Segments
		for i = 0, n - 1 do
			local a = Kit.ellipsePoint(2 * math.pi * i / n, ring.Scale)
			local b = Kit.ellipsePoint(2 * math.pi * (i + 1) / n, ring.Scale)
			table.insert(out, { a.X, a.Z, b.X, b.Z, C.u(ring.Width) / 2, "ring" })
		end
	end
	return out
end

-- Минимальное расстояние от точки до края любой дороги (отрицательное — на дороге)
function Kit.roadClearance(x: number, z: number, roads): number
	local best = math.huge
	for _, s in roads or Kit.roads() do
		local d = Kit.distToSeg(x, z, s[1], s[2], s[3], s[4]) - s[5]
		if d < best then
			best = d
		end
	end
	return best
end

-- Нормированный «радиус» эллипса стены: 1 = линия стены
function Kit.ellipseNorm(x: number, z: number): number
	return math.sqrt((x / C.u(C.Layout.Rx)) ^ 2 + (z / C.u(C.Layout.Rz)) ^ 2)
end

function Kit.ellipsePoint(t: number, scale: number?): Vector3
	local k = scale or 1
	return V3(C.u(C.Layout.Rx) * math.cos(t) * k, 0, C.u(C.Layout.Rz) * math.sin(t) * k)
end

-- Табличка с текстом на грани детали
function Kit.label(p: BasePart, text: string, face: Enum.NormalId, color: Color3, ppS: number?)
	local sg = Instance.new("SurfaceGui")
	sg.Face = face
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = ppS or 40
	sg.LightInfluence = 1
	local tl = Instance.new("TextLabel")
	tl.Size = UDim2.fromScale(1, 1)
	tl.BackgroundTransparency = 1
	tl.Text = text
	tl.TextScaled = true
	tl.Font = Enum.Font.Fantasy
	tl.TextColor3 = color
	tl.Parent = sg
	sg.Parent = p
	return sg
end

-- Лёгкий дым из трубы
function Kit.smoke(p: BasePart)
	local e = Instance.new("ParticleEmitter")
	e.Name = "ChimneySmoke"
	e.Texture = "rbxasset://textures/particles/smoke_main.dds"
	e.Rate = 1.6
	e.Lifetime = NumberRange.new(4, 6)
	e.Speed = NumberRange.new(2, 3)
	e.SpreadAngle = Vector2.new(8, 8)
	e.EmissionDirection = Enum.NormalId.Top
	e.Acceleration = Vector3.new(1.2, 0.4, 0.6)
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.2), NumberSequenceKeypoint.new(1, 5.5) })
	e.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.55),
		NumberSequenceKeypoint.new(0.6, 0.75),
		NumberSequenceKeypoint.new(1, 1),
	})
	e.Color = ColorSequence.new(Color3.fromRGB(214, 214, 218))
	e.LightInfluence = 1
	e.RotSpeed = NumberRange.new(-20, 20)
	e.Rotation = NumberRange.new(0, 360)
	e.Parent = p
	return e
end

return Kit
