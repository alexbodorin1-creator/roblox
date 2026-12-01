--!nonstrict

-- Минималистичный SAO HUD (левый верхний угол), полностью программный:
--  * имя игрока, полоска HP (зелёный > 50% / жёлтый 20–50% / красный < 20%)
--    с «отстающим» белым следом урона и числом HP;
--  * тонкая полоска Stamina;
--  * индикатор состояния (GUARD / SPRINT / PARRY! / DODGE / GUARD BREAK / STUNNED / NO STAMINA);
--  * прицел в центре экрана при включённом Shift-Lock (LeftAlt);
--  * панель цели: имя и HP моба, по которому вы попали (скрывается через 5 с);
--  * красная рамка по краям экрана при критическом HP.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer

local Remotes = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Remotes"))
local Kind = Remotes.CombatEventKind

local HUDController = {}

local COLORS = {
	panel = Color3.fromRGB(15, 18, 24),
	barBack = Color3.fromRGB(35, 40, 50),
	green = Color3.fromRGB(110, 220, 90),
	yellow = Color3.fromRGB(240, 200, 60),
	red = Color3.fromRGB(235, 60, 60),
	stamina = Color3.fromRGB(90, 200, 240),
	staminaLow = Color3.fromRGB(150, 150, 160),
	text = Color3.fromRGB(235, 240, 245),
	enemy = Color3.fromRGB(230, 70, 70),
	guard = Color3.fromRGB(90, 170, 255),
	parry = Color3.fromRGB(255, 225, 120),
	dodge = Color3.fromRGB(120, 220, 255),
	sprint = Color3.fromRGB(150, 235, 200),
	warn = Color3.fromRGB(255, 140, 60),
}

local TARGET_SHOW_TIME = 5
local FLASH_TIME = 0.8
local BAR_WIDTH = 260

local CombatClient
local CameraController
local ui = {}

local shownHp, trailHp, shownStamina = 1, 1, 1
local flash = { text = "", color = COLORS.text, untilTime = 0 }
local target = { model = nil, name = "", untilTime = 0, health = 0, maxHealth = 1 }

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function frame(props): Frame
	local f = Instance.new("Frame")
	f.BorderSizePixel = 0
	for k, v in props do
		f[k] = v
	end
	return f
end

local function label(props): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.GothamBold
	l.TextColor3 = COLORS.text
	l.TextXAlignment = Enum.TextXAlignment.Left
	for k, v in props do
		l[k] = v
	end
	return l
end

-- Полоска: подложка + след урона + заливка. Возвращает fill, trail.
local function bar(parent: Instance, y: number, height: number, color: Color3, width: number?)
	local back = frame({
		Position = UDim2.fromOffset(0, y),
		Size = UDim2.fromOffset(width or BAR_WIDTH, height),
		BackgroundColor3 = COLORS.barBack,
		BackgroundTransparency = 0.2,
		Parent = parent,
	})
	corner(back, height // 2)
	local trail = frame({
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0.3,
		Parent = back,
	})
	corner(trail, height // 2)
	local fill = frame({ Size = UDim2.fromScale(1, 1), BackgroundColor3 = color, Parent = back })
	corner(fill, height // 2)
	return fill, trail
end

local function build()
	local gui = Instance.new("ScreenGui")
	gui.Name = "SAOHud"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	-- Рамка критического HP по краям экрана.
	local vignette = frame({
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Parent = gui,
	})
	local stroke = Instance.new("UIStroke")
	stroke.Color = COLORS.red
	stroke.Thickness = 18
	stroke.Transparency = 1
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = vignette
	ui.vignette = stroke

	-- Панель игрока. Отступ сверху учитывает топбар Roblox.
	local panel = frame({
		Position = UDim2.fromOffset(16, 64),
		Size = UDim2.fromOffset(BAR_WIDTH + 24, 74),
		BackgroundColor3 = COLORS.panel,
		BackgroundTransparency = 0.45,
		Parent = gui,
	})
	corner(panel, 6)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 12)
	pad.PaddingTop = UDim.new(0, 8)
	pad.Parent = panel
	-- Светлая полоса-акцент слева, как у панелей SAO.
	frame({
		Position = UDim2.fromOffset(-12, -8),
		Size = UDim2.fromOffset(3, 74),
		BackgroundColor3 = COLORS.text,
		BackgroundTransparency = 0.2,
		Parent = panel,
	})

	ui.name = label({
		Size = UDim2.fromOffset(BAR_WIDTH, 16),
		TextSize = 14,
		Text = player.DisplayName .. "  Lv.1",
		Parent = panel,
	})
	ui.hpText = label({
		Size = UDim2.fromOffset(BAR_WIDTH, 16),
		TextSize = 12,
		Font = Enum.Font.Gotham,
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = "100 / 100",
		Parent = panel,
	})
	ui.hpFill, ui.hpTrail = bar(panel, 20, 12, COLORS.green)
	ui.stFill = bar(panel, 37, 5, COLORS.stamina)

	ui.state = label({
		Position = UDim2.fromOffset(0, 46),
		Size = UDim2.fromOffset(BAR_WIDTH, 16),
		TextSize = 13,
		Text = "",
		Parent = panel,
	})

	-- Панель цели.
	local targetPanel = frame({
		Position = UDim2.fromOffset(16, 146),
		Size = UDim2.fromOffset(BAR_WIDTH * 0.8 + 24, 40),
		BackgroundColor3 = COLORS.panel,
		BackgroundTransparency = 0.45,
		Visible = false,
		Parent = gui,
	})
	corner(targetPanel, 6)
	local tpad = Instance.new("UIPadding")
	tpad.PaddingLeft = UDim.new(0, 12)
	tpad.PaddingTop = UDim.new(0, 6)
	tpad.Parent = targetPanel
	ui.targetPanel = targetPanel
	ui.targetName = label({
		Size = UDim2.fromOffset(BAR_WIDTH * 0.8, 14),
		TextSize = 12,
		TextColor3 = COLORS.enemy,
		Parent = targetPanel,
	})
	ui.targetFill, ui.targetTrail = bar(targetPanel, 18, 8, COLORS.enemy, BAR_WIDTH * 0.8)

	-- Прицел Shift-Lock.
	local crosshair = frame({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(6, 6),
		BackgroundColor3 = COLORS.text,
		BackgroundTransparency = 0.15,
		Visible = false,
		Parent = gui,
	})
	corner(crosshair, 3)
	local ring = Instance.new("UIStroke")
	ring.Color = COLORS.panel
	ring.Thickness = 1.5
	ring.Transparency = 0.3
	ring.Parent = crosshair
	ui.crosshair = crosshair

	gui.Parent = player:WaitForChild("PlayerGui")
	ui.gui = gui
end

local function hpColor(ratio: number): Color3
	if ratio > 0.5 then
		return COLORS.green
	elseif ratio > 0.2 then
		return COLORS.yellow
	end
	return COLORS.red
end

local function showFlash(text: string, color: Color3, duration: number?)
	flash.text = text
	flash.color = color
	flash.untilTime = os.clock() + (duration or FLASH_TIME)
end

local function onEvent(event)
	local kind = event.kind
	if kind == Kind.Hit and event.target then
		target.model = event.target
		target.name = event.targetName or event.target.Name
		target.health = event.targetHealth or 0
		target.maxHealth = math.max(event.targetMaxHealth or 1, 1)
		target.untilTime = os.clock() + TARGET_SHOW_TIME
	elseif kind == Kind.Parried then
		showFlash("PARRY!", COLORS.parry, 1)
	elseif kind == Kind.Dodged then
		showFlash("DODGE", COLORS.dodge)
	elseif kind == Kind.GuardBroken then
		showFlash("GUARD BREAK", COLORS.warn, 1)
	elseif kind == Kind.Blocked then
		showFlash("BLOCKED  -" .. tostring(event.damage or 0), COLORS.guard, 0.5)
	elseif kind == Kind.TargetStaggered then
		showFlash("STAGGER", COLORS.parry)
	elseif kind == "Denied" and event.reason == "NoStamina" then
		showFlash("NO STAMINA", COLORS.staminaLow, 0.6)
	end
end

local function lerp(a: number, b: number, alpha: number): number
	return a + (b - a) * alpha
end

local function render(dt: number)
	local stats = CombatClient.stats

	-- HP: живое значение с Humanoid (мгновенно), иначе снимок сервера.
	local health, maxHealth = stats.Health, stats.MaxHealth
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		health, maxHealth = humanoid.Health, humanoid.MaxHealth
	end
	local hpRatio = math.clamp(health / math.max(maxHealth, 1), 0, 1)

	shownHp = lerp(shownHp, hpRatio, math.min(dt * 12, 1))
	if trailHp < shownHp then
		trailHp = shownHp
	else
		trailHp = lerp(trailHp, shownHp, math.min(dt * 2.5, 1))
	end
	ui.hpFill.Size = UDim2.fromScale(shownHp, 1)
	ui.hpTrail.Size = UDim2.fromScale(trailHp, 1)
	ui.hpFill.BackgroundColor3 = hpColor(hpRatio)
	ui.hpText.Text = ("%d / %d"):format(math.ceil(health), math.floor(maxHealth))

	-- Критическое HP: пульсирующая красная рамка.
	if hpRatio > 0 and hpRatio < 0.2 then
		ui.vignette.Transparency = 0.45 + 0.35 * math.sin(os.clock() * 6)
	else
		ui.vignette.Transparency = 1
	end

	local stRatio = math.clamp(stats.Stamina / math.max(stats.MaxStamina, 1), 0, 1)
	shownStamina = lerp(shownStamina, stRatio, math.min(dt * 15, 1))
	ui.stFill.Size = UDim2.fromScale(shownStamina, 1)
	ui.stFill.BackgroundColor3 = if stRatio < 0.25 then COLORS.staminaLow else COLORS.stamina

	-- Состояние: вспышка события важнее постоянного статуса.
	local t = os.clock()
	if t < flash.untilTime then
		ui.state.Text = flash.text
		ui.state.TextColor3 = flash.color
	elseif stats.State == "Stunned" then
		ui.state.Text = "STUNNED"
		ui.state.TextColor3 = COLORS.warn
	elseif CombatClient.blocking then
		ui.state.Text = "GUARD"
		ui.state.TextColor3 = COLORS.guard
	elseif CombatClient.isSprinting() then
		ui.state.Text = "SPRINT"
		ui.state.TextColor3 = COLORS.sprint
	elseif CombatClient.getDashCooldown() > 0 then
		ui.state.Text = ("DASH %.1fs"):format(CombatClient.getDashCooldown())
		ui.state.TextColor3 = COLORS.staminaLow
	else
		ui.state.Text = ""
	end

	ui.crosshair.Visible = CameraController ~= nil and CameraController.isShiftLock()

	-- Цель: HP живьём с Humanoid моба.
	local model = target.model
	local targetHumanoid = model and model.Parent and model:FindFirstChildOfClass("Humanoid")
	if targetHumanoid and t < target.untilTime then
		local ratio = math.clamp(targetHumanoid.Health / math.max(targetHumanoid.MaxHealth, 1), 0, 1)
		ui.targetPanel.Visible = true
		ui.targetName.Text = ("%s   %d / %d"):format(target.name, math.ceil(targetHumanoid.Health), math.floor(targetHumanoid.MaxHealth))
		ui.targetFill.Size = UDim2.fromScale(ratio, 1)
		local current = ui.targetTrail.Size.X.Scale
		ui.targetTrail.Size = UDim2.fromScale(if current < ratio then ratio else lerp(current, ratio, math.min(dt * 2.5, 1)), 1)
		if targetHumanoid.Health <= 0 then
			target.untilTime = math.min(target.untilTime, t + 1)
		end
	else
		ui.targetPanel.Visible = false
		if t >= target.untilTime then
			target.model = nil
		end
	end
end

function HUDController.init(combatClient, cameraController)
	CombatClient = combatClient
	CameraController = cameraController
	build()
	combatClient.subscribe(onEvent)
	RunService.RenderStepped:Connect(render)
end

return HUDController
