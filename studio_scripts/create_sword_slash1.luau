--!strict
-- Пересоздаёт ServerStorage.GeneratedAnimations.Sword_Slash1 (KeyframeSequence, R15).
-- Запуск: Studio → Command Bar (или execute_luau через Roblox Studio MCP), режим Edit.
-- Не синхронизируется Rojo: это инструмент для Studio, а не часть игры.
--
-- Оси Pose.CFrame = оси Attachment0 сустава (у R15 совпадают с осями части):
--   X — вправо от персонажа, Y — вверх, Z — назад (вперёд = −Z).
-- R(x, y, z) = Rz * Ry * Rx (сначала X).

local ServerStorage = game:GetService("ServerStorage")

local folder = ServerStorage:FindFirstChild("GeneratedAnimations") or Instance.new("Folder")
folder.Name = "GeneratedAnimations"
folder.Parent = ServerStorage
local old = folder:FindFirstChild("Sword_Slash1")
if old then
	old:Destroy()
end

local rad = math.rad
local function R(x: number, y: number, z: number): CFrame
	return CFrame.Angles(0, 0, rad(z)) * CFrame.Angles(0, rad(y), 0) * CFrame.Angles(rad(x), 0, 0)
end
-- Локоть: сгиб (X+) и скрут предплечья (Y).
local function elbow(flex: number, twist: number): CFrame
	return CFrame.Angles(rad(flex), 0, 0) * CFrame.Angles(0, rad(twist), 0)
end
-- Запястье: X — кивок кисти, Z — отклонение в сторону.
local function wrist(x: number, z: number): CFrame
	return CFrame.Angles(0, 0, rad(z)) * CFrame.Angles(rad(x), 0, 0)
end

local STANCE = {
	LowerTorso = R(0, -12, 0),
	UpperTorso = R(3, -22, 0),
	Head = R(0, 30, 0),
	RightUpperArm = R(70, 0, 12),
	RightLowerArm = elbow(115, -54),
	RightHand = wrist(-55, 15),
}

-- Easing у ключа действует на переход к СЛЕДУЮЩЕМУ ключу.
local KEYS = {
	{ t = 0.00, name = "Stance", style = Enum.PoseEasingStyle.Cubic, dir = Enum.PoseEasingDirection.In, poses = STANCE },
	{
		t = 0.20,
		name = "Overhead",
		style = Enum.PoseEasingStyle.Linear,
		dir = Enum.PoseEasingDirection.In,
		poses = {
			LowerTorso = R(0, 0, 0),
			UpperTorso = R(0, 5, 0),
			Head = R(0, -5, 0),
			RightUpperArm = R(150, 0, 6),
			RightLowerArm = elbow(45, -117),
			RightHand = wrist(-55, 15),
		},
	},
	{
		t = 0.30,
		name = "Strike",
		style = Enum.PoseEasingStyle.Cubic,
		dir = Enum.PoseEasingDirection.Out,
		poses = {
			LowerTorso = R(0, 15, 0),
			UpperTorso = R(-8, 30, 0),
			Head = R(5, -40, 0),
			RightUpperArm = R(80, 40, 0),
			RightLowerArm = elbow(15, -135),
			RightHand = wrist(-45, -20),
		},
	},
	{
		t = 0.50,
		name = "FollowThrough",
		style = Enum.PoseEasingStyle.Cubic,
		dir = Enum.PoseEasingDirection.InOut,
		poses = {
			LowerTorso = R(0, 16, 0),
			UpperTorso = R(-10, 34, 0),
			Head = R(5, -44, 0),
			RightUpperArm = R(60, 46, 0),
			RightLowerArm = elbow(20, -132),
			RightHand = wrist(-45, -20),
		},
	},
	{ t = 0.85, name = "Return", style = Enum.PoseEasingStyle.Linear, dir = Enum.PoseEasingDirection.In, poses = STANCE },
}

local kfs = Instance.new("KeyframeSequence")
kfs.Name = "Sword_Slash1"
kfs.Priority = Enum.AnimationPriority.Action
kfs.Loop = false

for _, k in KEYS do
	local kf = Instance.new("Keyframe")
	kf.Name = k.name
	kf.Time = k.t
	local function pose(name: string, parent: Instance): Pose
		local p = Instance.new("Pose")
		p.Name = name
		local cf = (k.poses :: any)[name]
		p.CFrame = cf or CFrame.identity
		p.Weight = if cf then 1 else 0
		p.EasingStyle = k.style
		p.EasingDirection = k.dir
		p.Parent = parent
		return p
	end
	local hrp = pose("HumanoidRootPart", kf)
	local lt = pose("LowerTorso", hrp)
	local ut = pose("UpperTorso", lt)
	pose("Head", ut)
	local ua = pose("RightUpperArm", ut)
	local la = pose("RightLowerArm", ua)
	pose("RightHand", la)
	kf.Parent = kfs
end

-- Маркеры (Animation Events): окно удара и окно комбо. KeyframeMarker живёт в Keyframe с этим временем;
-- если ключа нет — отдельный Keyframe без поз.
local MARKERS = { { "HitStart", 0.20 }, { "HitEnd", 0.45 }, { "ComboWindow", 0.45 } }
for _, m in MARKERS do
	local target: Keyframe? = nil
	for _, kf in kfs:GetKeyframes() do
		if math.abs((kf :: Keyframe).Time - m[2] :: number) < 1e-3 then
			target = kf :: Keyframe
		end
	end
	if not target then
		local kf = Instance.new("Keyframe")
		kf.Name = "Event_" .. (m[1] :: string)
		kf.Time = m[2] :: number
		kf.Parent = kfs
		target = kf
	end
	local mk = Instance.new("KeyframeMarker")
	mk.Name = m[1] :: string
	mk.Parent = target
end

kfs.Parent = folder

-- Копия для Animation Editor: ServerStorage.RBX_ANIMSAVES.Rig (… → Load).
local saves = ServerStorage:FindFirstChild("RBX_ANIMSAVES") or Instance.new("Model")
saves.Name = "RBX_ANIMSAVES"
saves.Parent = ServerStorage
local rigSaves = saves:FindFirstChild("Rig") or Instance.new("ObjectValue")
rigSaves.Name = "Rig"
if rigSaves:IsA("ObjectValue") then
	rigSaves.Value = workspace:FindFirstChild("Rig")
end
rigSaves.Parent = saves
local oldSave = rigSaves:FindFirstChild("Sword_Slash1")
if oldSave then
	oldSave:Destroy()
end
kfs:Clone().Parent = rigSaves

print("Sword_Slash1 создан:", kfs:GetFullName())
return kfs -- чтобы файл можно было и require'ить как ModuleScript
