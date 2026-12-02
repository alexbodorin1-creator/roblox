--!nonstrict
-- Боевой пак анимаций для R15 (Workspace.Rig): Sword_Slash2, Sword_Slash3, Dash, Block_Idle,
-- Sword_Idle, Sword_Run. Sword_Slash1 — отдельно (create_sword_slash1.luau).
--
-- Запуск в Studio (режим Edit):
--   1. ModuleScript "AnimPackTools" с кодом studio_scripts/anim_pack_tools.luau
--      в ServerStorage (или ReplicatedStorage).
--   2. Код этого файла — в Command Bar (или require, если он лежит ModuleScript'ом).
-- Результат: ServerStorage.GeneratedAnimations.<имя> + копии в ServerStorage.RBX_ANIMSAVES.Rig
-- (Animation Editor → … → Load). В Output — отчёт по каждому ключу.

local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local toolsModule = ServerStorage:FindFirstChild("AnimPackTools", true)
	or ReplicatedStorage:FindFirstChild("AnimPackTools", true)
	or ReplicatedStorage:FindFirstChild("_AnimPackTools", true)
assert(toolsModule, "нужен ModuleScript AnimPackTools (studio_scripts/anim_pack_tools.luau)")
local T = require(toolsModule:Clone())

local E = Enum.PoseEasingStyle
local D = Enum.PoseEasingDirection
local P = Enum.AnimationPriority

-- Боевая стойка (из неё стартуют и в неё возвращаются удары и рывок).
local IDLE = {
	Root = { 0, -12, 0 },
	Waist = { -3, -8, 0 },
	Neck = { 0, 18, 0 },
	RShoulder = { 40, 40, 15 },
	RElbow = { 50, -30 },
	LShoulder = { 25, -10, -10 },
	LElbow = { 55, 0 },
	LHip = { 18, 0, -4 },
	LKnee = { -28 },
	RHip = { -10, 0, 6 },
	RKnee = { -24 },
}
local IDLE_BLADE = { -0.1, 0.4, -0.9 } -- остриё вперёд-вверх, чуть к центру

local CLIPS = {}

-- 4. Sword_Idle — расслабленная стойка, меч опущен вперёд-вниз (цикл 2.8 с).
local RELAX = {
	Root = { 0, -8, 0 },
	Waist = { 0, -6, 0 },
	Neck = { -4, 10, 0 },
	RShoulder = { 8, 0, 8 },
	RElbow = { 20, 0 },
	LShoulder = { 4, 0, -7 },
	LElbow = { 18, 0 },
	LHip = { 8, 0, -3 },
	LKnee = { -10 },
	RHip = { -4, 0, 5 },
	RKnee = { -6 },
}
table.insert(CLIPS, {
	name = "Sword_Idle",
	priority = P.Idle,
	loop = true,
	base = RELAX,
	keys = {
		{ t = 0, name = "Inhale0", blade = { 0.25, -0.35, -0.9 } },
		{
			t = 1.4,
			name = "Exhale",
			blade = { 0.26, -0.38, -0.89 },
			pose = {
				Waist = { -2, -7, 0 },
				Neck = { -6, 11, 0 },
				RShoulder = { 10, 0, 8 },
				LShoulder = { 6, 0, -7 },
				LElbow = { 21, 0 },
				LKnee = { -12 },
				RKnee = { -8 },
			},
		},
		{ t = 2.8, name = "Inhale1", copy = 1 },
	},
})

-- 3. Block_Idle — защита: клинок почти вертикально перед грудью, левая рука рядом (цикл 1.6 с).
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
table.insert(CLIPS, {
	name = "Block_Idle",
	priority = P.Action2,
	loop = true,
	base = BLOCK,
	keys = {
		{ t = 0, name = "Guard0", blade = { -0.5, 0.8, -0.3 } },
		{
			t = 0.8,
			name = "GuardBreath",
			blade = { -0.52, 0.78, -0.32 },
			pose = {
				Waist = { -6, 11, 0 },
				RShoulder = { 52, 30, 30 },
				LShoulder = { 92, -30, -30 },
				LKnee = { -53 },
				RKnee = { -45 },
			},
		},
		{ t = 1.6, name = "Guard1", copy = 1 },
	},
})

-- 1. Sword_Slash2 — обратная диагональ (1.1 с): замах к левому плечу с задержкой → рез вниз-вправо → дожим → возврат.
table.insert(CLIPS, {
	name = "Sword_Slash2",
	priority = P.Action,
	base = IDLE,
	keys = {
		{ t = 0, name = "Ready", blade = IDLE_BLADE, style = E.Cubic, dir = D.Out },
		{
			t = 0.22, name = "WindupLeft", style = E.Cubic, dir = D.InOut,
			pose = { Root = { 0, 12, 0 }, Waist = { 2, 26, 0 }, Neck = { 0, -30, 0 }, LShoulder = { 10, 0, -25 }, LElbow = { 30, 0 }, RHip = { -6, 0, 6 }, LHip = { 14, 0, -4 } },
			hand = { -0.5, 1.9, 0.7 }, blade = { -0.55, 0.8, 0.15 },
		},
		{
			t = 0.34, name = "WindupHold", style = E.Cubic, dir = D.In,
			pose = { Root = { 0, 14, 0 }, Waist = { 3, 30, 0 }, Neck = { 0, -32, 0 }, LShoulder = { 8, 0, -27 }, LElbow = { 30, 0 }, RHip = { -6, 0, 6 }, LHip = { 14, 0, -4 } },
			hand = { -0.6, 1.95, 0.6 }, blade = { -0.6, 0.75, 0.25 },
		},
		{
			t = 0.48, name = "Strike", style = E.Cubic, dir = D.Out,
			pose = { Root = { -6, -15, 0 }, Waist = { -10, -28, 0 }, Neck = { 8, 34, 0 }, LShoulder = { -15, 0, -30 }, LElbow = { 25, 0 }, LHip = { 26, 0, -4 }, LKnee = { -38 }, RHip = { -12, 0, 6 }, RKnee = { -30 } },
			hand = { 1.0, 0.8, 1.6 }, blade = { 0.6, -0.35, -0.72 },
		},
		{
			t = 0.66, name = "FollowThrough", style = E.Cubic, dir = D.InOut,
			pose = { Root = { -6, -18, 0 }, Waist = { -12, -34, 0 }, Neck = { 8, 40, 0 }, LShoulder = { -18, 0, -32 }, LElbow = { 25, 0 }, LHip = { 26, 0, -4 }, LKnee = { -38 }, RHip = { -12, 0, 6 }, RKnee = { -30 } },
			hand = { 1.4, 0.2, 1.3 }, blade = { 0.55, -0.55, -0.62 },
		},
		{
			t = 0.82, name = "Settle", style = E.Cubic, dir = D.InOut,
			pose = { Root = { -5, -20, 0 }, Waist = { -12, -37, 0 }, Neck = { 8, 42, 0 }, LShoulder = { -18, 0, -32 }, LElbow = { 25, 0 }, LHip = { 26, 0, -4 }, LKnee = { -40 }, RHip = { -12, 0, 6 }, RKnee = { -32 } },
			hand = { 1.5, 0.1, 1.2 }, blade = { 0.55, -0.58, -0.6 },
		},
		{ t = 1.10, name = "Return", blade = IDLE_BLADE },
	},
})

-- 2. Sword_Slash3 — финишер: меч над головой → рубящий сверху вниз с выпадом → фиксация.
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
table.insert(CLIPS, {
	name = "Sword_Slash3",
	priority = P.Action,
	base = IDLE,
	keys = {
		{ t = 0, name = "Ready", blade = IDLE_BLADE, style = E.Cubic, dir = D.Out },
		{ t = 0.24, name = "Raise", style = E.Cubic, dir = D.InOut, pose = RAISED, hand = { 0.6, 2.15, 0.35 }, blade = { 0.05, 0.97, 0.2 } },
		{ t = 0.34, name = "Tension", style = E.Cubic, dir = D.In, pose = RAISED, hand = { 0.6, 2.2, 0.25 }, blade = { 0.05, 0.94, 0.33 } },
		{ t = 0.46, name = "Chop", style = E.Linear, dir = D.In, pose = LUNGE, hand = { 0.6, 0.0, 2.85 }, blade = { 0.0, -0.3, -0.95 } },
		{ t = 0.52, name = "Impact", style = E.Cubic, dir = D.Out, pose = LUNGE_HOLD, hand = { 0.55, -0.4, 2.95 }, blade = { 0.0, -0.6, -0.8 } },
		{ t = 0.70, name = "FinishHold", style = E.Cubic, dir = D.InOut, pose = LUNGE_HOLD, hand = { 0.55, -0.4, 2.95 }, blade = { 0.0, -0.6, -0.8 } },
		{ t = 0.95, name = "Return", blade = IDLE_BLADE },
	},
})

-- 3. Dash — наклон, обе руки отведены назад (меч тянется за спиной), группировка в полёте,
-- приземление, клинок возвращается вперёд через верх (BringUp), стойка.
table.insert(CLIPS, {
	name = "Dash",
	priority = P.Action,
	base = IDLE,
	keys = {
		{
			t = 0, name = "Launch", style = E.Cubic, dir = D.Out,
			pose = { Root = { -24, 0, 0 }, Waist = { -10, 0, 0 }, Neck = { 24, 0, 0 }, LShoulder = { -40, 0, -15 }, LElbow = { 10, 0 }, LHip = { 40, 0, -4 }, LKnee = { -70 }, RHip = { -15, 0, 6 }, RKnee = { -60 } },
			handT = { 1.1, -1.1, -0.7 }, blade = { 0.2, 0.15, 0.97 },
		},
		{
			t = 0.12, name = "Tuck", style = E.Cubic, dir = D.InOut, lift = 0.25,
			pose = { Root = { -30, 0, 0 }, Waist = { -12, 0, 0 }, Neck = { 28, 0, 0 }, LShoulder = { -40, 0, -18 }, LElbow = { 10, 0 }, LHip = { 60, 0, -4 }, LKnee = { -100 }, RHip = { 25, 0, 6 }, RKnee = { -95 }, LFoot = -15, RFoot = -20 },
			handT = { 1.1, -1.0, -0.85 }, blade = { 0.2, 0.25, 0.95 },
		},
		{
			t = 0.30, name = "Land", style = E.Cubic, dir = D.InOut,
			pose = { Root = { -16, -4, 0 }, Waist = { -6, -4, 0 }, Neck = { 16, 8, 0 }, LShoulder = { -25, 0, -18 }, LElbow = { 20, 0 }, LHip = { 35, 0, -6 }, LKnee = { -58 }, RHip = { -22, 0, 8 }, RKnee = { -46 } },
			handT = { 1.1, -1.0, -0.6 }, blade = { 0.2, 0.25, 0.95 },
		},
		{
			t = 0.42, name = "BringUp", style = E.Cubic, dir = D.Out,
			pose = { Root = { -8, -8, 0 }, Waist = { -4, -6, 0 }, Neck = { 8, 14, 0 }, LShoulder = { 10, -5, -12 }, LElbow = { 40, 0 }, LHip = { 25, 0, -5 }, LKnee = { -40 }, RHip = { -15, 0, 7 }, RKnee = { -32 } },
			handT = { 1.1, -0.7, 0.2 }, blade = { 0.1, 0.95, 0.25 },
		},
		{ t = 0.55, name = "Recover", blade = IDLE_BLADE },
	},
})

-- 6. Sword_Run — бег с мечом (цикл 0.7 с): правая рука отведена назад, клинок тянется за спиной;
-- корпус наклонён, левая рука в противофазе ногам.
local RUN_BLADE = { 0.25, 0.2, 0.95 }
local RUN = {
	ContactL = {
		Root = { -14, -6, 0 },
		Waist = { -6, 10, 0 },
		Neck = { 14, -4, 0 },
		LShoulder = { -35, 0, -10 },
		LElbow = { 85, 0 },
		LHip = { 40, 0, -2 },
		LKnee = { -20 },
		LFoot = 8,
		RHip = { -30, 0, 2 },
		RKnee = { -55 },
		RFoot = -40,
	},
	PassL = {
		Root = { -14, 0, 0 },
		Waist = { -6, 0, 0 },
		Neck = { 14, 0, 0 },
		LShoulder = { 5, 0, -10 },
		LElbow = { 90, 0 },
		LHip = { 0, 0, -2 },
		LKnee = { -25 },
		LFoot = 0,
		RHip = { 55, 0, 2 },
		RKnee = { -100 },
		RFoot = -10,
	},
	ContactR = {
		Root = { -14, 6, 0 },
		Waist = { -6, -10, 0 },
		Neck = { 14, 4, 0 },
		LShoulder = { 45, 0, -10 },
		LElbow = { 95, 0 },
		RHip = { 40, 0, 2 },
		RKnee = { -20 },
		RFoot = 8,
		LHip = { -30, 0, -2 },
		LKnee = { -55 },
		LFoot = -40,
	},
	PassR = {
		Root = { -14, 0, 0 },
		Waist = { -6, 0, 0 },
		Neck = { 14, 0, 0 },
		LShoulder = { 5, 0, -10 },
		LElbow = { 90, 0 },
		RHip = { 0, 0, 2 },
		RKnee = { -25 },
		RFoot = 0,
		LHip = { 55, 0, -2 },
		LKnee = { -100 },
		LFoot = -10,
	},
}
table.insert(CLIPS, {
	name = "Sword_Run",
	priority = P.Movement,
	loop = true,
	base = {},
	keys = {
		{ t = 0, name = "ContactL", style = E.Linear, pose = RUN.ContactL, handT = { 1.05, -1.2, -0.55 }, blade = RUN_BLADE },
		{ t = 0.175, name = "PassL", style = E.Linear, lift = 0.18, pose = RUN.PassL, handT = { 1.05, -1.15, -0.45 }, blade = RUN_BLADE },
		{ t = 0.35, name = "ContactR", style = E.Linear, pose = RUN.ContactR, handT = { 1.05, -1.2, -0.6 }, blade = RUN_BLADE },
		{ t = 0.525, name = "PassR", style = E.Linear, lift = 0.18, pose = RUN.PassR, handT = { 1.05, -1.15, -0.45 }, blade = RUN_BLADE },
		{ t = 0.70, name = "ContactL_loop", style = E.Linear, copy = 1 },
	},
})

-- Сборка + копии в RBX_ANIMSAVES.Rig для Animation Editor (… → Load).
local saves = ServerStorage:FindFirstChild("RBX_ANIMSAVES") or Instance.new("Model")
saves.Name = "RBX_ANIMSAVES"
saves.Parent = ServerStorage
local rigSaves = saves:FindFirstChild("Rig") or Instance.new("ObjectValue")
rigSaves.Name = "Rig"
if rigSaves:IsA("ObjectValue") then
	rigSaves.Value = workspace:FindFirstChild("Rig")
end
rigSaves.Parent = saves

local report = {}
for _, clip in CLIPS do
	local kfs, text = T.build(clip)
	table.insert(report, text)
	local old = rigSaves:FindFirstChild(clip.name)
	if old then
		old:Destroy()
	end
	kfs:Clone().Parent = rigSaves
	task.wait()
end
local text = table.concat(report, "\n")
print(text)
return text
