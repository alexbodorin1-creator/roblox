--!nonstrict
-- Недостающие клипы двуручника: Greatsword_Dash / _Parry / _Stagger / _Equip / _Air.
-- Раньше в этих состояниях играли одноручные анимации, и левую руку (IK на рукояти) выворачивало.
-- Нужен ServerStorage.AnimPackTools (studio_scripts/anim_pack_tools.luau). Запуск: Command Bar, режим Edit.
-- Результат: ServerStorage.GeneratedAnimations и RBX_ANIMSAVES.Rig; возвращает отчёт по ключам.

local T = require(game:GetService("ServerStorage"):FindFirstChild("AnimPackTools", true):Clone())

local E, D, P = Enum.PoseEasingStyle, Enum.PoseEasingDirection, Enum.AnimationPriority
local GRIP = 0.7 -- от правой кисти до левой вдоль рукояти (в игре LeftHandZ 0.5 × Scale 1.45)
T.gripRot = CFrame.Angles(0, 0, math.rad(90)) -- как EDGE_DOWN_GRIP в Config/Weapons
T.bladeReach = 7.2
T.gripBack = 1.2

-- Стойка Greatsword_Idle: в неё возвращаются рывок, парирование и смена оружия.
local STANCE = {
	Root = { -3, -12, 0 },
	Waist = { -3, -6, 0 },
	Neck = { 2, 16, 0 },
	LHip = { 22, 0, -9 },
	LKnee = { -32 },
	RHip = { -12, 0, 11 },
	RKnee = { -24 },
}
local READY_HAND, READY_BLADE = { 0.25, 0.3, 1.4 }, { -0.08, 0.72, -0.69 }

local function key(t, name, pose, hand, blade, extra)
	local k = { t = t, name = name, style = E.Cubic, dir = D.InOut, pose = pose, blade = blade, twoHand = GRIP, wide = true }
	if hand.torso then
		k.handT = hand
	else
		k.hand = hand
	end
	for field, v in extra or {} do
		k[field] = v
	end
	return k
end

local CLIPS = {
	-- Рывок: корпус вперёд, меч прижат к груди и смотрит вверх-назад через правое плечо.
	{
		name = "Greatsword_Dash",
		priority = P.Action2,
		base = STANCE,
		keys = {
			key(0, "Launch", { Root = { -22, 0, 0 }, Waist = { -8, 0, 0 }, Neck = { 22, 0, 0 }, LHip = { 40, 0, -4 }, LKnee = { -70 }, RHip = { -15, 0, 6 }, RKnee = { -60 } }, { 0.4, 0.2, 1.15, torso = true }, { 0.72, 0.6, 0.1 }, { dir = D.Out }),
			key(0.12, "Tuck", { Root = { -27, 0, 0 }, Waist = { -10, 0, 0 }, Neck = { 26, 0, 0 }, LHip = { 60, 0, -4 }, LKnee = { -100 }, RHip = { 25, 0, 6 }, RKnee = { -95 }, LFoot = -15, RFoot = -20 }, { 0.4, 0.2, 1.15, torso = true }, { 0.74, 0.57, 0.16 }, { lift = 0.25 }),
			key(0.3, "Land", { Root = { -14, -4, 0 }, Waist = { -6, -4, 0 }, Neck = { 14, 8, 0 }, LHip = { 35, 0, -6 }, LKnee = { -58 }, RHip = { -22, 0, 8 }, RKnee = { -46 } }, { 0.35, 0.2, 1.2, torso = true }, { 0.55, 0.78, -0.2 }),
			key(0.55, "Recover", {}, READY_HAND, READY_BLADE),
		},
	},
	-- Парирование: из блока отбив плоскостью клинка вправо.
	{
		name = "Greatsword_Parry",
		priority = P.Action2,
		base = STANCE,
		markers = { { "HitStart", 0.02 }, { "HitEnd", 0.18 } },
		keys = {
			key(0, "Guard", { Root = { -2, 8, 0 }, Waist = { -3, 8, 0 }, Neck = { 4, -12, 0 } }, { 0.1, 0.45, 1.25 }, { 0.25, 0.88, -0.4 }, { dir = D.Out }),
			key(0.12, "Deflect", { Root = { 0, -16, 0 }, Waist = { 2, -16, 0 }, Neck = { 0, 28, 0 } }, { 0.6, 0.6, 1.25 }, { 0.8, 0.5, -0.33 }, { dir = D.Out }),
			key(0.26, "Hold", { Root = { 0, -19, 0 }, Waist = { 2, -18, 0 }, Neck = { 0, 33, 0 } }, { 0.65, 0.55, 1.2 }, { 0.85, 0.42, -0.3 }),
			key(0.55, "Return", {}, READY_HAND, READY_BLADE),
		},
	},
	-- Оглушение: корпус откинут, тяжёлый клинок упал остриём к земле, персонаж держится за рукоять.
	{
		name = "Greatsword_Stagger",
		priority = P.Action2,
		loop = true,
		base = STANCE,
		keys = {
			key(0, "Recoil", { Root = { 5, -6, 0 }, Waist = { 8, -4, 0 }, Neck = { 14, 4, 0 }, LHip = { 12, 0, -6 }, LKnee = { -30 }, RHip = { -8, 0, 8 }, RKnee = { -26 } }, { 0.4, 0.0, 0.95 }, { 0.3, -0.28, -0.91 }),
			key(0.6, "Sway", { Root = { 6, -6, 3 }, Waist = { 10, -4, -4 }, Neck = { 17, 4, 5 }, LHip = { 12, 0, -6 }, LKnee = { -33 }, RHip = { -8, 0, 8 }, RKnee = { -29 } }, { 0.39, -0.05, 0.93 }, { 0.33, -0.3, -0.9 }),
			{ t = 1.2, name = "Recoil_loop", copy = 1 },
		},
	},
	-- Смена оружия: снять меч с правого плеча и опустить в стойку.
	{
		name = "Greatsword_Equip",
		priority = P.Action,
		base = STANCE,
		keys = {
			key(0, "Shoulder", { Root = { 0, -18, 0 }, Waist = { 3, -14, 0 }, Neck = { 0, 28, 0 } }, { 0.6, 0.95, 0.95 }, { 0.62, 0.62, 0.48 }),
			key(0.28, "Lift", { Root = { -1, -10, 0 }, Waist = { 2, -6, 0 }, Neck = { 0, 14, 0 } }, { 0.35, 0.95, 1.2 }, { 0.2, 0.97, -0.15 }, { dir = D.In }),
			key(0.46, "Drop", { Root = { -6, -8, 0 }, Waist = { -8, -4, 0 }, Neck = { 8, 12, 0 }, LHip = { 28, 0, -9 }, LKnee = { -44 }, RHip = { -12, 0, 11 }, RKnee = { -34 } }, { 0.25, 0.15, 1.45 }, { -0.05, 0.45, -0.89 }, { dir = D.Out }),
			key(0.75, "Ready", {}, READY_HAND, READY_BLADE),
		},
	},
	-- Прыжок и падение: ноги поджаты, меч обеими руками перед корпусом.
	{
		name = "Greatsword_Air",
		priority = P.Movement,
		loop = true,
		ground = false,
		base = STANCE,
		keys = {
			key(0, "Float", { Root = { -6, 0, 0 }, Waist = { -4, -4, 0 }, Neck = { 8, 4, 0 }, LHip = { 42, 0, -5 }, LKnee = { -62 }, LFoot = -20, RHip = { -6, 0, 6 }, RKnee = { -48 }, RFoot = -35 }, { 0.2, 0.4, 1.25 }, { 0.3, 0.86, -0.41 }, { wide = false }),
			key(0.5, "Drift", { Root = { -7, 0, 0 }, Waist = { -5, -4, 0 }, Neck = { 9, 4, 0 }, LHip = { 38, 0, -5 }, LKnee = { -56 }, LFoot = -20, RHip = { -9, 0, 6 }, RKnee = { -43 }, RFoot = -35 }, { 0.2, 0.43, 1.25 }, { 0.3, 0.87, -0.39 }, { wide = false }),
			{ t = 1, name = "Float_loop", copy = 1 },
		},
	},
}

local only = _G.GreatswordOnly -- имя одного клипа для быстрой пересборки (или nil — все)
local report = {}
for _, clip in CLIPS do
	if not only or only == clip.name then
		local kfs, text = T.build(clip)
		T.saveForEditor(kfs)
		table.insert(report, text)
		task.wait()
	end
end
return table.concat(report, "\n")
