--!nonstrict
-- Большой магазин у точки появления: открытый торговый зал с аркадой, фахверковый второй этаж,
-- полосатый навес, вывеска SHOP, длинный прилавок, полки, оружейная стена, манекен с доспехом,
-- R15-торговец и якорь окна магазина.
-- Логику даёт существующий ShopService: якорь с тегом Shop.StallTag ("ShopStall") и атрибутом ShopId
-- получает ProximityPrompt, модель с тегом "ShopMerchant" — idle-анимацию и взгляд на игрока.
-- Система здания: перед = −Z, y = 0 — верх газона.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local Kit = require(script.Parent.Kit)
local Buildings = require(script.Parent.Buildings)
local Props = require(script.Parent.Props)

local Shop = {}

local V3 = Vector3.new
local rad = math.rad
local part, folder, beam, gableRoof = Kit.part, Kit.folder, Kit.beam, Kit.gableRoof
local deco = Buildings.deco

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

-- ── Торговец (R15, как в лавке первой карты) ──────────────────────────────

local function weld(
	rig: Model,
	limb: string,
	name: string,
	size: Vector3,
	offset: CFrame,
	color: Color3,
	material: Enum.Material
)
	local host = rig:FindFirstChild(limb)
	if not host then
		return
	end
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = host.CFrame * offset
	p.Color = color
	p.Material = material
	p.CanCollide, p.CanTouch, p.CanQuery = false, false, false
	p.Massless = true
	p.CastShadow = false
	p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	local w = Instance.new("WeldConstraint")
	w.Part0, w.Part1 = host, p
	w.Parent = p
	p.Parent = rig
end

local function merchant(parent: Instance, localCF: CFrame, spec, shopId: string): Model?
	local desc = Instance.new("HumanoidDescription")
	desc.HeadColor = spec.Skin
	desc.TorsoColor = spec.Shirt
	desc.LeftArmColor = spec.Shirt
	desc.RightArmColor = spec.Shirt
	desc.LeftLegColor = spec.Pants
	desc.RightLegColor = spec.Pants
	local ok, rig = pcall(function()
		return Players:CreateHumanoidModelFromDescription(desc, Enum.HumanoidRigType.R15)
	end)
	if not ok or not rig then
		warn("[VillageBuilder] торговец не создан: " .. tostring(rig))
		return nil
	end
	rig.Name = "Merchant"
	for _, n in { "Animate", "Body Colors" } do
		local c = rig:FindFirstChild(n)
		if c then
			c:Destroy()
		end
	end
	for _, d in rig:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide, d.CanTouch, d.CanQuery = false, false, false
			if d.Name == "LeftHand" or d.Name == "RightHand" then
				d.Color = spec.Skin
			end
		end
	end
	local hum = rig:FindFirstChildOfClass("Humanoid")
	hum.DisplayName = spec.Name
	hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.Viewer
	hum.NameDisplayDistance = 45
	if not hum:FindFirstChildOfClass("Animator") then
		Instance.new("Animator").Parent = hum
	end
	rig.HumanoidRootPart.Anchored = true

	-- на пол: низ рамки модели — в высоту cf
	local cf = Kit.W(localCF)
	rig:PivotTo(cf)
	local bcf, bsize = rig:GetBoundingBox()
	rig:PivotTo(rig:GetPivot() + V3(0, cf.Y - (bcf.Y - bsize.Y / 2), 0))

	local ut, lt, head = rig.UpperTorso, rig.LowerTorso, rig.Head
	local leather = Enum.Material.Leather
	weld(
		rig,
		"UpperTorso",
		"ApronBib",
		V3(ut.Size.X * 0.62, ut.Size.Y * 0.7, 0.1),
		CFrame.new(0, -ut.Size.Y * 0.12, -ut.Size.Z / 2 - 0.05),
		spec.Apron,
		leather
	)
	weld(
		rig,
		"LowerTorso",
		"ApronSkirt",
		V3(lt.Size.X * 0.9, 1.9, 0.1),
		CFrame.new(0, -0.75, -lt.Size.Z / 2 - 0.07),
		spec.Apron,
		leather
	)
	weld(
		rig,
		"LowerTorso",
		"Belt",
		V3(lt.Size.X + 0.06, 0.22, lt.Size.Z + 0.06),
		CFrame.new(0, 0.08, 0),
		Color3.fromRGB(58, 40, 30),
		leather
	)
	weld(
		rig,
		"LowerTorso",
		"Buckle",
		V3(0.3, 0.26, 0.06),
		CFrame.new(0, 0.08, -lt.Size.Z / 2 - 0.05),
		Color3.fromRGB(196, 158, 86),
		Enum.Material.Metal
	)
	for _, sx in { -1, 1 } do
		weld(
			rig,
			"UpperTorso",
			"ApronStrap",
			V3(0.14, ut.Size.Y * 0.55, 0.06),
			CFrame.new(sx * ut.Size.X * 0.26, ut.Size.Y * 0.26, -ut.Size.Z / 2 - 0.06),
			spec.Apron,
			leather
		)
	end
	weld(
		rig,
		"Head",
		"Hair",
		V3(head.Size.X + 0.08, head.Size.Y * 0.36, head.Size.Z + 0.08),
		CFrame.new(0, head.Size.Y * 0.36, 0.02),
		spec.Hair,
		Enum.Material.SmoothPlastic
	)
	weld(
		rig,
		"Head",
		"HairBack",
		V3(head.Size.X + 0.06, head.Size.Y * 0.55, 0.22),
		CFrame.new(0, head.Size.Y * 0.08, head.Size.Z / 2 + 0.06),
		spec.Hair,
		Enum.Material.SmoothPlastic
	)
	weld(
		rig,
		"Head",
		"Beard",
		V3(head.Size.X * 0.7, 0.42, 0.12),
		CFrame.new(0, -head.Size.Y * 0.36, -head.Size.Z / 2 - 0.02),
		spec.Hair,
		Enum.Material.SmoothPlastic
	)
	weld(
		rig,
		"Head",
		"Cap",
		V3(head.Size.X + 0.16, 0.36, head.Size.Z + 0.16),
		CFrame.new(0, head.Size.Y * 0.55, 0),
		Color3.fromRGB(120, 48, 42),
		Enum.Material.Fabric
	)

	rig:SetAttribute("ShopId", shopId)
	rig:SetAttribute("IdleAnimation", spec.IdleAnimation)
	rig.Parent = parent
	CollectionService:AddTag(rig, "ShopMerchant")
	return rig
end

-- ── Мелкие предметы ───────────────────────────────────────────────────────

local GOODS = {
	Color3.fromRGB(206, 72, 72),
	Color3.fromRGB(84, 160, 210),
	Color3.fromRGB(110, 190, 96),
	Color3.fromRGB(226, 180, 70),
	Color3.fromRGB(160, 100, 200),
}

local function bottle(parent, cf: CFrame, color: Color3, scale: number?)
	local s = scale or 1
	cylV(
		parent,
		"Bottle",
		0.55 * s,
		0.8 * s,
		cf * CFrame.new(0, 0.4 * s, 0),
		deco({ Material = Enum.Material.Glass, Color = color, Transparency = 0.15 })
	)
	cylV(
		parent,
		"Neck",
		0.22 * s,
		0.3 * s,
		cf * CFrame.new(0, 0.95 * s, 0),
		deco({ Material = Enum.Material.Glass, Color = color, Transparency = 0.15 })
	)
	cylV(
		parent,
		"Cork",
		0.2 * s,
		0.16 * s,
		cf * CFrame.new(0, 1.15 * s, 0),
		deco({ Material = Enum.Material.Wood, Color = Color3.fromRGB(150, 110, 70) })
	)
end

local function sword(parent, cf: CFrame, len: number?)
	local L = len or 3.6
	part(
		parent,
		deco({
			Name = "Blade",
			Size = V3(0.14, L, 0.4),
			CFrame = cf * CFrame.new(0, L / 2 + 0.9, 0),
			Material = Enum.Material.Metal,
			Color = Color3.fromRGB(196, 202, 212),
		})
	)
	part(
		parent,
		deco({
			Name = "Guard",
			Size = V3(0.22, 0.18, 1.1),
			CFrame = cf * CFrame.new(0, 0.85, 0),
			Material = Enum.Material.Metal,
			Color = Color3.fromRGB(196, 158, 86),
		})
	)
	part(
		parent,
		deco({
			Name = "Grip",
			Size = V3(0.2, 0.8, 0.2),
			CFrame = cf * CFrame.new(0, 0.4, 0),
			Material = Enum.Material.Wood,
			Color = Color3.fromRGB(70, 50, 40),
		})
	)
end

local function signText(board: BasePart, text: string, faces, ppS: number, sizeY: number?)
	for _, face in faces do
		local g = Instance.new("SurfaceGui")
		g.Name = "SignText"
		g.Face = face
		g.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		g.PixelsPerStud = ppS
		g.LightInfluence = 0.35
		local t = Instance.new("TextLabel")
		t.BackgroundTransparency = 1
		t.AnchorPoint = Vector2.new(0.5, 0.5)
		t.Position = UDim2.fromScale(0.5, 0.52)
		t.Size = UDim2.fromScale(0.86, sizeY or 0.78)
		t.Text = text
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
		g.Parent = board
	end
end

-- ── Здание ────────────────────────────────────────────────────────────────

function Shop.cf(): CFrame
	local C = Kit.C
	local S = C.Shop
	local top = C.Ground.Kinds.Lawn.Top
	return CFrame.lookAt(V3(S.Pos.X, top, S.Pos.Y), V3(S.FaceTo.X, top, S.FaceTo.Y))
end

function Shop.build(model: Model)
	local C = Kit.C
	local S = C.Shop
	local P = C.Palette
	local m = folder(model, "ShopHouse")
	m:SetAttribute("ShopId", S.ShopId)
	local cf = Shop.cf()
	local function at(x, y, z)
		return cf * CFrame.new(x, y, z)
	end
	local W, D, GH, UH = S.W, S.D, S.GroundH, S.UpperH
	local hw, hd = W / 2, D / 2
	local timber = { Material = Enum.Material.Wood, Color = S.Timber }
	local FY = 1.6
	local F = FY + 0.2 -- уровень пола

	-- цоколь, ступень, пол
	part(m, {
		Name = "Plinth",
		Size = V3(W + 2, FY + 1, D + 2),
		CFrame = at(0, (FY - 1) / 2, 0),
		Material = Enum.Material.Cobblestone,
		Color = P.Stone,
	})
	part(m, {
		Name = "Step",
		Size = V3(W - 6, 1.8, 2),
		CFrame = at(0, -0.1, -hd - 2),
		Material = Enum.Material.Cobblestone,
		Color = Color3.fromRGB(150, 148, 150),
	})
	part(m, {
		Name = "Floor",
		Size = V3(W, 0.2, D),
		CFrame = at(0, FY + 0.1, 0),
		Material = Enum.Material.WoodPlanks,
		Color = Color3.fromRGB(150, 112, 78),
		Shadow = false,
	})

	-- торговый зал: глухие задняя и боковые стены, фасад — открытая аркада
	part(m, {
		Name = "BackWall",
		Size = V3(W, GH, 0.8),
		CFrame = at(0, F + GH / 2, hd - 0.4),
		Material = Enum.Material.Plaster,
		Color = S.Plaster,
	})
	for _, sx in { -1, 1 } do
		part(m, {
			Name = "SideWall",
			Size = V3(0.8, GH, D),
			CFrame = at(sx * (hw - 0.4), F + GH / 2, 0),
			Material = Enum.Material.Plaster,
			Color = S.Plaster,
		})
	end
	local groundBox = cf * CFrame.new(0, 0, 0)
	for _, which in { "Back", "Left", "Right" } do
		Buildings.dressFace(m, groundBox, which, W, D, 0, F + GH / 2, S.Timber, false, GH)
	end
	-- аркада: столбы на каменных тумбах, укосины, балка-прогон
	local posts = 6
	for k = 0, posts - 1 do
		local x = -hw + 0.7 + (W - 1.4) * k / (posts - 1)
		part(m, {
			Name = "PostBase",
			Size = V3(1.9, 1.2, 1.9),
			CFrame = at(x, F + 0.6, -hd + 0.7),
			Material = Enum.Material.Cobblestone,
			Color = P.Stone,
		})
		local o = table.clone(timber)
		o.Name, o.Size, o.CFrame =
			"ArcadePost", V3(1.2, GH - 1.2, 1.2), at(x, F + 1.2 + (GH - 1.2) / 2, -hd + 0.7)
		part(m, o)
		for _, sx in { -1, 1 } do
			if (k == 0 and sx < 0) or (k == posts - 1 and sx > 0) then
				continue
			end
			local a = at(x + sx * 0.6, F + GH - 3.2, -hd + 0.7).Position
			local b = at(x + sx * 2.6, F + GH - 1.2, -hd + 0.7).Position
			o = table.clone(timber)
			o.Name = "KneeBrace"
			beam(m, a, b, 0.6, 0.6, deco(o))
		end
	end
	local o = table.clone(timber)
	o.Name, o.Size, o.CFrame = "FrontBeam", V3(W + 0.4, 1.2, 1.3), at(0, F + GH - 0.6, -hd + 0.7)
	part(m, o)
	-- балки потолка внутри
	for _, z in { -hd + 5, 0, hd - 4 } do
		o = table.clone(timber)
		o.Name, o.Size, o.CFrame = "CeilingJoist", V3(W - 1.6, 0.8, 0.8), at(0, F + GH - 0.4, z)
		part(m, deco(o))
	end
	-- торцы балок перекрытия под выступом 2-го этажа
	for x = -hw + 1.5, hw - 1.5, 2.6 do
		o = table.clone(timber)
		o.Name, o.Size, o.CFrame = "JoistEnd", V3(0.6, 0.6, 1.6), at(x, F + GH + 0.3, -hd - 0.7)
		part(m, deco(o))
	end
	-- вывеска с ассортиментом на прогоне
	local sub = part(
		m,
		deco({
			Name = "SubSign",
			Size = V3(W - 10, 1.1, 0.25),
			CFrame = at(0, F + GH - 0.6, -hd - 0.05),
			Material = Enum.Material.WoodPlanks,
			Color = P.Sign,
		})
	)
	signText(sub, S.SubSign, { Enum.NormalId.Front }, 40, 0.8)

	-- второй этаж: выступ на 1.5 стада над аркадой, фахверк, окна с ящиками цветов
	local jet = 1.5
	local uW, uD = W + 1, D + jet
	local ubox = cf * CFrame.new(0, 0, -jet / 2)
	local uy = F + GH + UH / 2
	part(m, {
		Name = "UpperWalls",
		Size = V3(uW, UH, uD),
		CFrame = ubox * CFrame.new(0, uy, 0),
		Material = Enum.Material.Plaster,
		Color = S.Plaster,
	})
	for _, which in { "Front", "Back", "Left", "Right" } do
		local n = Buildings.dressFace(m, ubox, which, uW, uD, 1, uy, S.Timber, true, UH)
		if which == "Front" then
			-- ящики с цветами под окнами
			for k = 0, n - 1 do
				local center = (n - 1) / 2
				if k % 2 == 1 or k == center then
					local a = -uW / 2 + uW * (k + 0.5) / n
					local fcf = Buildings.faceCF(ubox, "Front", uW, uD, a, uy - 2.1)
					part(
						m,
						deco({
							Name = "FlowerBox",
							Size = V3(2.8, 0.7, 0.9),
							CFrame = fcf * CFrame.new(0, 0, -0.75),
							Material = Enum.Material.WoodPlanks,
							Color = Color3.fromRGB(120, 84, 56),
						})
					)
					for i = -1, 1 do
						part(
							m,
							deco({
								Name = "Flower",
								Size = V3(0.7, 0.6, 0.6),
								CFrame = fcf * CFrame.new(i * 0.85, 0.55, -0.75),
								Material = Enum.Material.SmoothPlastic,
								Color = C.Decor.FlowerColors[(k + i + 3) % #C.Decor.FlowerColors + 1],
							})
						)
					end
				end
			end
		end
	end
	-- крыша (конёк вдоль фасада), чердачный фронтон, конёк, труба с дымом
	local yt = F + GH + UH
	local roofBase = ubox * CFrame.new(0, yt, 0)
	local rise = uD * 0.42
	gableRoof(
		m,
		roofBase,
		uW,
		uD,
		rise,
		{ Name = "Gable", Material = Enum.Material.Plaster, Color = S.Plaster }
	)
	local riseR = rise * (uD + 3) / uD
	gableRoof(
		m,
		roofBase * CFrame.new(0, 0.35, 0),
		uW + 3,
		uD + 3,
		riseR,
		{ Name = "Roof", Material = Enum.Material.WoodPlanks, Color = S.Roof }
	)
	o = table.clone(timber)
	o.Name, o.Size, o.CFrame = "Ridge", V3(uW + 3.6, 0.9, 0.9), roofBase * CFrame.new(0, riseR + 0.35, 0)
	part(m, deco(o))
	for _, sx in { -1, 1 } do
		local x = sx * (uW / 2 + 0.2)
		o = table.clone(timber)
		o.Name, o.Size, o.CFrame = "TieBeam", V3(0.5, 0.8, uD + 0.4), roofBase * CFrame.new(x, 0.4, 0)
		part(m, deco(o))
		o = table.clone(timber)
		o.Name, o.Size, o.CFrame = "KingPost", V3(0.5, rise, 0.7), roofBase * CFrame.new(x, rise / 2, 0)
		part(m, deco(o))
		for _, sz in { -1, 1 } do
			o = table.clone(timber)
			o.Name = "Rafter"
			beam(
				m,
				(roofBase * CFrame.new(x, 0.4, sz * uD / 2)).Position,
				(roofBase * CFrame.new(x, rise, 0)).Position,
				0.5,
				0.7,
				deco(o)
			)
		end
	end
	for _, sx in { -1, 1 } do
		local ch = roofBase * CFrame.new(sx * uW * 0.3, 0, uD / 5)
		part(m, {
			Name = "Chimney",
			Size = V3(2.6, rise + 3.5, 2.6),
			CFrame = ch * CFrame.new(0, (rise + 3.5) / 2, 0),
			Material = Enum.Material.Brick,
			Color = Color3.fromRGB(150, 98, 82),
		})
		local cap = part(
			m,
			deco({
				Name = "ChimneyCap",
				Size = V3(3.2, 0.5, 3.2),
				CFrame = ch * CFrame.new(0, rise + 3.7, 0),
				Material = Enum.Material.Concrete,
				Color = P.Stone,
			})
		)
		if C.Decor.Smoke then
			Kit.smoke(cap)
		end
	end

	-- большая вывеска SHOP на фасаде 2-го этажа (поверх центрального окна), с коваными уголками
	local signCF = Buildings.faceCF(ubox, "Front", uW, uD, 0, uy + 0.3) * CFrame.new(0, 0, -0.75)
	local board = part(
		m,
		deco({
			Name = "SignBoard",
			Size = V3(11, 3.6, 0.5),
			CFrame = signCF,
			Material = Enum.Material.Wood,
			Color = Color3.fromRGB(70, 48, 34),
		})
	)
	for _, sy in { -1, 1 } do
		part(
			m,
			deco({
				Name = "SignTrim",
				Size = V3(11.4, 0.25, 0.6),
				CFrame = signCF * CFrame.new(0, sy * 1.85, 0),
				Material = Enum.Material.Metal,
				Color = Color3.fromRGB(46, 46, 54),
			})
		)
	end
	for _, sx in { -1, 1 } do
		part(
			m,
			deco({
				Name = "SignTrim",
				Size = V3(0.25, 3.9, 0.6),
				CFrame = signCF * CFrame.new(sx * 5.6, 0, 0),
				Material = Enum.Material.Metal,
				Color = Color3.fromRGB(46, 46, 54),
			})
		)
		for _, sy in { -1, 1 } do
			part(
				m,
				deco({
					Name = "Rivet",
					Size = V3(0.3, 0.3, 0.3),
					CFrame = signCF * CFrame.new(sx * 5.1, sy * 1.4, -0.3),
					Shape = Enum.PartType.Ball,
					Material = Enum.Material.Metal,
					Color = Color3.fromRGB(196, 158, 86),
				})
			)
		end
	end
	signText(board, S.Sign, { Enum.NormalId.Front }, 50)

	-- полосатый навес над аркадой: полосы, ламбрекен с фестонами, кованые укосины
	local awnDepth, awnDrop = 5, 1.8
	local tilt = math.atan2(awnDrop, awnDepth)
	local strips = 16
	local aw = W - 1
	local sw = aw / strips
	local awTop = F + GH - 1.3
	for i = 0, strips - 1 do
		local x = -aw / 2 + sw * (i + 0.5)
		local col = S.Awning[i % 2 + 1]
		part(
			m,
			deco({
				Name = "Awning",
				Size = V3(sw, 0.18, math.sqrt(awnDepth ^ 2 + awnDrop ^ 2) + 0.1),
				CFrame = at(x, awTop - awnDrop / 2, -hd - awnDepth / 2) * CFrame.Angles(-tilt, 0, 0),
				Material = Enum.Material.Fabric,
				Color = col,
			})
		)
		part(
			m,
			deco({
				Name = "Valance",
				Size = V3(sw, 0.7, 0.1),
				CFrame = at(x, awTop - awnDrop - 0.35, -hd - awnDepth),
				Material = Enum.Material.Fabric,
				Color = col,
			})
		)
		part(
			m,
			deco({
				Name = "Scallop",
				Size = V3(0.1, sw * 0.8, sw * 0.8),
				CFrame = at(x, awTop - awnDrop - 0.7, -hd - awnDepth) * CFrame.Angles(0, math.pi / 2, 0),
				Shape = Enum.PartType.Cylinder,
				Material = Enum.Material.Fabric,
				Color = col,
			})
		)
	end
	for k = 0, posts - 1, posts - 1 do
		local x = -hw + 0.7 + (W - 1.4) * k / (posts - 1)
		local a = at(x * 0.97, F + GH - 4.5, -hd + 0.2).Position
		local b = at(x * 0.97, awTop - awnDrop - 0.1, -hd - awnDepth + 0.3).Position
		beam(
			m,
			a,
			b,
			0.2,
			0.2,
			deco({ Name = "AwningBrace", Material = Enum.Material.Metal, Color = Color3.fromRGB(46, 46, 54) })
		)
	end

	-- знамёна по краям фасада
	for _, sx in { -1, 1 } do
		local bcf = at(sx * (hw - 2.2), F + GH + UH * 0.45, -hd - jet - 0.35)
		part(
			m,
			deco({
				Name = "BannerRod",
				Size = V3(3.6, 0.3, 0.3),
				CFrame = bcf * CFrame.new(0, 3, 0),
				Material = Enum.Material.Metal,
				Color = Color3.fromRGB(46, 46, 54),
			})
		)
		part(
			m,
			deco({
				Name = "Banner",
				Size = V3(3, 6, 0.15),
				CFrame = bcf,
				Material = Enum.Material.Fabric,
				Color = Color3.fromRGB(128, 40, 42),
			})
		)
		part(
			m,
			deco({
				Name = "BannerCoin",
				Size = V3(0.2, 1.6, 1.6),
				CFrame = bcf * CFrame.new(0, 0.6, -0.12) * CFrame.Angles(0, math.pi / 2, 0),
				Shape = Enum.PartType.Cylinder,
				Material = Enum.Material.Metal,
				Color = Color3.fromRGB(212, 170, 80),
			})
		)
		part(
			m,
			deco({
				Name = "BannerTail",
				Class = "WedgePart",
				Size = V3(3, 1.2, 0.15),
				CFrame = bcf * CFrame.new(0, -3.6, 0) * CFrame.Angles(0, 0, math.pi),
				Material = Enum.Material.Fabric,
				Color = Color3.fromRGB(128, 40, 42),
			})
		)
	end

	-- ── интерьер ──
	local inner = folder(m, "Interior")
	part(
		inner,
		deco({
			Name = "Rug",
			Size = V3(W - 12, 0.06, 5),
			CFrame = at(0, F + 0.03, -hd + 3.2),
			Material = Enum.Material.Fabric,
			Color = Color3.fromRGB(140, 46, 44),
		})
	)
	part(
		inner,
		deco({
			Name = "RugBorder",
			Size = V3(W - 11, 0.04, 5.8),
			CFrame = at(0, F + 0.02, -hd + 3.2),
			Material = Enum.Material.Fabric,
			Color = Color3.fromRGB(210, 170, 90),
		})
	)
	-- длинный прилавок с боковыми крыльями
	local cz = -hd + 6.5
	local cw = W - 10
	part(inner, {
		Name = "Counter",
		Size = V3(cw, 3, 1.6),
		CFrame = at(0, F + 1.5, cz),
		Material = Enum.Material.WoodPlanks,
		Color = Color3.fromRGB(140, 102, 70),
	})
	part(inner, {
		Name = "CounterTop",
		Size = V3(cw + 0.6, 0.3, 2.2),
		CFrame = at(0, F + 3.15, cz - 0.1),
		Material = Enum.Material.Wood,
		Color = Color3.fromRGB(110, 78, 52),
	})
	for _, sx in { -1, 1 } do
		part(inner, {
			Name = "CounterWing",
			Size = V3(1.6, 3, 4.4),
			CFrame = at(sx * (cw / 2 - 0.8), F + 1.5, cz + 3),
			Material = Enum.Material.WoodPlanks,
			Color = Color3.fromRGB(140, 102, 70),
		})
		part(
			inner,
			deco({
				Name = "CounterWingTop",
				Size = V3(2.2, 0.3, 4.8),
				CFrame = at(sx * (cw / 2 - 0.8), F + 3.15, cz + 3),
				Material = Enum.Material.Wood,
				Color = Color3.fromRGB(110, 78, 52),
			})
		)
	end
	for x = -cw / 2 + 2, cw / 2 - 2, 3 do
		part(
			inner,
			deco({
				Name = "CounterPanel",
				Size = V3(0.3, 2.4, 0.15),
				CFrame = at(x, F + 1.5, cz - 0.85),
				Material = Enum.Material.Wood,
				Color = S.Timber,
			})
		)
	end
	local topY = F + 3.3
	-- на прилавке: зелья, клинок на подставке, книга, мешок монет, сундучок с золотом, свитки
	for i = 0, 4 do
		bottle(inner, at(-cw / 2 + 2 + i * 0.75, topY, cz - 0.2), GOODS[i + 1], 0.9)
	end
	part(
		inner,
		deco({
			Name = "BladeStand",
			Size = V3(3.4, 0.25, 0.8),
			CFrame = at(-2.5, topY + 0.12, cz - 0.1),
			Material = Enum.Material.Wood,
			Color = S.Timber,
		})
	)
	part(
		inner,
		deco({
			Name = "DisplayBlade",
			Size = V3(3.2, 0.1, 0.42),
			CFrame = at(-2.4, topY + 0.4, cz - 0.1),
			Material = Enum.Material.Metal,
			Color = Color3.fromRGB(200, 206, 216),
		})
	)
	part(
		inner,
		deco({
			Name = "DisplayGuard",
			Size = V3(0.16, 0.16, 1),
			CFrame = at(-0.7, topY + 0.4, cz - 0.1),
			Material = Enum.Material.Metal,
			Color = Color3.fromRGB(196, 158, 86),
		})
	)
	part(
		inner,
		deco({
			Name = "Ledger",
			Size = V3(1.3, 0.22, 0.95),
			CFrame = at(1.2, topY + 0.11, cz - 0.2) * rotY(12),
			Material = Enum.Material.SmoothPlastic,
			Color = Color3.fromRGB(236, 226, 200),
		})
	)
	part(
		inner,
		deco({
			Name = "LedgerCover",
			Size = V3(1.36, 0.08, 1),
			CFrame = at(1.2, topY + 0.02, cz - 0.2) * rotY(12),
			Material = Enum.Material.Fabric,
			Color = Color3.fromRGB(120, 48, 42),
		})
	)
	part(
		inner,
		deco({
			Name = "CoinPouch",
			Size = V3(0.8, 0.7, 0.8),
			CFrame = at(3, topY + 0.35, cz),
			Shape = Enum.PartType.Ball,
			Material = Enum.Material.Fabric,
			Color = Color3.fromRGB(170, 140, 96),
		})
	)
	local chest = at(cw / 2 - 3, topY, cz)
	part(
		inner,
		deco({
			Name = "Chest",
			Size = V3(2.2, 1.1, 1.3),
			CFrame = chest * CFrame.new(0, 0.55, 0),
			Material = Enum.Material.WoodPlanks,
			Color = Color3.fromRGB(120, 70, 44),
		})
	)
	part(
		inner,
		deco({
			Name = "ChestGold",
			Size = V3(2, 0.3, 1.1),
			CFrame = chest * CFrame.new(0, 1.2, 0),
			Material = Enum.Material.Metal,
			Color = Color3.fromRGB(226, 184, 70),
		})
	)
	part(
		inner,
		deco({
			Name = "ChestLid",
			Size = V3(2.2, 1.2, 0.15),
			CFrame = chest * CFrame.new(0, 1.65, 0.7) * CFrame.Angles(rad(-15), 0, 0),
			Material = Enum.Material.WoodPlanks,
			Color = Color3.fromRGB(120, 70, 44),
		})
	)
	for _, sx in { -1, 1 } do
		part(
			inner,
			deco({
				Name = "ChestBand",
				Size = V3(0.2, 1.15, 1.35),
				CFrame = chest * CFrame.new(sx * 0.7, 0.55, 0),
				Material = Enum.Material.Metal,
				Color = Color3.fromRGB(196, 158, 86),
			})
		)
	end
	for i = 0, 2 do
		cylV(
			inner,
			"Coin",
			0.35,
			0.08,
			at(cw / 2 - 5.2 + i * 0.4, topY + 0.04 + i * 0.08, cz - 0.4),
			deco({ Material = Enum.Material.Metal, Color = Color3.fromRGB(226, 184, 70) })
		)
	end

	-- полки у задней стены: три яруса банок и склянок
	local bz = hd - 1.5
	for tier = 0, 2 do
		local y = F + 2.6 + tier * 2.4
		part(
			inner,
			deco({
				Name = "Shelf",
				Size = V3(W - 8, 0.3, 1.4),
				CFrame = at(0, y, bz),
				Material = Enum.Material.Wood,
				Color = Color3.fromRGB(120, 86, 58),
			})
		)
		local n = 11
		for i = 0, n - 1 do
			local x = -(W - 10) / 2 + (W - 10) * i / (n - 1)
			if (i + tier) % 3 == 0 then
				part(
					inner,
					deco({
						Name = "Jar",
						Size = V3(0.9, 1, 0.9),
						CFrame = at(x, y + 0.65, bz),
						Material = Enum.Material.SmoothPlastic,
						Color = Color3.fromRGB(196, 170, 130),
					})
				)
			else
				bottle(inner, at(x, y + 0.15, bz), GOODS[(i * 3 + tier) % #GOODS + 1], 0.8)
			end
		end
	end
	for _, x in { -(W - 8) / 2, 0, (W - 8) / 2 } do
		part(
			inner,
			deco({
				Name = "ShelfUpright",
				Size = V3(0.4, 7.4, 1.4),
				CFrame = at(x, F + 5.3, bz),
				Material = Enum.Material.Wood,
				Color = S.Timber,
			})
		)
	end

	-- оружейная стена слева: стойка с мечами, щит, скрещённые копья
	local lw = at(-hw + 1.4, F, 1)
	part(inner, {
		Name = "RackBase",
		Size = V3(1.4, 0.4, 7),
		CFrame = lw * CFrame.new(0, 0.2, 0),
		Material = Enum.Material.Wood,
		Color = S.Timber,
	})
	part(
		inner,
		deco({
			Name = "RackRail",
			Size = V3(1.4, 0.3, 7),
			CFrame = lw * CFrame.new(0, 3.4, 0),
			Material = Enum.Material.Wood,
			Color = S.Timber,
		})
	)
	for i = 0, 4 do
		sword(
			inner,
			lw * CFrame.new(0, 0.4, -2.8 + i * 1.4) * CFrame.Angles(0, 0, rad(-6)),
			3.2 + (i % 2) * 0.6
		)
	end
	local shield = at(-hw + 0.9, F + 7.4, -2)
	-- ось цилиндра (X) смотрит от стены в зал
	part(
		inner,
		deco({
			Name = "Shield",
			Size = V3(0.3, 3, 3),
			CFrame = shield,
			Shape = Enum.PartType.Cylinder,
			Material = Enum.Material.Wood,
			Color = Color3.fromRGB(70, 90, 130),
		})
	)
	part(
		inner,
		deco({
			Name = "ShieldRim",
			Size = V3(0.2, 3.3, 3.3),
			CFrame = shield * CFrame.new(-0.1, 0, 0),
			Shape = Enum.PartType.Cylinder,
			Material = Enum.Material.Metal,
			Color = Color3.fromRGB(58, 58, 64),
		})
	)
	part(
		inner,
		deco({
			Name = "ShieldBoss",
			Size = V3(0.5, 0.9, 0.9),
			CFrame = shield * CFrame.new(0.2, 0, 0),
			Shape = Enum.PartType.Cylinder,
			Material = Enum.Material.Metal,
			Color = Color3.fromRGB(196, 158, 86),
		})
	)
	for _, a in { 35, -35 } do
		part(
			inner,
			deco({
				Name = "Spear",
				Size = V3(0.25, 9, 0.25),
				CFrame = at(-hw + 1, F + 7.4, 3.5) * CFrame.Angles(rad(a), 0, 0),
				Material = Enum.Material.Wood,
				Color = Color3.fromRGB(120, 86, 58),
			})
		)
	end

	-- манекен с доспехом справа
	local mq = at(hw - 2.6, F, 0) * rotY(-60)
	part(inner, {
		Name = "MannequinBase",
		Size = V3(2.2, 0.4, 2.2),
		CFrame = mq * CFrame.new(0, 0.2, 0),
		Material = Enum.Material.Wood,
		Color = S.Timber,
	})
	part(
		inner,
		deco({
			Name = "MannequinPole",
			Size = V3(0.3, 3.2, 0.3),
			CFrame = mq * CFrame.new(0, 1.9, 0),
			Material = Enum.Material.Wood,
			Color = S.Timber,
		})
	)
	part(inner, {
		Name = "Cuirass",
		Size = V3(2.2, 2.4, 1.2),
		CFrame = mq * CFrame.new(0, 4.6, 0),
		Material = Enum.Material.Metal,
		Color = Color3.fromRGB(150, 158, 170),
	})
	for _, sx in { -1, 1 } do
		part(
			inner,
			deco({
				Name = "Pauldron",
				Size = V3(1.1, 0.8, 1.4),
				CFrame = mq * CFrame.new(sx * 1.4, 5.7, 0) * CFrame.Angles(0, 0, rad(-sx * 18)),
				Material = Enum.Material.Metal,
				Color = Color3.fromRGB(130, 138, 150),
			})
		)
	end
	part(
		inner,
		deco({
			Name = "Helmet",
			Size = V3(1.3, 1.3, 1.3),
			CFrame = mq * CFrame.new(0, 6.7, 0),
			Shape = Enum.PartType.Ball,
			Material = Enum.Material.Metal,
			Color = Color3.fromRGB(150, 158, 170),
		})
	)
	part(
		inner,
		deco({
			Name = "Plume",
			Size = V3(0.3, 0.9, 1.2),
			CFrame = mq * CFrame.new(0, 7.5, 0.1),
			Material = Enum.Material.Fabric,
			Color = Color3.fromRGB(176, 60, 52),
		})
	)

	-- бочки и ящики по углам
	for _, p in { { -hw + 2, hd - 3.5 }, { -hw + 4.3, hd - 3.2 }, { hw - 2, hd - 3.5 } } do
		cylV(
			inner,
			"Barrel",
			2,
			2.6,
			at(p[1], F + 1.3, p[2]),
			{ Material = Enum.Material.WoodPlanks, Color = Color3.fromRGB(128, 90, 60) }
		)
		cylV(
			inner,
			"Hoop",
			2.1,
			0.2,
			at(p[1], F + 1.9, p[2]),
			deco({ Material = Enum.Material.Metal, Color = Color3.fromRGB(58, 58, 64) })
		)
	end
	part(inner, {
		Name = "Crate",
		Size = V3(2, 2, 2),
		CFrame = at(hw - 4.4, F + 1, hd - 3.4) * rotY(14),
		Material = Enum.Material.WoodPlanks,
		Color = Color3.fromRGB(150, 112, 74),
	})
	part(
		inner,
		deco({
			Name = "Crate",
			Size = V3(1.5, 1.5, 1.5),
			CFrame = at(hw - 4.2, F + 2.75, hd - 3.4) * rotY(-8),
			Material = Enum.Material.WoodPlanks,
			Color = Color3.fromRGB(160, 120, 80),
		})
	)

	-- подвесные фонари внутри
	for _, x in { -W / 4, 0, W / 4 } do
		local lcf = at(x, F + GH - 0.8, -hd + 5)
		part(
			inner,
			deco({
				Name = "LanternChain",
				Size = V3(0.12, 1.4, 0.12),
				CFrame = lcf * CFrame.new(0, -0.7, 0),
				Material = Enum.Material.Metal,
				Color = Color3.fromRGB(46, 46, 54),
			})
		)
		local glass = part(
			inner,
			deco({
				Name = "Lantern",
				Size = V3(0.9, 1.2, 0.9),
				CFrame = lcf * CFrame.new(0, -2, 0),
				Material = Enum.Material.Glass,
				Color = Color3.fromRGB(255, 214, 150),
				Transparency = 0.3,
			})
		)
		part(
			inner,
			deco({
				Name = "LanternCap",
				Size = V3(1.1, 0.3, 1.1),
				CFrame = lcf * CFrame.new(0, -1.3, 0),
				Material = Enum.Material.Metal,
				Color = Color3.fromRGB(46, 46, 54),
			})
		)
		local l = Instance.new("PointLight")
		l.Color = Color3.fromRGB(255, 196, 128)
		l.Range = 16
		l.Brightness = 0.9
		l.Shadows = false
		l.Parent = glass
	end

	-- снаружи: бочка с копьями, ящик со склянками, фонари у ступеней
	local outside = folder(m, "Front")
	local lb = at(-hw + 3, 0, -hd - 3.4)
	cylV(
		outside,
		"SpearBarrel",
		2.2,
		2.6,
		lb * CFrame.new(0, 1.3, 0),
		{ Material = Enum.Material.WoodPlanks, Color = Color3.fromRGB(128, 90, 60) }
	)
	for _, a in { { -12, 0 }, { 8, 10 }, { 2, -14 } } do
		part(
			outside,
			deco({
				Name = "SpearShaft",
				Size = V3(0.22, 7, 0.22),
				CFrame = lb * CFrame.new(0, 4, 0) * CFrame.Angles(rad(a[1]), 0, rad(a[2])),
				Material = Enum.Material.Wood,
				Color = Color3.fromRGB(120, 86, 58),
			})
		)
		part(
			outside,
			deco({
				Name = "SpearTip",
				Size = V3(0.4, 0.9, 0.12),
				CFrame = lb
					* CFrame.new(0, 4, 0)
					* CFrame.Angles(rad(a[1]), 0, rad(a[2]))
					* CFrame.new(0, 3.9, 0),
				Material = Enum.Material.Metal,
				Color = Color3.fromRGB(200, 206, 216),
			})
		)
	end
	local rb = at(hw - 3, 0, -hd - 3.4) * rotY(10)
	part(outside, {
		Name = "PotionCrate",
		Size = V3(2.6, 1.6, 1.8),
		CFrame = rb * CFrame.new(0, 0.8, 0),
		Material = Enum.Material.WoodPlanks,
		Color = Color3.fromRGB(150, 112, 74),
	})
	for i = 0, 3 do
		bottle(outside, rb * CFrame.new(-0.9 + i * 0.6, 1.4, 0), GOODS[i + 1], 0.8)
	end
	for _, sx in { -1, 1 } do
		Props.lamp(
			outside,
			at(sx * (hw + 2.5), 0, -hd - 2.5) * rotY(if sx > 0 then 90 else -90),
			C.Decor.Lamps.Height
		)
	end

	-- торговец за прилавком и якорь окна магазина
	merchant(m, at(0, F, cz + 2), S.Merchant, S.ShopId)
	local anchor = part(m, {
		Name = "ShopAnchor",
		Size = V3(1, 1, 1),
		CFrame = at(0, F + 4.4, cz - 0.6),
		Transparency = 1,
		Collide = false,
		Shadow = false,
	})
	anchor:SetAttribute("ShopId", S.ShopId)
	CollectionService:AddTag(anchor, "ShopStall")
	return m
end

return Shop
