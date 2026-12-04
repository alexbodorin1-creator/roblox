--!nonstrict
-- Стойки и блоки по классам оружия — только KeyframeSequence в Workspace.Rig.AnimSaves
-- (для Animation Editor и публикации). Единый стандарт (clip.checks = true в anim_pack_tools):
--   * обе стопы на полу (колени выравниваются автоматически), колени слегка согнуты,
--     ноги не уведены назад, голова над опорой — без завала вперёд/назад;
--   * кисти/предплечья не входят в торс и голову, кисти не у лица, левая не за спиной;
--   * оружие не проходит сквозь голову/шею/торс (с учётом навершия/древка за кистью);
--   * блоки (handsLow): хват на уровне пояса / собранной позиции, защищает клинок/древко.
-- Клипы:
--   Sword_Stance, Block_Idle           — одноручные мечи (реф. 5)
--   Katana_Idle, Katana_Stance, Katana_Block — катана (реф. 7, 2)
--   Rapier_Stance                      — рапира (реф. 4); блок — общий Block_Idle
--   Scythe_Idle, Scythe_Stance, Scythe_Block — коса (реф. 6, 1)
--   Greatsword_Idle, Greatsword_Block  — двуручник (реф. 3)
--
-- Оружие в кисти ставится как в игре: ось клинка = (кисть * Look.Grip).LookVector (T.gripRot),
-- у косы ось — древко. Двуручный хват — ключ twoHand (левая кисть на рукояти/древке).
-- Запуск: ServerStorage.AnimPackTools (studio_scripts/anim_pack_tools.luau) + этот код в Command Bar (Edit).
local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local toolsModule = ServerStorage:FindFirstChild("AnimPackTools", true)
	or ReplicatedStorage:FindFirstChild("AnimPackTools", true)
assert(toolsModule, "нужен ModuleScript AnimPackTools (studio_scripts/anim_pack_tools.luau)")
local T = require(toolsModule:Clone())

local E = Enum.PoseEasingStyle
local D = Enum.PoseEasingDirection
local P = Enum.AnimationPriority

local function yxz(x, y, z)
	return CFrame.fromEulerAnglesYXZ(math.rad(x), math.rad(y), math.rad(z))
end

-- Оружие: модель (запечённый шаблон), масштаб, хват (как Look.Grip в Config/Weapons), длина до острия.
local W = {
	Sword = { model = 93247742541557, scale = 1, grip = yxz(0, 0, 90), reach = 3.0 },
	Katana = { model = 125997430312929, scale = 1, grip = yxz(0, 0, 90), reach = 3.6, back = 1.0 },
	Rapier = { model = 134791020005063, scale = 1, grip = yxz(0, 0, 90), reach = 4.6 },
	Scythe = { model = 131390477271948, scale = 1, grip = yxz(70, 90, 0), reach = 4.2, back = 2.1 },
	Greatsword = { model = 138970261552234, scale = 1.45, grip = yxz(0, 0, 90), reach = 7.2, back = 1.2 },
}

local rig = workspace:FindFirstChild("Rig")
assert(rig and rig:FindFirstChildOfClass("Humanoid"), "нет Workspace.Rig")

-- Оружие на риге: Motor6D "Weapon" RightHand → Grip, как в игре (кисть * Look.Grip * деталь шаблона).
local function attach(weapon)
	local hand = rig.RightHand
	for _, name in { "Greatsword", "Weapon" } do
		local m = rig:FindFirstChild(name)
		if m then
			m:Destroy()
		end
		local j = hand:FindFirstChild(name)
		if j then
			j:Destroy()
		end
	end
	local tpl = ReplicatedStorage.WeaponModels:FindFirstChild(tostring(weapon.model))
	assert(tpl, "нет шаблона " .. weapon.model)
	local model = Instance.new("Model")
	model.Name = "Weapon"
	local handle, handleLocal
	local parts = {}
	for _, src in tpl:GetChildren() do
		if src:IsA("BasePart") then
			local part = src:Clone()
			for _, c in part:GetChildren() do
				if not c:IsA("SurfaceAppearance") then
					c:Destroy()
				end
			end
			part.Size = src.Size * weapon.scale
			local lc = CFrame.new(src.CFrame.Position * weapon.scale) * src.CFrame.Rotation
			part.CFrame = hand.CFrame * weapon.grip * lc
			part.Anchored = false
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.Massless = true
			if part.Name == "Grip" then
				handle, handleLocal = part, lc
			end
			table.insert(parts, part)
		end
	end
	for _, part in parts do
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
	motor.Name = "Weapon"
	motor.Part0 = hand
	motor.Part1 = handle
	motor.C0 = weapon.grip * handleLocal
	motor.Parent = hand
end

-- Дыхание: 3 ключа (0 → half → full), Cubic InOut; второй ключ — кисть чуть ниже, корпус чуть глубже.
local function breathing(clip, period, key, extra)
	local a = table.clone(key)
	a.t, a.name, a.style, a.dir = 0, "Inhale0", E.Cubic, D.InOut
	local b = table.clone(key)
	b.t, b.name, b.style, b.dir = period / 2, "Exhale", E.Cubic, D.InOut
	if b.hand then
		b.hand = { b.hand[1], b.hand[2] - 0.04, b.hand[3] }
	end
	b.pose = extra
	clip.keys = { a, b, { t = period, name = "Inhale1", copy = 1 } }
	clip.checks = true
	return clip
end

local CLIPS = {}
local function add(c)
	table.insert(CLIPS, c)
end

-- Ноги: левая чуть впереди, правая под тазом; опора на обе стопы.
local function stagger(root, waist, neck)
	return { Root = root, Waist = waist, Neck = neck, LHip = { 16, 0, -10 }, LKnee = { -28 }, RHip = { 2, 0, 12 }, RKnee = { -22 } }
end
-- Ноги для блока: симметрично, шире плеч, колени согнуты.
local function wide(root, waist, neck, knee)
	return { Root = root, Waist = waist, Neck = neck, LHip = { -knee * 0.5, 0, -18 }, LKnee = { knee }, RHip = { -knee * 0.5, 0, 18 }, RKnee = { knee } }
end

-- Реф. 5 — одноручный меч: клинок низко вперёд-вправо, левый кулак перед животом.
add(breathing({ name = "Sword_Stance", weapon = W.Sword, priority = P.Idle, loop = true,
	base = stagger({ -2, -15, 0 }, { -2, -6, 0 }, { 0, 20, 0 }) }, 2.0,
	{ hand = { 1.15, -0.3, 1.1 }, blade = { 0.4, -0.35, -0.85 }, lhand = { -0.35, 0.4, 1.25 } },
	{ Waist = { -4, -6, 0 } }))

-- Блок одноручным мечом: хват перед поясом, клинок по диагонали вверх-влево перед корпусом.
add(breathing({ name = "Block_Idle", weapon = W.Sword, priority = P.Action, loop = true, handsLow = true,
	base = wide({ -4, 10, 0 }, { -4, 6, 0 }, { 4, -12, 0 }, -36) }, 1.6,
	{ hand = { 0.5, 0.25, 1.45 }, blade = { -0.62, 0.7, -0.35 }, lhand = { -1.25, -0.35, 0.95 } },
	{ Waist = { -6, 6, 0 } }))

-- Реф. 7 — катана спокойно: левая кисть на бедре, клинок опущен вниз-вперёд-вправо.
add(breathing({ name = "Katana_Idle", weapon = W.Katana, priority = P.Idle, loop = true,
	base = { Root = { 0, -6, 0 }, Waist = { 0, -4, 0 }, Neck = { -2, 10, 0 }, LHip = { 4, 0, -5 }, LKnee = { -10 }, RHip = { 2, 0, 6 }, RKnee = { -10 } } }, 2.6,
	{ hand = { 1.45, -0.45, 0.5 }, blade = { 0.3, -0.55, -0.78 }, lhand = { -1.1, -0.3, 0.25 } },
	{ Waist = { -2, -4, 0 } }))

-- Катана в бою (реф. 2, собранная): хват двумя руками перед поясом, клинок вперёд-вверх по центру.
add(breathing({ name = "Katana_Stance", weapon = W.Katana, priority = P.Idle, loop = true,
	base = stagger({ -3, -18, 0 }, { -3, -6, 0 }, { 2, 22, 0 }) }, 1.8,
	{ hand = { 0.1, 0.35, 1.45 }, blade = { -0.08, 0.82, -0.57 }, twoHand = 0.45, wide = true },
	{ Waist = { -5, -6, 0 } }))

-- Блок катаной: хват двумя руками перед корпусом, клинок по диагонали вверх-вправо — защита клинком.
add(breathing({ name = "Katana_Block", weapon = W.Katana, priority = P.Action, loop = true, handsLow = true,
	base = wide({ -4, 8, 0 }, { -3, 6, 0 }, { 4, -10, 0 }, -36) }, 1.4,
	{ hand = { 0.15, 0.2, 1.5 }, blade = { 0.72, 0.62, -0.3 }, twoHand = 0.55 },
	{ Waist = { -5, 6, 0 } }))

-- Реф. 4 — рапира: корпус боком (правое плечо вперёд), рука вытянута, клинок горизонтально вперёд,
-- левая рука опущена вдоль бока.
add(breathing({ name = "Rapier_Stance", weapon = W.Rapier, priority = P.Idle, loop = true,
	base = { Root = { 0, 30, 0 }, Waist = { 0, 12, 0 }, Neck = { 0, -42, 0 }, RHip = { 18, 0, 8 }, RKnee = { -24 }, LHip = { 4, 0, -12 }, LKnee = { -18 } } }, 2.2,
	{ hand = { 0.2, 0.9, 1.95 }, blade = { 0, 0.03, -1 }, lhand = { -1.05, -0.55, -0.85 } },
	{ Waist = { -2, 12, 0 } }))

-- Реф. 6 — коса на плече: кисть перед правым плечом (не у подбородка), древко уходит вверх-назад
-- над правым плечом (мимо головы), левая кисть на бедре.
add(breathing({ name = "Scythe_Idle", weapon = W.Scythe, priority = P.Idle, loop = true,
	base = { Root = { 0, -8, 0 }, Waist = { 0, -4, 0 }, Neck = { -2, 8, 0 }, LHip = { 4, 0, -6 }, LKnee = { -10 }, RHip = { 2, 0, 7 }, RKnee = { -10 } } }, 2.6,
	{ hand = { 1.05, 0.65, 0.5 }, blade = { 0.35, 0.6, 0.72 }, lhand = { -1.1, -0.3, 0.25 } },
	{ Waist = { -2, -4, 0 } }))

-- Реф. 1 — коса в бою: древко двумя руками по диагонали, хват на уровне пояса/груди, лезвие вверху справа.
add(breathing({ name = "Scythe_Stance", weapon = W.Scythe, priority = P.Idle, loop = true,
	base = stagger({ -3, -14, 0 }, { -3, -6, 0 }, { 2, 18, 0 }) }, 2.0,
	{ hand = { 0.7, 0.45, 1.5 }, blade = { 0.45, 0.8, -0.4 }, twoHand = 1.0 },
	{ Waist = { -5, -6, 0 } }))

-- Блок косой: древко вертикально перед корпусом (низ вниз, лезвие вверх), хват у пояса,
-- корпус слегка откинут назад, опора на обе ноги.
add(breathing({ name = "Scythe_Block", weapon = W.Scythe, priority = P.Action, loop = true, handsLow = true,
	base = wide({ 2, 0, 0 }, { 2, 0, 0 }, { -2, 0, 0 }, -30) }, 1.4,
	{ hand = { -0.1, 0.3, 1.3 }, blade = { 0.1, 0.96, -0.25 }, twoHand = 0.8 },
	{ Waist = { 1, 0, 0 } }))

-- Двуручник: средняя стойка, хват двумя руками перед поясом, клинок вперёд-вверх.
add(breathing({ name = "Greatsword_Idle", weapon = W.Greatsword, priority = P.Idle, loop = true,
	base = stagger({ -3, -12, 0 }, { -3, -6, 0 }, { 2, 16, 0 }) }, 1.8,
	{ hand = { 0.25, 0.3, 1.4 }, blade = { -0.08, 0.72, -0.69 }, twoHand = 0.7 },
	{ Waist = { -5, -6, 0 } }))

-- Реф. 3 — блок двуручником: глубокий широкий присед, обе кисти внизу по центру, клинок вверх-вправо.
add(breathing({ name = "Greatsword_Block", weapon = W.Greatsword, priority = P.Action, loop = true, handsLow = true,
	base = wide({ 0, 0, 0 }, { -3, 4, 0 }, { 4, -6, 0 }, -52) }, 1.2,
	{ hand = { 0.15, 0.05, 1.35 }, blade = { 0.45, 0.85, -0.28 }, twoHand = 0.6 },
	{ Waist = { -5, 4, 0 } }))

---------------------------------------------------------------------------
local animSaves = rig:FindFirstChild("AnimSaves")
if not animSaves then
	animSaves = Instance.new("ObjectValue")
	animSaves.Name = "AnimSaves"
	animSaves.Parent = rig
end

local only = _G.StancePackOnly -- имя одного клипа для быстрой пересборки (или nil — все)
local report = {}
for _, clip in CLIPS do
	if only and clip.name ~= only then
		continue
	end
	T.gripRot = clip.weapon.grip
	T.bladeReach = clip.weapon.reach
	T.gripBack = clip.weapon.back or 0.8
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
T.gripRot = CFrame.identity
-- На риге остаётся оружие последнего собранного клипа; _G.StanceAttach = "Scythe" и т.п. — другое.
local last = only and nil
for _, clip in CLIPS do
	if not only or clip.name == only then
		last = clip.weapon
	end
end
attach(W[_G.StanceAttach or ""] or last or W.Sword)
local text = table.concat(report, "\n")
print(text)
return text
