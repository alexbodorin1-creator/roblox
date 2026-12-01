--!nonstrict

-- Привязка ввода к боевым действиям через ContextActionService:
-- ПК (ЛКМ / ПКМ / Q), геймпад (R2 / L2 / B) и тач-кнопки на мобильных.
-- Мышь пропускается дальше (Pass), чтобы ПКМ продолжала вращать камеру.

local ContextActionService = game:GetService("ContextActionService")

local InputController = {}

local CombatClient

local ACTION_ATTACK = "Combat_Attack"
local ACTION_BLOCK = "Combat_Block"
local ACTION_DASH = "Combat_Dash"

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

function InputController.init(combatClient)
	CombatClient = combatClient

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

	-- Тач-кнопки рядом со стандартной кнопкой прыжка.
	ContextActionService:SetTitle(ACTION_ATTACK, "ATK")
	ContextActionService:SetTitle(ACTION_BLOCK, "GUARD")
	ContextActionService:SetTitle(ACTION_DASH, "DASH")
	ContextActionService:SetPosition(ACTION_ATTACK, UDim2.new(1, -150, 1, -150))
	ContextActionService:SetPosition(ACTION_BLOCK, UDim2.new(1, -220, 1, -110))
	ContextActionService:SetPosition(ACTION_DASH, UDim2.new(1, -95, 1, -210))
end

return InputController
