--!nonstrict
-- Пак анимаций двуручного меча (Greatsword) для R15-рига Workspace.Rig — только KeyframeSequence.
-- Greatsword_Idle, Greatsword_WalkRun, Greatsword_Block, Greatsword_Attack1/2/3.
--
-- Хват обеими руками: правая кисть ставится по точке hand и направлению клинка blade (как в остальных
-- паках), левая — генератором (ключ twoHand): на рукоять в TWO_HAND стад от правой кисти к навершию,
-- кисть повёрнута вдоль клинка. В отчёте у каждого ключа «левая→рукоять» — зазор в стадах.
--
-- К правой кисти рига крепится модель двуручника через Motor6D "Greatsword" (RightHand → Grip),
-- чтобы в Animation Editor меч двигался вместе с кистью. Сустав меча в клипах не анимируется.
--
-- Запуск в Studio (режим Edit):
--   1. ModuleScript "AnimPackTools" с кодом studio_scripts/anim_pack_tools.luau в ServerStorage.
--   2. Код этого файла — в Command Bar.
-- Результат: Workspace.Rig.AnimSaves.<имя> (+ копии в ServerStorage.RBX_ANIMSAVES.Rig и
-- ServerStorage.GeneratedAnimations). В Output — отчёт по ключам.
--
-- PoseEasingStyle в Studio: Linear, Constant, Elastic, Cubic, Bounce, CubicV2 — Sine/Quart нет,
-- поэтому «Sine InOut» = Cubic InOut, «Quart In» = Cubic In.

local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local toolsModule = ServerStorage:FindFirstChild("AnimPackTools", true)
	or ReplicatedStorage:FindFirstChild("AnimPackTools", true)
assert(toolsModule, "нужен ModuleScript AnimPackTools (studio_scripts/anim_pack_tools.luau)")
local T = require(toolsModule:Clone())

local E = Enum.PoseEasingStyle
local D = Enum.PoseEasingDirection
local P = Enum.AnimationPriority

local MODEL_ID = 138970261552234 -- Двуручник Бездны (запечён в ReplicatedStorage.WeaponModels)
local SCALE = 1.45 -- как Look.Scale в Config/Weapons
local GRIP_SHIFT = 0.35 -- правая кисть у гарды: центр рукояти смещён к навершию
local TWO_HAND = 0.75 -- от правой кисти до левой вдоль рукояти
T.bladeReach = 7.2 -- длина от кисти до острия (проверка «остриё в земле»)

local rig = workspace:FindFirstChild("Rig")
assert(rig and rig:FindFirstChildOfClass("Humanoid"), "нет Workspace.Rig")
assert(rig.Humanoid.RigType == Enum.HumanoidRigType.R15, "пак рассчитан на R15")

---------------------------------------------------------------------------
-- Меч на риге (Motor6D к правой кисти)
---------------------------------------------------------------------------
local function attachSword()
	local hand = rig.RightHand
	local old = rig:FindFirstChild("Greatsword")
	if old then
		old:Destroy()
	end
	local oldMotor = hand:FindFirstChild("Greatsword")
	if oldMotor then
		oldMotor:Destroy()
	end
	local base = CFrame.new(0, -0.15, GRIP_SHIFT)
	local model = Instance.new("Model")
	model.Name = "Greatsword"
	local folder = ReplicatedStorage:FindFirstChild("WeaponModels")
	local tpl = folder and folder:FindFirstChild(tostring(MODEL_ID))
	local handle, handleLocal
	local parts = {}
	if tpl then
		for _, src in tpl:GetChildren() do
			if src:IsA("BasePart") then
				local part = src:Clone()
				for _, c in part:GetChildren() do
					if not c:IsA("SurfaceAppearance") then
						c:Destroy()
					end
				end
				part.Size = src.Size * SCALE
				local lc = CFrame.new(src.CFrame.Position * SCALE) * src.CFrame.Rotation
				part.CFrame = hand.CFrame * base * lc
				if part.Name == "Grip" then
					handle, handleLocal = part, lc
				end
				table.insert(parts, part)
			end
		end
	end
	if not handle then
		-- Шаблона нет: простой меч из Part той же длины.
		handle = Instance.new("Part")
		handle.Name = "Grip"
		handle.Size = Vector3.new(0.25, 0.25, 1.5)
		handle.Color = Color3.fromRGB(60, 45, 35)
		handleLocal = CFrame.identity
		handle.CFrame = hand.CFrame * base
		local blade = Instance.new("Part")
		blade.Name = "Blade"
		blade.Size = Vector3.new(0.2, 0.55, 6.3)
		blade.Color = Color3.fromRGB(200, 205, 215)
		blade.Material = Enum.Material.Metal
		blade.CFrame = handle.CFrame * CFrame.new(0, 0, -3.9)
		table.insert(parts, handle)
		table.insert(parts, blade)
	end
	for _, part in parts do
		part.Anchored = false
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Massless = true
		part.Parent = model
		if part ~= handle then
			local w = Instance.new("WeldConstraint")
			w.Part0, w.Part1 = handle, part
			w.Parent = part
		end
	end
	model.PrimaryPart = handle
	model.Parent = rig
	local motor = Instance.new("Motor6D")
	motor.Name = "Greatsword"
	motor.Part0 = hand
	motor.Part1 = handle
	motor.C0 = base * handleLocal
	motor.C1 = CFrame.identity
	motor.Parent = hand
	return model
end
attachSword()

---------------------------------------------------------------------------
-- Позы
---------------------------------------------------------------------------
-- hand = {вправо, вверх, вперёд} от центра HumanoidRootPart; blade = направление клинка в осях HRP
-- (X вправо, Y вверх, Z назад: −Z = вперёд). twoHand — левая кисть на рукояти.

-- Широкая пафосная стойка: корпус чуть развёрнут, меч обеими руками перед грудью остриём вверх.
local STANCE = {
	Root = { -2, -14, 0 },
	Waist = { -3, -8, 0 },
	Neck = { 2, 20, 0 },
	LHip = { 22, 0, -9 },
	LKnee = { -32 },
	RHip = { -12, 0, 11 },
	RKnee = { -24 },
}
local STANCE_HAND = { 0.2, 0.7, 1.05 }
local STANCE_BLADE = { -0.25, 0.85, -0.45 }

local CLIPS = {}

-- Greatsword_Idle перенесён в studio_scripts/create_stance_pack.luau (единый стандарт стоек и блоков).
-- STANCE_HAND / STANCE_BLADE выше — стартовая поза ударов (ключ Ready).

-- Greatsword_WalkRun: шаг/бег, меч обеими руками по диагонали перед корпусом (цикл 0.8 с).
local CARRY_HAND = { 0.05, 0.55, 1.0 }
local CARRY_BLADE = { 0.5, 0.75, -0.42 } -- остриё вверх-вправо: рукоять и левая кисть внизу-слева
local WALK = {
	ContactL = { Root = { -9, -5, 0 }, Waist = { -4, 4, 0 }, Neck = { 9, 0, 0 }, LHip = { 35, 0, -3 }, LKnee = { -18 }, LFoot = 8, RHip = { -26, 0, 3 }, RKnee = { -45 }, RFoot = -30 },
	PassL = { Root = { -9, 0, 0 }, Waist = { -4, 0, 0 }, Neck = { 9, 0, 0 }, LHip = { 0, 0, -3 }, LKnee = { -22 }, LFoot = 0, RHip = { 45, 0, 3 }, RKnee = { -85 }, RFoot = -10 },
	ContactR = { Root = { -9, 5, 0 }, Waist = { -4, -4, 0 }, Neck = { 9, 0, 0 }, RHip = { 35, 0, 3 }, RKnee = { -18 }, RFoot = 8, LHip = { -26, 0, -3 }, LKnee = { -45 }, LFoot = -30 },
	PassR = { Root = { -9, 0, 0 }, Waist = { -4, 0, 0 }, Neck = { 9, 0, 0 }, RHip = { 0, 0, 3 }, RKnee = { -22 }, RFoot = 0, LHip = { 45, 0, -3 }, LKnee = { -85 }, LFoot = -10 },
}
table.insert(CLIPS, {
	name = "Greatsword_WalkRun",
	priority = P.Movement,
	loop = true,
	base = {},
	keys = {
		{ t = 0, name = "ContactL", style = E.Linear, pose = WALK.ContactL, hand = { 0.03, 0.53, 1.0 }, blade = CARRY_BLADE, twoHand = TWO_HAND },
		{ t = 0.2, name = "PassL", style = E.Linear, lift = 0.14, pose = WALK.PassL, hand = { 0.05, 0.61, 1.0 }, blade = CARRY_BLADE, twoHand = TWO_HAND },
		{ t = 0.4, name = "ContactR", style = E.Linear, pose = WALK.ContactR, hand = { 0.07, 0.53, 1.0 }, blade = CARRY_BLADE, twoHand = TWO_HAND },
		{ t = 0.6, name = "PassR", style = E.Linear, lift = 0.14, pose = WALK.PassR, hand = CARRY_HAND, blade = CARRY_BLADE, twoHand = TWO_HAND },
		{ t = 0.8, name = "ContactL_loop", copy = 1 },
	},
})

-- Greatsword_Block перенесён в studio_scripts/create_stance_pack.luau (единый стандарт стоек и блоков).

-- Greatsword_Attack1: широкий удар слева направо.
-- Замах (Cubic Out) → удар («Quart In» = Cubic In) → проводка → возврат (Cubic InOut).
table.insert(CLIPS, {
	name = "Greatsword_Attack1",
	priority = P.Action,
	base = STANCE,
	markers = { { "HitStart", 0.32 }, { "HitEnd", 0.56 }, { "ComboWindow", 0.56 } },
	keys = {
		{ t = 0, name = "Ready", style = E.Cubic, dir = D.Out, hand = STANCE_HAND, blade = STANCE_BLADE, twoHand = TWO_HAND },
		{
			t = 0.30, name = "WindupLeft", style = E.Cubic, dir = D.In, twoHand = TWO_HAND,
			pose = { Root = { 0, 22, 0 }, Waist = { 2, 28, 0 }, Neck = { 0, -40, 0 }, LHip = { 18, 0, -6 }, LKnee = { -30 }, RHip = { -8, 0, 8 }, RKnee = { -26 } },
			hand = { -0.45, 1.2, 0.55 }, blade = { -0.5, 0.55, 0.67 },
		},
		{
			t = 0.42, name = "Strike", style = E.Cubic, dir = D.Out, twoHand = TWO_HAND,
			pose = { Root = { -5, -4, 0 }, Waist = { -8, -6, 0 }, Neck = { 6, 10, 0 }, LHip = { 30, 0, -6 }, LKnee = { -42 }, RHip = { -14, 0, 8 }, RKnee = { -30 } },
			hand = { 0.2, 0.75, 1.5 }, blade = { 0.2, 0.05, -0.98 },
		},
		{
			t = 0.56, name = "FollowThrough", style = E.Cubic, dir = D.InOut, twoHand = TWO_HAND,
			pose = { Root = { -6, -28, 0 }, Waist = { -8, -30, 0 }, Neck = { 6, 45, 0 }, LHip = { 30, 0, -6 }, LKnee = { -42 }, RHip = { -14, 0, 8 }, RKnee = { -32 } },
			hand = { 0.9, 0.6, 1.0 }, blade = { 0.9, -0.1, 0.4 },
		},
		{
			t = 0.74, name = "Settle", style = E.Cubic, dir = D.InOut, twoHand = TWO_HAND,
			pose = { Root = { -5, -30, 0 }, Waist = { -8, -32, 0 }, Neck = { 6, 47, 0 }, LHip = { 30, 0, -6 }, LKnee = { -44 }, RHip = { -14, 0, 8 }, RKnee = { -33 } },
			hand = { 0.95, 0.5, 0.95 }, blade = { 0.88, -0.15, 0.45 },
		},
		{ t = 1.05, name = "Return", copy = 1 },
	},
})

-- Greatsword_Attack2: обратный диагональный удар снизу-справа вверх-влево.
table.insert(CLIPS, {
	name = "Greatsword_Attack2",
	priority = P.Action,
	base = STANCE,
	markers = { { "HitStart", 0.30 }, { "HitEnd", 0.56 }, { "ComboWindow", 0.56 } },
	keys = {
		{ t = 0, name = "Ready", style = E.Cubic, dir = D.Out, hand = STANCE_HAND, blade = STANCE_BLADE, twoHand = TWO_HAND },
		{
			t = 0.28, name = "WindupLow", style = E.Cubic, dir = D.In, twoHand = TWO_HAND,
			pose = { Root = { -4, -24, 0 }, Waist = { -8, -26, 0 }, Neck = { 6, 38, 0 }, LHip = { 26, 0, -6 }, LKnee = { -44 }, RHip = { -8, 0, 8 }, RKnee = { -40 } },
			hand = { 0.9, 0.1, 0.6 }, blade = { 0.55, -0.2, 0.8 },
		},
		{
			t = 0.42, name = "Strike", style = E.Cubic, dir = D.Out, twoHand = TWO_HAND,
			pose = { Root = { -3, 0, 0 }, Waist = { -2, 4, 0 }, Neck = { 2, -2, 0 }, LHip = { 28, 0, -6 }, LKnee = { -38 }, RHip = { -12, 0, 8 }, RKnee = { -30 } },
			hand = { 0.1, 0.9, 1.5 }, blade = { -0.3, 0.55, -0.78 },
		},
		{
			t = 0.56, name = "FollowHigh", style = E.Cubic, dir = D.InOut, twoHand = TWO_HAND,
			pose = { Root = { 0, 24, 0 }, Waist = { 4, 28, 0 }, Neck = { -6, -36, 0 }, LHip = { 22, 0, -6 }, LKnee = { -30 }, RHip = { -10, 0, 8 }, RKnee = { -26 } },
			hand = { -0.4, 1.6, 0.85 }, blade = { -0.55, 0.75, 0.35 },
		},
		{
			t = 0.76, name = "Settle", style = E.Cubic, dir = D.InOut, twoHand = TWO_HAND,
			pose = { Root = { 0, 26, 0 }, Waist = { 4, 30, 0 }, Neck = { -6, -38, 0 }, LHip = { 22, 0, -6 }, LKnee = { -32 }, RHip = { -10, 0, 8 }, RKnee = { -27 } },
			hand = { -0.45, 1.55, 0.8 }, blade = { -0.58, 0.72, 0.38 },
		},
		{ t = 1.05, name = "Return", copy = 1 },
	},
})

-- Greatsword_Attack3: финишер — меч над головой → рубящий сверху вниз с выпадом → фиксация.
local RAISED = {
	Root = { 4, -5, 0 },
	Waist = { 10, -5, 0 },
	Neck = { -10, 8, 0 },
	LHip = { 14, 0, -5 },
	LKnee = { -18 },
	RHip = { -8, 0, 7 },
	RKnee = { -16 },
}
local LUNGE = {
	Root = { -18, 0, 0 },
	RootPos = { 0, 0, -0.7 },
	Waist = { -16, 0, 0 },
	Neck = { 18, 0, 0 },
	LHip = { 60, 0, -6 },
	LKnee = { -78 },
	RHip = { -28, 0, 8 },
	RKnee = { -40 },
	RFoot = -25,
}
local LUNGE_HOLD = table.clone(LUNGE)
LUNGE_HOLD.Root = { -20, 0, 0 }
LUNGE_HOLD.Waist = { -19, 0, 0 }
LUNGE_HOLD.RootPos = { 0, 0, -0.75 }
table.insert(CLIPS, {
	name = "Greatsword_Attack3",
	priority = P.Action2,
	base = STANCE,
	-- финишер: после него комбо начинается заново, ComboWindow — в конце фиксации
	markers = { { "HitStart", 0.48 }, { "HitEnd", 0.68 }, { "ComboWindow", 0.95 } },
	keys = {
		{ t = 0, name = "Ready", style = E.Cubic, dir = D.Out, hand = STANCE_HAND, blade = STANCE_BLADE, twoHand = TWO_HAND },
		{ t = 0.34, name = "Raise", style = E.Cubic, dir = D.InOut, pose = RAISED, hand = { 0.15, 1.85, 0.35 }, blade = { 0.0, 0.55, 0.83 }, twoHand = TWO_HAND },
		{ t = 0.46, name = "Tension", style = E.Cubic, dir = D.In, pose = RAISED, hand = { 0.15, 1.9, 0.25 }, blade = { 0.0, 0.4, 0.92 }, twoHand = TWO_HAND },
		{ t = 0.58, name = "Chop", style = E.Cubic, dir = D.Out, pose = LUNGE, handT = { 0.1, -0.25, 1.35 }, blade = { 0.0, -0.12, -0.99 }, twoHand = TWO_HAND },
		{ t = 0.66, name = "Impact", style = E.Cubic, dir = D.InOut, pose = LUNGE_HOLD, handT = { 0.08, -0.45, 1.35 }, blade = { 0.0, -0.22, -0.97 }, twoHand = TWO_HAND },
		{ t = 0.95, name = "FinishHold", style = E.Cubic, dir = D.InOut, pose = LUNGE_HOLD, handT = { 0.08, -0.45, 1.35 }, blade = { 0.0, -0.22, -0.97 }, twoHand = TWO_HAND },
		{ t = 1.30, name = "Return", copy = 1 },
	},
})

---------------------------------------------------------------------------
-- Сборка → Rig.AnimSaves (+ RBX_ANIMSAVES.Rig для Animation Editor → Load)
---------------------------------------------------------------------------
local animSaves = rig:FindFirstChild("AnimSaves")
if not animSaves then
	animSaves = Instance.new("ObjectValue")
	animSaves.Name = "AnimSaves"
	animSaves.Parent = rig
end

local report = {}
for _, clip in CLIPS do
	local kfs, text = T.build(clip)
	table.insert(report, text)
	local old = animSaves:FindFirstChild(clip.name)
	if old then
		old:Destroy()
	end
	kfs:Clone().Parent = animSaves
	T.saveForEditor(kfs)
	task.wait()
end
local text = table.concat(report, "\n")
print(text)
return text
