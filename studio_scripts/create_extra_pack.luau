--!nonstrict
-- Дополнительный пак анимаций для R15 (Workspace.Rig) — всё, что раньше делала процедурка:
--   Sword_Walk     — шаг с мечом (медленное движение, тач-стик не до упора), цикл 1.0 с, Movement
--   Sword_Sprint   — спринт (Shift): сильный наклон, клинок за спиной, цикл 0.6 с, Movement
--   Sword_Parry    — успешное парирование: отбив клинка вправо-вверх и возврат в стойку, Action2
--   Sword_Stagger  — оглушение / пробитый блок: корпус откинут, меч опущен, цикл 1.2 с, Action2
--   Sword_Equip    — смена оружия: достать из-за левого бедра, взмах, стойка, Action
--   Enemy_Telegraph — замах моба над головой во время телеграфа (красная подсветка), цикл 0.8 с, Action
--   Enemy_Chop     — удар моба сверху с выпадом из поднятого положения, Action
-- Маркеры HitStart/HitEnd/ComboWindow — у ударов (см. AnimationsConfig.Markers).
--
-- Запуск в Studio (режим Edit), после create_sword_slash1 и create_combat_pack: ModuleScript
-- AnimPackTools (studio_scripts/anim_pack_tools.luau) в ServerStorage, затем этот файл — в Command Bar
-- (или как ModuleScript через require). Результат — как у combat pack:
-- ServerStorage.GeneratedAnimations.<имя> + копии в ServerStorage.RBX_ANIMSAVES.Rig для Animation Editor.

local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local toolsModule = ServerStorage:FindFirstChild("AnimPackTools", true)
	or ReplicatedStorage:FindFirstChild("AnimPackTools", true)
assert(toolsModule, "нужен ModuleScript AnimPackTools (studio_scripts/anim_pack_tools.luau)")
local T = require(toolsModule:Clone())

local E = Enum.PoseEasingStyle
local D = Enum.PoseEasingDirection
local P = Enum.AnimationPriority

-- Боевая стойка — та же, что в create_combat_pack (из неё стартуют и в неё возвращаются действия).
local IDLE = {
	Root = { 0, -12, 0 },
	Waist = { 3, -10, 0 },
	Neck = { 0, 22, 0 },
	RShoulder = { 40, 40, 15 },
	RElbow = { 50, -30 },
	LShoulder = { 25, -10, -10 },
	LElbow = { 55, 0 },
	LHip = { 18, 0, -4 },
	LKnee = { -28 },
	RHip = { -10, 0, 6 },
	RKnee = { -24 },
}
local IDLE_BLADE = { -0.1, 0.4, -0.9 }

local BLOCK = {
	Root = { -4, 8, 0 },
	Waist = { -4, 10, 0 },
	Neck = { 2, -15, 0 },
	RShoulder = { 50, 30, 30 },
	RElbow = { 100, -40 },
	LShoulder = { 90, -30, -30 },
	LElbow = { 70, 0 },
	LHip = { 30, 0, -8 },
	LKnee = { -50 },
	RHip = { -6, 0, 8 },
	RKnee = { -42 },
}

-- Меч над головой (замах моба) и выпад (удар сверху) — как у Sword_Slash3.
local RAISED = {
	Root = { 4, -4, 0 },
	Waist = { 8, -4, 0 },
	Neck = { -8, 6, 0 },
	LShoulder = { 150, -15, -5 },
	LElbow = { 60, 0 },
	LHip = { 14, 0, -4 },
	LKnee = { -18 },
	RHip = { -8, 0, 6 },
	RKnee = { -16 },
}
local RAISED_TENSE = table.clone(RAISED)
RAISED_TENSE.Root = { 6, -6, 0 }
RAISED_TENSE.Waist = { 11, -6, 0 }
local LUNGE = {
	Root = { -16, 0, 0 },
	RootPos = { 0, 0, -0.7 },
	Waist = { -14, 0, 0 },
	Neck = { 16, 0, 0 },
	LShoulder = { -25, 0, -30 },
	LElbow = { 30, 0 },
	LHip = { 58, 0, -6 },
	LKnee = { -75 },
	RHip = { -28, 0, 8 },
	RKnee = { -38 },
	RFoot = -25,
}
local LUNGE_HOLD = table.clone(LUNGE)
LUNGE_HOLD.Root = { -18, 0, 0 }
LUNGE_HOLD.Waist = { -17, 0, 0 }
LUNGE_HOLD.RootPos = { 0, 0, -0.75 }

local CLIPS = {}

---------------------------------------------------------------------------
-- Sword_Walk — спокойный шаг: корпус почти прямой, меч опущен вперёд-вниз,
-- правая рука чуть качается в противофазе правой ноге.
---------------------------------------------------------------------------
local WALK_BLADE = { 0.25, -0.35, -0.9 }
local WALK = {
	ContactL = {
		Root = { -3, -4, 0 }, Waist = { -2, 6, 0 }, Neck = { 3, -2, 0 },
		RShoulder = { 14, 0, 8 }, RElbow = { 22, 0 },
		LShoulder = { -18, 0, -7 }, LElbow = { 22, 0 },
		LHip = { 26, 0, -2 }, LKnee = { -8 }, LFoot = 6,
		RHip = { -20, 0, 2 }, RKnee = { -24 }, RFoot = -18,
	},
	PassL = {
		Root = { -3, 0, 0 }, Waist = { -2, 0, 0 }, Neck = { 3, 0, 0 },
		RShoulder = { 8, 0, 8 }, RElbow = { 22, 0 },
		LShoulder = { 0, 0, -7 }, LElbow = { 20, 0 },
		LHip = { 0, 0, -2 }, LKnee = { -10 }, LFoot = 0,
		RHip = { 26, 0, 2 }, RKnee = { -52 }, RFoot = -6,
	},
	ContactR = {
		Root = { -3, 4, 0 }, Waist = { -2, -6, 0 }, Neck = { 3, 2, 0 },
		RShoulder = { 2, 0, 8 }, RElbow = { 22, 0 },
		LShoulder = { 18, 0, -7 }, LElbow = { 26, 0 },
		RHip = { 26, 0, 2 }, RKnee = { -8 }, RFoot = 6,
		LHip = { -20, 0, -2 }, LKnee = { -24 }, LFoot = -18,
	},
	PassR = {
		Root = { -3, 0, 0 }, Waist = { -2, 0, 0 }, Neck = { 3, 0, 0 },
		RShoulder = { 8, 0, 8 }, RElbow = { 22, 0 },
		LShoulder = { 0, 0, -7 }, LElbow = { 20, 0 },
		RHip = { 0, 0, 2 }, RKnee = { -10 }, RFoot = 0,
		LHip = { 26, 0, -2 }, LKnee = { -52 }, LFoot = -6,
	},
}
table.insert(CLIPS, {
	name = "Sword_Walk",
	priority = P.Movement,
	loop = true,
	base = {},
	keys = {
		{ t = 0, name = "ContactL", style = E.Cubic, dir = D.InOut, pose = WALK.ContactL, blade = WALK_BLADE },
		{ t = 0.25, name = "PassL", style = E.Cubic, dir = D.InOut, lift = 0.08, pose = WALK.PassL, blade = WALK_BLADE },
		{ t = 0.5, name = "ContactR", style = E.Cubic, dir = D.InOut, pose = WALK.ContactR, blade = WALK_BLADE },
		{ t = 0.75, name = "PassR", style = E.Cubic, dir = D.InOut, lift = 0.08, pose = WALK.PassR, blade = WALK_BLADE },
		{ t = 1.0, name = "ContactL_loop", copy = 1 },
	},
})

---------------------------------------------------------------------------
-- Sword_Sprint — аниме-спринт: корпус сильно вперёд, правая рука отведена назад,
-- клинок стелется за спиной, шаг длиннее и чаще, чем у Sword_Run.
---------------------------------------------------------------------------
local SPRINT_BLADE = { 0.25, 0.3, 0.92 }
local SPRINT = {
	ContactL = {
		Root = { -24, -6, 0 }, Waist = { -10, 10, 0 }, Neck = { 24, -4, 0 },
		LShoulder = { -45, 0, -12 }, LElbow = { 90, 0 },
		LHip = { 52, 0, -2 }, LKnee = { -22 }, LFoot = 6,
		RHip = { -36, 0, 2 }, RKnee = { -62 }, RFoot = -45,
	},
	PassL = {
		Root = { -24, 0, 0 }, Waist = { -10, 0, 0 }, Neck = { 24, 0, 0 },
		LShoulder = { 5, 0, -12 }, LElbow = { 95, 0 },
		LHip = { 8, 0, -2 }, LKnee = { -28 }, LFoot = 0,
		RHip = { 68, 0, 2 }, RKnee = { -112 }, RFoot = -12,
	},
	ContactR = {
		Root = { -24, 6, 0 }, Waist = { -10, -10, 0 }, Neck = { 24, 4, 0 },
		LShoulder = { 55, 0, -12 }, LElbow = { 100, 0 },
		RHip = { 52, 0, 2 }, RKnee = { -22 }, RFoot = 6,
		LHip = { -36, 0, -2 }, LKnee = { -62 }, LFoot = -45,
	},
	PassR = {
		Root = { -24, 0, 0 }, Waist = { -10, 0, 0 }, Neck = { 24, 0, 0 },
		LShoulder = { 5, 0, -12 }, LElbow = { 95, 0 },
		RHip = { 8, 0, 2 }, RKnee = { -28 }, RFoot = 0,
		LHip = { 68, 0, -2 }, LKnee = { -112 }, LFoot = -12,
	},
}
table.insert(CLIPS, {
	name = "Sword_Sprint",
	priority = P.Movement,
	loop = true,
	base = {},
	keys = {
		{ t = 0, name = "ContactL", style = E.Linear, pose = SPRINT.ContactL, handT = { 1.05, -1.25, -0.75 }, blade = SPRINT_BLADE },
		{ t = 0.15, name = "PassL", style = E.Linear, lift = 0.22, pose = SPRINT.PassL, handT = { 1.05, -1.2, -0.65 }, blade = SPRINT_BLADE },
		{ t = 0.3, name = "ContactR", style = E.Linear, pose = SPRINT.ContactR, handT = { 1.05, -1.25, -0.8 }, blade = SPRINT_BLADE },
		{ t = 0.45, name = "PassR", style = E.Linear, lift = 0.22, pose = SPRINT.PassR, handT = { 1.05, -1.2, -0.65 }, blade = SPRINT_BLADE },
		{ t = 0.6, name = "ContactL_loop", style = E.Linear, copy = 1 },
	},
})

---------------------------------------------------------------------------
-- Sword_Parry — из защитной стойки резкий отбив клинка наружу (вправо-вверх), задержка, возврат.
---------------------------------------------------------------------------
local DEFLECT = {
	Root = { -4, -16, 0 }, Waist = { -6, -24, 0 }, Neck = { 2, 14, 0 },
	LShoulder = { 30, -10, -30 }, LElbow = { 40, 0 },
	LHip = { 30, 0, -8 }, LKnee = { -50 }, RHip = { -6, 0, 8 }, RKnee = { -42 },
}
local DEFLECT_HOLD = table.clone(DEFLECT)
DEFLECT_HOLD.Root = { -4, -18, 0 }
DEFLECT_HOLD.Waist = { -6, -27, 0 }
table.insert(CLIPS, {
	name = "Sword_Parry",
	priority = P.Action2,
	base = IDLE,
	markers = { { "HitStart", 0.02 }, { "HitEnd", 0.16 } },
	keys = {
		{ t = 0, name = "Guard", style = E.Cubic, dir = D.Out, pose = BLOCK, blade = { -0.5, 0.8, -0.3 } },
		{ t = 0.1, name = "Deflect", style = E.Cubic, dir = D.Out, pose = DEFLECT, hand = { 1.3, 1.25, 1.0 }, blade = { 0.85, 0.45, -0.25 } },
		{ t = 0.24, name = "Hold", style = E.Cubic, dir = D.InOut, pose = DEFLECT_HOLD, hand = { 1.4, 1.15, 0.9 }, blade = { 0.9, 0.35, -0.2 } },
		{ t = 0.5, name = "Return", blade = IDLE_BLADE },
	},
})

---------------------------------------------------------------------------
-- Sword_Stagger — оглушение: откинутый корпус, опущенный меч, лёгкое пошатывание.
---------------------------------------------------------------------------
local STAGGER = {
	Root = { 6, 0, 0 }, Waist = { 14, 0, 0 }, Neck = { 18, 0, 0 },
	RShoulder = { -6, 0, 24 }, RElbow = { 12, 0 },
	LShoulder = { -5, 0, -25 }, LElbow = { 15, 0 },
	LHip = { 10, 0, -4 }, LKnee = { -26 }, RHip = { -6, 0, 6 }, RKnee = { -20 },
}
local STAGGER_SWAY = table.clone(STAGGER)
STAGGER_SWAY.Root = { 8, 0, 3 }
STAGGER_SWAY.Waist = { 16, 0, -4 }
STAGGER_SWAY.Neck = { 21, 0, 5 }
STAGGER_SWAY.LShoulder = { -3, 0, -28 }
table.insert(CLIPS, {
	name = "Sword_Stagger",
	priority = P.Action2,
	loop = true,
	base = {},
	keys = {
		{ t = 0, name = "Recoil", style = E.Cubic, dir = D.InOut, pose = STAGGER, blade = { 0.45, -0.45, -0.75 } },
		{ t = 0.6, name = "Sway", style = E.Cubic, dir = D.InOut, pose = STAGGER_SWAY, blade = { 0.47, -0.48, -0.72 } },
		{ t = 1.2, name = "Recoil_loop", copy = 1 },
	},
})

---------------------------------------------------------------------------
-- Sword_Equip — достать меч из-за левого бедра: разворот корпуса, взмах вверх-вправо, стойка.
---------------------------------------------------------------------------
table.insert(CLIPS, {
	name = "Sword_Equip",
	priority = P.Action,
	base = IDLE,
	keys = {
		{
			t = 0, name = "Reach", style = E.Cubic, dir = D.InOut,
			pose = { Root = { 0, 15, 0 }, Waist = { -4, 22, 0 }, Neck = { 6, -18, 0 }, LShoulder = { -10, 0, -12 }, LElbow = { 20, 0 } },
			hand = { -0.15, -0.45, 0.85 }, blade = { -0.3, -0.4, 0.85 },
		},
		{
			t = 0.25, name = "Draw", style = E.Cubic, dir = D.Out,
			pose = { Root = { 0, 0, 0 }, Waist = { 0, -6, 0 }, Neck = { 0, 10, 0 }, LShoulder = { 15, 0, -15 }, LElbow = { 35, 0 } },
			hand = { 0.5, 0.95, 0.9 }, blade = { 0.6, 0.7, -0.3 },
		},
		{
			t = 0.45, name = "Flourish", style = E.Cubic, dir = D.InOut,
			pose = { Root = { 0, -8, 0 }, Waist = { 2, -10, 0 }, Neck = { 0, 18, 0 } },
			hand = { 0.8, 0.6, 1.1 }, blade = { 0.2, 0.5, -0.85 },
		},
		{ t = 0.7, name = "Ready", blade = IDLE_BLADE },
	},
})

---------------------------------------------------------------------------
-- Enemy_Telegraph — моб держит меч над головой, пока горит красная подсветка (цикл).
---------------------------------------------------------------------------
table.insert(CLIPS, {
	name = "Enemy_Telegraph",
	priority = P.Action,
	loop = true,
	base = {},
	keys = {
		{ t = 0, name = "Raised", style = E.Cubic, dir = D.InOut, pose = RAISED, hand = { 0.6, 2.15, 0.35 }, blade = { 0.05, 0.97, 0.2 } },
		{ t = 0.4, name = "Tense", style = E.Cubic, dir = D.InOut, pose = RAISED_TENSE, hand = { 0.6, 2.2, 0.22 }, blade = { 0.05, 0.93, 0.36 } },
		{ t = 0.8, name = "Raised_loop", copy = 1 },
	},
})

---------------------------------------------------------------------------
-- Enemy_Chop — удар сверху из поднятого положения (после телеграфа): сразу рубит, без повторного замаха.
---------------------------------------------------------------------------
table.insert(CLIPS, {
	name = "Enemy_Chop",
	priority = P.Action,
	base = IDLE,
	markers = { { "HitStart", 0.04 }, { "HitEnd", 0.2 } },
	keys = {
		{ t = 0, name = "Raised", style = E.Linear, dir = D.In, pose = RAISED_TENSE, hand = { 0.6, 2.2, 0.22 }, blade = { 0.05, 0.93, 0.36 } },
		{ t = 0.12, name = "Chop", style = E.Linear, dir = D.In, pose = LUNGE, hand = { 0.6, 0.0, 2.85 }, blade = { 0.0, -0.3, -0.95 } },
		{ t = 0.18, name = "Impact", style = E.Cubic, dir = D.Out, pose = LUNGE_HOLD, hand = { 0.55, -0.4, 2.95 }, blade = { 0.0, -0.6, -0.8 } },
		{ t = 0.45, name = "Hold", style = E.Cubic, dir = D.InOut, pose = LUNGE_HOLD, hand = { 0.55, -0.4, 2.95 }, blade = { 0.0, -0.6, -0.8 } },
		{ t = 0.8, name = "Return", blade = IDLE_BLADE },
	},
})

---------------------------------------------------------------------------
-- Сборка + копии для Animation Editor.
---------------------------------------------------------------------------
local report = {}
for _, clip in CLIPS do
	local kfs, text = T.build(clip)
	T.saveForEditor(kfs)
	table.insert(report, text)
	task.wait()
end
local text = table.concat(report, "\n")
print(text)
return text
