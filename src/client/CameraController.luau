--!nonstrict

-- Камера поверх штатной (RenderPriority.Camera + 1):
--  * кастомный Shift-Lock (LeftAlt): курсор в центре, камера «через правое плечо»,
--    персонаж плавно разворачивается по взгляду камеры;
--  * FOV: 70 → 78 при спринте (сглаженно) + кратковременные «толчки» FOV;
--  * тряска камеры (попадания, блок, парирование).
--  * курсор: Tab — освободить/вернуть (в режиме Shift-Lock), а пока открыт GUI с тегом
--    "ReleaseCursor" (магазин, сумка, админ-панель) или меню Roblox — курсор свободен автоматически;
--  * камера всегда свободная: CameraType возвращается в Custom, CameraSubject — свой Humanoid.
-- Стандартный Shift-Lock Roblox отключён (EnableMouseLockOption = false).

local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Anim =
	require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("AnimationsConfig"))

local player = Players.LocalPlayer
local Cam = Anim.Camera

local CameraController = {}

local CombatClient
local shiftLock = false
local cursorFree = false -- Tab: курсор освобождён вручную
local mouseLocked = false -- сейчас курсор зафиксирован в центре нами
CameraController.ReleaseTag = "ReleaseCursor"
local offsetBlend = 0 -- 0..1, насколько применено смещение через плечо
local currentFov = Cam.BaseFov
local fovKick = 0
local shakeIntensity = 0

local function smooth(rate: number, dt: number): number
	return 1 - math.exp(-rate * dt)
end

local function getHumanoid(): (Humanoid?, BasePart?)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if humanoid and root and humanoid.Health > 0 then
		return humanoid, root
	end
	return nil, nil
end

function CameraController.isShiftLock(): boolean
	return shiftLock
end

function CameraController.setShiftLock(enabled: boolean)
	shiftLock = enabled
	local humanoid = getHumanoid()
	if humanoid then
		humanoid.AutoRotate = not enabled
	end
	if not enabled then
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		mouseLocked = false
		cursorFree = false
	end
end

function CameraController.toggleShiftLock()
	cursorFree = false
	CameraController.setShiftLock(not shiftLock)
end

-- Курсор свободен: вручную (Tab), меню Roblox или видимое окно с тегом ReleaseCursor.
local function guiVisible(g: Instance): boolean
	local node = g
	while node do
		if node:IsA("GuiObject") and not node.Visible then
			return false
		elseif node:IsA("LayerCollector") then
			return node.Enabled
		end
		node = node.Parent
	end
	return false
end

function CameraController.isCursorReleased(): boolean
	if cursorFree or GuiService.MenuIsOpen then
		return true
	end
	for _, g in CollectionService:GetTagged(CameraController.ReleaseTag) do
		if g:IsDescendantOf(player) and guiVisible(g) then
			return true
		end
	end
	return false
end

function CameraController.setCursorFree(free: boolean)
	cursorFree = free
end

function CameraController.toggleCursorFree()
	if shiftLock then
		cursorFree = not cursorFree
	end
end

function CameraController.shake(amount: number)
	shakeIntensity = math.max(shakeIntensity, amount)
end

-- Кратковременный толчок FOV (+ расширение, − сужение).
function CameraController.punch(deltaFov: number)
	fovKick = deltaFov
end

local function yawOf(v: Vector3): number
	return math.atan2(-v.X, -v.Z)
end

local function update(dt: number)
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local humanoid, root = getHumanoid()

	-- Камера всегда свободная: никакой скрипт/эффект не должен оставить её Scriptable/Fixed.
	if camera.CameraType ~= Enum.CameraType.Custom and not camera:GetAttribute("ScriptedCamera") then
		camera.CameraType = Enum.CameraType.Custom
	end
	if humanoid and camera.CameraSubject ~= humanoid and not camera:GetAttribute("ScriptedCamera") then
		camera.CameraSubject = humanoid
	end

	-- FOV: спринт + толчок.
	local sprinting = CombatClient and CombatClient.isSprinting() or false
	local targetFov = if sprinting then Cam.SprintFov else Cam.BaseFov
	currentFov += (targetFov - currentFov) * smooth(Cam.FovSpeed, dt)
	fovKick += (0 - fovKick) * smooth(10, dt)
	camera.FieldOfView = currentFov + fovKick

	-- Shift-Lock (камера за мышью). Пока курсор освобождён — обычное управление, персонаж не крутится.
	local released = shiftLock and CameraController.isCursorReleased()
	if shiftLock and humanoid and released then
		if mouseLocked then
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
			mouseLocked = false
		end
		UserInputService.MouseIconEnabled = true
		humanoid.AutoRotate = true
	elseif shiftLock and humanoid then
		if not UserInputService:GetFocusedTextBox() then
			UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
			mouseLocked = true
		end
		humanoid.AutoRotate = false

		-- Плавный поворот персонажа за камерой (только рысканье).
		local look = camera.CFrame.LookVector
		if Vector3.new(look.X, 0, look.Z).Magnitude > 1e-3 then
			local current = yawOf(root.CFrame.LookVector)
			local target = yawOf(look)
			local diff = (target - current + math.pi) % (2 * math.pi) - math.pi
			local yaw = current + diff * smooth(Cam.ShiftLockTurnSpeed, dt)
			root.CFrame = CFrame.new(root.Position) * CFrame.Angles(0, yaw, 0)
		end
	end

	-- Смещение «через плечо» въезжает и выезжает плавно.
	if not shiftLock and mouseLocked then
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		mouseLocked = false
	end
	local targetBlend = if shiftLock and humanoid and not released then 1 else 0
	offsetBlend += (targetBlend - offsetBlend) * smooth(Cam.ShiftLockBlend, dt)
	if offsetBlend > 0.001 then
		camera.CFrame *= CFrame.new(Cam.ShiftLockOffset * offsetBlend)
	end

	-- Тряска.
	if shakeIntensity > 0.001 then
		local a = shakeIntensity
		camera.CFrame *= CFrame.Angles(
			math.rad((math.random() - 0.5) * a * 4),
			math.rad((math.random() - 0.5) * a * 4),
			0
		)
		shakeIntensity = math.max(shakeIntensity - dt * Cam.ShakeDecay, 0)
	else
		shakeIntensity = 0
	end
end

function CameraController.init(combatClient)
	CombatClient = combatClient
	currentFov = Cam.BaseFov

	player.CharacterAdded:Connect(function(character)
		-- Новый Humanoid по умолчанию AutoRotate = true; восстанавливаем режим.
		local humanoid = character:WaitForChild("Humanoid", 10)
		if humanoid and shiftLock then
			humanoid.AutoRotate = false
		end
	end)

	RunService:BindToRenderStep("CombatCamera", Enum.RenderPriority.Camera.Value + 1, update)
end

return CameraController
