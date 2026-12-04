--!nonstrict

-- Привязка ввода к боевым действиям через ContextActionService:
-- ПК (ЛКМ / ПКМ / Q / LeftShift / LeftAlt), геймпад (R2 / L2 / B / L3) и тач-кнопки.
-- Мышь пропускается дальше (Pass), чтобы ПКМ продолжала вращать камеру.

local ContextActionService = game:GetService("ContextActionService")

local InputController = {}

local CombatClient
local CameraController

local ACTION_ATTACK = "Combat_Attack"
local ACTION_BLOCK = "Combat_Block"
local ACTION_DASH = "Combat_Dash"
local ACTION_SPRINT = "Combat_Sprint"
local ACTION_SHIFTLOCK = "Camera_ShiftLock"
local ACTION_PVP = "Combat_PvpToggle"

local function isMouse(input: InputObject): boolean
	return input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.MouseButton2
end

local function result(input: InputObject)
	return if isMouse(input) then Enum.ContextActionResult.Pass else Enum.ContextActionResult.Sink
end

local function onAttack(_, state: Enum.UserInputState, input: InputObject)
	if state == Enum.UserInputState.Begin then
		CombatClient.requestAttack()
	end
	return result(input)
end

local function onBlock(_, state: Enum.UserInputState, input: InputObject)
	if state == Enum.UserInputState.Begin then
		CombatClient.blockBegin()
	elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
		CombatClient.blockEnd()
	end
	return result(input)
end

local function onDash(_, state: Enum.UserInputState, input: InputObject)
	if state == Enum.UserInputState.Begin then
		CombatClient.requestDash()
	end
	return result(input)
end

local function onSprint(_, state: Enum.UserInputState)
	if state == Enum.UserInputState.Begin then
		CombatClient.setSprintHeld(true)
	elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
		CombatClient.setSprintHeld(false)
	end
	return Enum.ContextActionResult.Sink
end

local function onShiftLock(_, state: Enum.UserInputState)
	if state == Enum.UserInputState.Begin then
		CameraController.toggleShiftLock()
	end
	return Enum.ContextActionResult.Sink
end

local function onPvp(_, state: Enum.UserInputState)
	if state == Enum.UserInputState.Begin then
		CombatClient.requestPvpToggle()
	end
	return Enum.ContextActionResult.Sink
end

function InputController.init(combatClient, cameraController)
	CombatClient = combatClient
	CameraController = cameraController

	ContextActionService:BindAction(
		ACTION_ATTACK,
		onAttack,
		true,
		Enum.UserInputType.MouseButton1,
		Enum.KeyCode.ButtonR2
	)
	ContextActionService:BindAction(
		ACTION_BLOCK,
		onBlock,
		true,
		Enum.UserInputType.MouseButton2,
		Enum.KeyCode.ButtonL2
	)
	ContextActionService:BindAction(ACTION_DASH, onDash, true, Enum.KeyCode.Q, Enum.KeyCode.ButtonB)
	ContextActionService:BindAction(
		ACTION_SPRINT,
		onSprint,
		true,
		Enum.KeyCode.LeftShift,
		Enum.KeyCode.ButtonL3
	)
	-- Shift-Lock только для мыши: на тач-экранах и геймпаде он не нужен.
	ContextActionService:BindAction(ACTION_SHIFTLOCK, onShiftLock, false, Enum.KeyCode.LeftAlt)
	-- Tab: освободить/вернуть курсор, не выключая Shift-Lock. Через InputBegan, а не ContextActionService:
	-- Tab забирает встроенный список игроков, и действие CAS до нас не доходит.
	game:GetService("UserInputService").InputBegan:Connect(function(input)
		if
			input.KeyCode == Enum.KeyCode.Tab and not game:GetService("UserInputService"):GetFocusedTextBox()
		then
			CameraController.toggleCursorFree()
		end
	end)
	-- PvP на тач-экранах переключается кнопкой в HUD.
	ContextActionService:BindAction(ACTION_PVP, onPvp, false, Enum.KeyCode.P)

	-- Тач-кнопки рядом со стандартной кнопкой прыжка.
	ContextActionService:SetTitle(ACTION_ATTACK, "ATK")
	ContextActionService:SetTitle(ACTION_BLOCK, "GUARD")
	ContextActionService:SetTitle(ACTION_DASH, "DASH")
	ContextActionService:SetTitle(ACTION_SPRINT, "RUN")
	ContextActionService:SetPosition(ACTION_ATTACK, UDim2.new(1, -150, 1, -150))
	ContextActionService:SetPosition(ACTION_BLOCK, UDim2.new(1, -220, 1, -110))
	ContextActionService:SetPosition(ACTION_DASH, UDim2.new(1, -95, 1, -210))
	ContextActionService:SetPosition(ACTION_SPRINT, UDim2.new(1, -230, 1, -190))
end

return InputController
