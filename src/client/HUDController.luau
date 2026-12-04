--!nonstrict

-- Минималистичный SAO HUD (левый верхний угол), полностью программный:
--  * имя игрока, полоска HP (зелёный > 50% / жёлтый 20–50% / красный < 20%)
--    с «отстающим» белым следом урона и числом HP;
--  * тонкая полоска Stamina;
--  * уровень и полоска опыта под стаминой;
--  * индикатор состояния (GUARD / SPRINT / PERFECT! / DODGE / GUARD BREAK / STUNNED / NO STAMINA);
--  * прицел в центре экрана при включённом Shift-Lock (LeftAlt);
--  * панель цели: имя и HP моба, по которому вы попали (скрывается через 5 с);
--  * красная рамка по краям экрана при критическом HP;
--  * справа сверху: Money Bar (Col, «1,250», плавный счёт и всплывающая дельта),
--    переключатель PvP (клик или клавиша P; OFF / ARMING / ON / SAFE ZONE)
--    и всплывающая добыча за убийство (опыт, предметы, дубликаты).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))
local Economy = require(Shared:WaitForChild("Config"):WaitForChild("Economy"))
local Pvp = require(Shared:WaitForChild("Config"):WaitForChild("Pvp"))
local Progression = require(Shared:WaitForChild("Config"):WaitForChild("Progression"))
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
	money = Color3.fromRGB(255, 215, 110),
	xp = Color3.fromRGB(230, 190, 90),
	gain = Color3.fromRGB(130, 230, 120),
	loss = Color3.fromRGB(235, 90, 90),
	warn = Color3.fromRGB(255, 140, 60),
}

local TARGET_SHOW_TIME = 5
local FLASH_TIME = 0.8
local BAR_WIDTH = 260

local CombatClient
local CameraController
local ui = {}

local shownHp, trailHp, shownStamina = 1, 1, 1
local lootToken = 0
local flash = { text = "", color = COLORS.text, untilTime = 0 }
local target = { model = nil, name = "", untilTime = 0, health = 0, maxHealth = 1, contributors = {} }
local money = { shown = 0, target = 0, initialized = false }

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
		Text = ("%s  Lv.%d"):format(player.DisplayName, player:GetAttribute(Progression.LevelAttribute) or 1),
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

	-- Тонкая полоска опыта внизу панели игрока.
	local xpBack = frame({
		Position = UDim2.fromOffset(0, 62),
		Size = UDim2.fromOffset(BAR_WIDTH, 3),
		BackgroundColor3 = COLORS.barBack,
		BackgroundTransparency = 0.35,
		Parent = panel,
	})
	corner(xpBack, 1)
	ui.xpFill = frame({
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = COLORS.xp,
		Parent = xpBack,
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

	-- Таблица урона под полоской HP цели: до 5 строк (лицо, ник, % от изначального HP).
	ui.leaderRows = {}

	for index = 1, 5 do
		local row = frame({
			Position = UDim2.fromOffset(0, 28 + (index - 1) * 20),
			Size = UDim2.new(1, 0, 0, 18),
			BackgroundTransparency = 1,
			Visible = false,
			Parent = targetPanel,
		})

		local face = Instance.new("ImageLabel")
		face.BackgroundColor3 = COLORS.barBack
		face.BackgroundTransparency = 0.2
		face.BorderSizePixel = 0
		face.Position = UDim2.fromOffset(0, 1)
		face.Size = UDim2.fromOffset(16, 16)
		face.ScaleType = Enum.ScaleType.Crop
		face.Parent = row
		corner(face, 8)

		local name = label({
			Position = UDim2.fromOffset(22, 0),
			Size = UDim2.new(1, -74, 1, 0),
			TextSize = 11,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Parent = row,
		})

		local percent = label({
			Position = UDim2.fromOffset(0, 0),
			Size = UDim2.fromScale(1, 1),
			TextSize = 11,
			Font = Enum.Font.Gotham,
			TextXAlignment = Enum.TextXAlignment.Right,
			Parent = row,
		})

		ui.leaderRows[index] = { row = row, face = face, name = name, percent = percent }
	end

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

	-- Money Bar (правый верхний угол).
	local moneyPanel = frame({
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0, 64),
		Size = UDim2.fromOffset(190, 40),
		BackgroundColor3 = COLORS.panel,
		BackgroundTransparency = 0.45,
		Parent = gui,
	})
	corner(moneyPanel, 6)
	frame({ -- акцент справа, зеркально панели игрока
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.new(0, 3, 1, 0),
		BackgroundColor3 = COLORS.money,
		BackgroundTransparency = 0.2,
		Parent = moneyPanel,
	})
	label({
		Position = UDim2.fromOffset(12, 0),
		Size = UDim2.new(0, 40, 1, 0),
		TextSize = 12,
		TextColor3 = COLORS.money,
		Text = Economy.CurrencyName:upper(),
		Parent = moneyPanel,
	})
	ui.money = label({
		Position = UDim2.fromOffset(52, 0),
		Size = UDim2.new(1, -66, 1, 0),
		TextSize = 18,
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = "0",
		Parent = moneyPanel,
	})
	ui.moneyDelta = label({
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -14, 1, 2),
		Size = UDim2.fromOffset(120, 16),
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextTransparency = 1,
		Text = "",
		Parent = moneyPanel,
	})

	-- Переключатель PvP под Money Bar.
	local pvpButton = Instance.new("TextButton")
	pvpButton.AnchorPoint = Vector2.new(1, 0)
	pvpButton.Position = UDim2.new(1, -16, 0, 128)
	pvpButton.Size = UDim2.fromOffset(190, 24)
	pvpButton.BackgroundColor3 = COLORS.panel
	pvpButton.BackgroundTransparency = 0.45
	pvpButton.BorderSizePixel = 0
	pvpButton.AutoButtonColor = true
	pvpButton.Font = Enum.Font.GothamBold
	pvpButton.TextSize = 12
	pvpButton.TextColor3 = COLORS.text
	pvpButton.Text = "PVP: OFF  [P]"
	pvpButton.Parent = gui
	corner(pvpButton, 6)
	pvpButton.Activated:Connect(function()
		CombatClient.requestPvpToggle()
	end)
	ui.pvp = pvpButton

	-- Всплывающая добыча за убийство (под PvP-плашкой).
	local lootFrame = frame({
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0, 160),
		Size = UDim2.fromOffset(220, 78),
		BackgroundColor3 = COLORS.panel,
		BackgroundTransparency = 0.35,
		Visible = false,
		Parent = gui,
	})
	corner(lootFrame, 6)
	local lootPad = Instance.new("UIPadding")
	lootPad.PaddingLeft = UDim.new(0, 10)
	lootPad.PaddingRight = UDim.new(0, 10)
	lootPad.PaddingTop = UDim.new(0, 6)
	lootPad.PaddingBottom = UDim.new(0, 6)
	lootPad.Parent = lootFrame
	ui.lootFrame = lootFrame
	ui.lootText = label({
		Size = UDim2.fromScale(1, 1),
		TextSize = 12,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextColor3 = COLORS.money,
		Parent = lootFrame,
	})

	-- HUD (HP, COL, PVP) никогда не перехватывает обзор: ни одного Modal-элемента, фон не ловит ввод.
	for _, d in gui:GetDescendants() do
		if d:IsA("GuiButton") then
			d.Modal = false
		elseif d:IsA("Frame") or d:IsA("ImageLabel") or d:IsA("TextLabel") then
			d.Active = false
		end
	end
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

-- 3.4 → "3.4%", 12.7 → "13%", 0.4 → "<1%"
local function formatPercent(value: number): string
	if value < 1 then
		return "<1%"
	end
	if value < 10 then
		return ("%.1f%%"):format(value)
	end
	return ("%d%%"):format(math.floor(value + 0.5))
end

local function resizeTargetPanel(count: number)
	local rows = math.clamp(count, 0, 5)
	local height = if rows == 0 then 40 else 30 + rows * 20
	ui.targetPanel.Size = UDim2.fromOffset(BAR_WIDTH * 0.8 + 24, height)
end

local function applyContributors(contributors)
	if not ui.leaderRows then
		return
	end

	local list = if type(contributors) == "table" then contributors else {}

	for index, entry in list do
		if index > 5 then
			break
		end

		local row = ui.leaderRows[index]
		if row and type(entry) == "table" then
			row.row.Visible = true
			row.face.Image = ("rbxthumb://type=AvatarHeadShot&id=%d&w=48&h=48"):format(entry.userId or 0)
			row.name.Text = entry.name or "?"
			row.name.TextColor3 = if entry.userId == player.UserId then COLORS.money else COLORS.text
			row.percent.Text = formatPercent(entry.percent or 0)
		end
	end

	for index = math.min(#list, 5) + 1, 5 do
		ui.leaderRows[index].row.Visible = false
	end

	target.contributors = list
	resizeTargetPanel(#list)
end

local function showFlash(text: string, color: Color3, duration: number?)
	flash.text = text
	flash.color = color
	flash.untilTime = os.clock() + (duration or FLASH_TIME)
end

-- 1250 → "1,250"
local function formatNumber(n: number): string
	local s = tostring(math.floor(n + 0.5))
	local sign, digits = s:match("^(-?)(%d+)$")
	if not digits then
		return s
	end
	local formatted = digits:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if formatted:sub(1, 1) == "," then
		formatted = formatted:sub(2)
	end
	return sign .. formatted
end

local function showLootToast(payload)
	if type(payload) ~= "table" or not ui.lootFrame then
		return
	end

	local lines = {}

	if type(payload.xp) == "number" and payload.xp > 0 then
		table.insert(lines, ("+%d XP"):format(payload.xp))
	end

	for _, drop in payload.drops or {} do
		if type(drop) == "table" and type(drop.name) == "string" then
			local text = drop.name
			if type(drop.qty) == "number" and drop.qty > 1 then
				text = ("%s ×%d"):format(drop.name, drop.qty)
			end
			if type(drop.salvageCol) == "number" and drop.salvageCol > 0 then
				text = ("%s (дубликат +%d Col)"):format(text, drop.salvageCol)
			end
			table.insert(lines, text)
		end
	end

	if #lines == 0 then
		return
	end

	lootToken += 1
	local token = lootToken
	ui.lootText.Text = table.concat(lines, "\n")
	ui.lootFrame.Visible = true

	task.delay(4.5, function()
		if token == lootToken then
			ui.lootFrame.Visible = false
		end
	end)
end

local function showMoneyDelta(delta: number)
	if delta == 0 then
		return
	end
	local l = ui.moneyDelta
	if not l then
		return -- HUD ещё строится
	end
	l.Text = (if delta > 0 then "+" else "−") .. formatNumber(math.abs(delta))
	l.TextColor3 = if delta > 0 then COLORS.gain else COLORS.loss
	l.TextTransparency = 0
	l.Position = UDim2.new(1, -14, 1, 2)
	TweenService:Create(l, TweenInfo.new(1.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
		TextTransparency = 1,
		Position = UDim2.new(1, -14, 1, -4),
	}):Play()
end

local function setMoneyTarget(balance: number)
	money.target = balance
	if not money.initialized then
		money.shown = balance -- первое значение без «прокрутки» от нуля
		money.initialized = true
	end
end

local PVP_DENY_TEXT = {
	InCombat = "PVP LOCKED: IN COMBAT",
	Cooldown = "PVP: WAIT",
}

local function onEvent(event)
	local kind = event.kind
	if kind == Kind.Hit and event.target then
		target.model = event.target
		target.name = event.targetName or event.target.Name
		target.health = event.targetHealth or 0
		target.maxHealth = math.max(event.targetMaxHealth or 1, 1)
		target.untilTime = os.clock() + TARGET_SHOW_TIME
		applyContributors(event.contributors)
	elseif kind == Kind.TargetContributors and event.target then
		if target.model == event.target then
			applyContributors(event.contributors)
		end
	elseif kind == Kind.Parried then
		showFlash("PERFECT!", COLORS.parry, 1)
	elseif kind == Kind.Dodged then
		showFlash("DODGE", COLORS.dodge)
	elseif kind == Kind.GuardBroken then
		showFlash("GUARD BREAK", COLORS.warn, 1)
	elseif kind == Kind.Blocked then
		showFlash("BLOCKED  -" .. tostring(event.damage or 0), COLORS.guard, 0.5)
	elseif kind == Kind.TargetStaggered then
		showFlash("STAGGER", COLORS.parry)
	elseif kind == Kind.AttackParried then
		showFlash("PARRIED!", COLORS.warn, 1)
	elseif kind == Kind.PvpChanged then
		if event.reason then
			showFlash(PVP_DENY_TEXT[event.reason] or "PVP DENIED", COLORS.warn, 1.2)
		elseif event.enabled then
			showFlash(("PVP ON IN %ds"):format(event.duration or 0), COLORS.enemy, 1.2)
		else
			showFlash("PVP OFF", COLORS.guard, 1)
		end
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

	-- Уровень и опыт из атрибутов Player (пишет ProgressService).
	local level = player:GetAttribute(Progression.LevelAttribute)
	local xp = player:GetAttribute(Progression.XpAttribute)
	local xpNext = player:GetAttribute(Progression.XpNextAttribute)
	level = if type(level) == "number" then level else 1
	ui.name.Text = ("%s  Lv.%d"):format(player.DisplayName, level)

	local xpRatio = 0
	if type(xp) == "number" and type(xpNext) == "number" and xpNext > 0 then
		xpRatio = math.clamp(xp / xpNext, 0, 1)
	elseif level >= Progression.MaxLevel then
		xpRatio = 1
	end
	ui.xpFill.Size = UDim2.fromScale(xpRatio, 1)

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

	ui.crosshair.Visible = CameraController ~= nil
		and CameraController.isShiftLock()
		and not CameraController.isCursorReleased()

	-- Money: плавная «прокрутка» к новому балансу.
	local diff = money.target - money.shown
	if math.abs(diff) < 0.5 then
		money.shown = money.target
	else
		money.shown += diff * math.min(dt * 8, 1)
	end
	ui.money.Text = formatNumber(money.shown)

	-- PvP.
	local Attr = Pvp.Attributes
	if player:GetAttribute(Attr.InSafeZone) then
		ui.pvp.Text = "SAFE ZONE"
		ui.pvp.TextColor3 = COLORS.green
	elseif player:GetAttribute(Attr.Enabled) then
		ui.pvp.Text = "PVP: ON  [P]"
		ui.pvp.TextColor3 = COLORS.enemy
	elseif player:GetAttribute(Attr.Pending) then
		ui.pvp.Text = "PVP: ARMING…"
		ui.pvp.TextColor3 = COLORS.warn
	else
		ui.pvp.Text = "PVP: OFF  [P]"
		ui.pvp.TextColor3 = COLORS.text
	end

	-- Цель: HP живьём с Humanoid моба.
	local model = target.model
	local targetHumanoid = model and model.Parent and model:FindFirstChildOfClass("Humanoid")
	if targetHumanoid and t < target.untilTime then
		local ratio = math.clamp(targetHumanoid.Health / math.max(targetHumanoid.MaxHealth, 1), 0, 1)
		ui.targetPanel.Visible = true
		ui.targetName.Text = ("%s   %d / %d"):format(
			target.name,
			math.ceil(targetHumanoid.Health),
			math.floor(targetHumanoid.MaxHealth)
		)
		ui.targetFill.Size = UDim2.fromScale(ratio, 1)
		local current = ui.targetTrail.Size.X.Scale
		ui.targetTrail.Size =
			UDim2.fromScale(if current < ratio then ratio else lerp(current, ratio, math.min(dt * 2.5, 1)), 1)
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

	-- Баланс: атрибут Player.Money (источник правды) + MoneyChanged для всплывающей дельты.
	local balance = player:GetAttribute(Economy.Attribute)
	if type(balance) == "number" then
		setMoneyTarget(balance)
	end
	player:GetAttributeChangedSignal(Economy.Attribute):Connect(function()
		local value = player:GetAttribute(Economy.Attribute)
		if type(value) == "number" then
			setMoneyTarget(value)
		end
	end)
	Remotes.get(Remotes.Names.MoneyChanged).OnClientEvent:Connect(function(newBalance, delta)
		if type(newBalance) == "number" then
			setMoneyTarget(newBalance)
		end
		if type(delta) == "number" then
			showMoneyDelta(delta)
		end
	end)
	Remotes.get(Remotes.Names.ProgressChanged).OnClientEvent:Connect(function(state)
		if type(state) == "table" and state.leveledUp then
			showFlash(("LEVEL UP!  Lv.%d"):format(state.level or 1), COLORS.money, 2)
		end
	end)
	Remotes.get(Remotes.Names.LootDropped).OnClientEvent:Connect(showLootToast)
	build()
	combatClient.subscribe(onEvent)
	RunService.RenderStepped:Connect(render)
end

return HUDController
