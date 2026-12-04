--!nonstrict

-- Простое окно партии: состав слева чуть ниже центра, HP каждого члена,
-- приглашение ближайшего игрока (T), принятие/отклонение (Y/N),
-- режим дележа с босса у лидера (O), выход (G).
-- Визуальный стиль — временный: второй разработчик заменит на нормальный интерфейс.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Party = require(Shared:WaitForChild("Config"):WaitForChild("Party"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local PartyController = {}

local request = Remotes.getFunction(Remotes.FunctionNames.PartyRequest)
local changedEvent = Remotes.get(Remotes.Names.PartyChanged)
local inviteEvent = Remotes.get(Remotes.Names.PartyInvite)
local noticeEvent = Remotes.get(Remotes.Names.PartyNotice)

local COLORS = {
	panel = Color3.fromRGB(15, 18, 24),
	accent = Color3.fromRGB(255, 215, 110),
	text = Color3.fromRGB(235, 240, 245),
	muted = Color3.fromRGB(150, 160, 175),
	barBack = Color3.fromRGB(35, 40, 50),
	hp = Color3.fromRGB(110, 220, 90),
	hpMid = Color3.fromRGB(240, 200, 60),
	hpLow = Color3.fromRGB(235, 60, 60),
	good = Color3.fromRGB(130, 230, 120),
	bad = Color3.fromRGB(235, 90, 90),
}

local state = { inParty = false, members = {} }
local rows = {}
local invite = nil
local inviteToken = 0
local noticeToken = 0
local ui = {}

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function frame(props): Frame
	local f = Instance.new("Frame")
	f.BorderSizePixel = 0
	for key, value in props do
		f[key] = value
	end
	return f
end

local function label(props): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.GothamBold
	l.TextColor3 = COLORS.text
	l.TextXAlignment = Enum.TextXAlignment.Left
	for key, value in props do
		l[key] = value
	end
	return l
end

local function button(props): TextButton
	local b = Instance.new("TextButton")
	b.BorderSizePixel = 0
	b.AutoButtonColor = true
	b.Font = Enum.Font.GothamBold
	b.TextColor3 = COLORS.text
	b.TextSize = 12
	b.BackgroundColor3 = COLORS.barBack
	for key, value in props do
		b[key] = value
	end
	corner(b, 4)
	return b
end

local function isLeader(): boolean
	return state.inParty and state.leaderUserId == player.UserId
end

local function hpColor(ratio: number): Color3
	if ratio > 0.5 then
		return COLORS.hp
	elseif ratio > 0.2 then
		return COLORS.hpMid
	end
	return COLORS.hpLow
end

local function clearRows()
	for _, child in ui.memberList:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	rows = {}
end

local function createRow(member)
	local rowFrame = frame({
		Name = "Member_" .. tostring(#rows + 1),
		Size = UDim2.new(1, 0, 0, 36),
		BackgroundTransparency = 1,
		Parent = ui.memberList,
	})

	local row = {
		frame = rowFrame,
		name = label({
			Size = UDim2.new(1, -64, 0, 16),
			TextSize = 12,
			Text = tostring(member.name or "?"),
			TextTruncate = Enum.TextTruncate.AtEnd,
			Parent = rowFrame,
		}),
		hp = label({
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(1, 0),
			Size = UDim2.fromOffset(62, 16),
			TextSize = 11,
			TextXAlignment = Enum.TextXAlignment.Right,
			TextColor3 = COLORS.muted,
			Text = "--",
			Parent = rowFrame,
		}),
	}

	local back = frame({
		Position = UDim2.fromOffset(0, 22),
		Size = UDim2.new(1, 0, 0, 5),
		BackgroundColor3 = COLORS.barBack,
		BackgroundTransparency = 0.15,
		Parent = rowFrame,
	})
	corner(back, 3)
	row.fill = frame({
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = COLORS.hp,
		Parent = back,
	})
	corner(row.fill, 3)

	table.insert(rows, {
		userId = member.userId,
		name = member.name,
		lookupName = member.lookupName,
		health = member.health,
		maxHealth = member.maxHealth,
		row = row,
	})

	if type(member.health) == "number" and type(member.maxHealth) == "number" and member.maxHealth > 0 then
		local ratio = math.clamp(member.health / member.maxHealth, 0, 1)
		row.fill.Size = UDim2.fromScale(ratio, 1)
		row.fill.BackgroundColor3 = hpColor(ratio)
		row.hp.Text = ("%d/%d"):format(math.floor(member.health + 0.5), math.floor(member.maxHealth + 0.5))
		row.hp.TextColor3 = COLORS.text
	end
end

local function rebuildRows()
	clearRows()
	for _, member in state.members or {} do
		if type(member) == "table" then
			createRow(member)
		end
	end
end

local function updateState(nextState)
	state = nextState or { inParty = false, members = {} }
	if type(state.members) ~= "table" then
		state.members = {}
	end

	ui.panel.Visible = state.inParty == true
	ui.hint.Visible = not state.inParty

	if state.inParty then
		rebuildRows()
		ui.title.Text = ("ПАРТИЯ  %d/%d"):format(#rows, Party.MaxSize)
		local moneyBonus = math.floor(((state.moneyBonus or 1) - 1) * 100 + 0.5)
		local xpBonus = math.floor(((state.xpBonus or 1) - 1) * 100 + 0.5)
		ui.bonus.Text = ("+%d%% COL  ·  +%d%% XP"):format(moneyBonus, xpBonus)
		ui.split.Visible = isLeader()
		ui.split.Text = "ДЕЛЁЖ: "
			.. (Party.BossSplitNames[state.bossSplitMode or Party.DefaultBossSplit] or "?")
			.. "  [O]"
	else
		rows = {}
	end
end

local function showNotice(text: string, ok: boolean)
	noticeToken += 1
	local token = noticeToken
	ui.notice.Text = text
	ui.notice.TextColor3 = if ok then COLORS.good else COLORS.bad
	ui.notice.TextTransparency = 0
	task.delay(3, function()
		if token == noticeToken then
			ui.notice.TextTransparency = 1
		end
	end)
end

local function hideInvite()
	invite = nil
	inviteToken += 1
	ui.inviteFrame.Visible = false
end

local function showInvite(payload)
	if not payload or payload.clear then
		hideInvite()
		return
	end

	invite = payload
	inviteToken += 1
	local token = inviteToken
	ui.inviteText.Text = ("%s приглашает в партию (%d/%d)\n[Y] принять    [N] отклонить"):format(
		payload.inviterName or "Игрок",
		payload.partySize or 1,
		Party.MaxSize
	)
	ui.inviteFrame.Visible = true

	local lifetime = math.max((payload.expiresAt or 0) - os.time(), 1)
	task.delay(lifetime, function()
		if token == inviteToken then
			hideInvite()
		end
	end)
end

local function invoke(action: string, args: any?)
	task.spawn(function()
		local ok, response = pcall(function()
			return request:InvokeServer(action, args)
		end)
		if not ok then
			showNotice("Сервер партии недоступен.", false)
			return
		end
		if response and response.state then
			updateState(response.state)
		end
		if action == "GetState" then
			if response and response.invite then
				showInvite(response.invite)
			else
				hideInvite()
			end
		end
		if response and response.ok == false and response.message then
			-- Основные тексты уже пришли через PartyNotice.
			if response.message ~= "Слишком часто" then
				return
			end
		end
	end)
end

local function toggleBossSplit()
	if not isLeader() then
		return
	end
	local nextMode = if state.bossSplitMode == "Damage" then "Equal" else "Damage"
	invoke("SetBossSplit", { mode = nextMode })
end

local function build()
	local gui = Instance.new("ScreenGui")
	gui.Name = "PartyHud"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = player:WaitForChild("PlayerGui")

	local hint = label({
		Position = UDim2.new(0, 16, 0.5, 70),
		Size = UDim2.fromOffset(250, 18),
		TextSize = 12,
		TextColor3 = COLORS.muted,
		Text = "T — пригласить игрока рядом",
		Parent = gui,
	})
	ui.hint = hint

	local panel = frame({
		Position = UDim2.new(0, 16, 0.5, 70),
		Size = UDim2.fromOffset(250, 284),
		BackgroundColor3 = COLORS.panel,
		BackgroundTransparency = 0.35,
		Visible = false,
		Parent = gui,
	})
	corner(panel, 6)
	frame({
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.new(0, 3, 1, 0),
		BackgroundColor3 = COLORS.accent,
		Parent = panel,
	})
	ui.panel = panel

	ui.title = label({
		Position = UDim2.fromOffset(12, 8),
		Size = UDim2.new(1, -24, 0, 18),
		TextSize = 13,
		Text = "ПАРТИЯ",
		TextColor3 = COLORS.accent,
		Parent = panel,
	})
	ui.bonus = label({
		Position = UDim2.fromOffset(12, 26),
		Size = UDim2.new(1, -24, 0, 14),
		TextSize = 10,
		TextColor3 = COLORS.muted,
		Text = "",
		Parent = panel,
	})

	ui.memberList = Instance.new("Frame")
	ui.memberList.Position = UDim2.fromOffset(12, 46)
	ui.memberList.Size = UDim2.new(1, -24, 0, 160)
	ui.memberList.BackgroundTransparency = 1
	ui.memberList.Parent = panel
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 2)
	layout.Parent = ui.memberList

	ui.inviteButton = button({
		Position = UDim2.new(0, 12, 1, -70),
		Size = UDim2.new(1, -24, 0, 24),
		Text = "ПРИГЛАСИТЬ БЛИЖАЙШЕГО  [T]",
		Parent = panel,
	})
	ui.inviteButton.Activated:Connect(function()
		invoke("InviteNearest")
	end)

	ui.split = button({
		Position = UDim2.new(0, 12, 1, -42),
		Size = UDim2.new(0.62, -16, 0, 24),
		Text = "ДЕЛЁЖ: ПОРОВНУ  [O]",
		Parent = panel,
	})
	ui.split.Activated:Connect(toggleBossSplit)

	ui.leave = button({
		Position = UDim2.new(0.62, 0, 1, -42),
		Size = UDim2.new(0.38, -12, 0, 24),
		Text = "ВЫЙТИ [G]",
		Parent = panel,
	})
	ui.leave.Activated:Connect(function()
		invoke("Leave")
	end)

	local inviteFrame = frame({
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 96),
		Size = UDim2.fromOffset(340, 104),
		BackgroundColor3 = COLORS.panel,
		BackgroundTransparency = 0.25,
		Visible = false,
		Parent = gui,
	})
	corner(inviteFrame, 6)
	ui.inviteFrame = inviteFrame
	ui.inviteText = label({
		Position = UDim2.fromOffset(12, 8),
		Size = UDim2.new(1, -24, 0, 56),
		TextSize = 12,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Center,
		Text = "",
		Parent = inviteFrame,
	})
	local accept = button({
		Position = UDim2.new(0, 12, 1, -36),
		Size = UDim2.new(0.5, -18, 0, 26),
		Text = "ПРИНЯТЬ [Y]",
		Parent = inviteFrame,
	})
	accept.Activated:Connect(function()
		invoke("Accept")
	end)
	local decline = button({
		Position = UDim2.new(0.5, 6, 1, -36),
		Size = UDim2.new(0.5, -18, 0, 26),
		Text = "ОТКЛОНИТЬ [N]",
		Parent = inviteFrame,
	})
	decline.Activated:Connect(function()
		invoke("Decline")
	end)

	ui.notice = label({
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 16, 1, -110),
		Size = UDim2.fromOffset(320, 18),
		TextSize = 12,
		TextTransparency = 1,
		Text = "",
		Parent = gui,
	})

	ui.gui = gui
end

function PartyController.init()
	build()

	changedEvent.OnClientEvent:Connect(updateState)
	inviteEvent.OnClientEvent:Connect(showInvite)
	noticeEvent.OnClientEvent:Connect(function(payload)
		if type(payload) == "table" and payload.text then
			showNotice(payload.text, payload.ok == true)
		end
	end)

	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed or UserInputService:GetFocusedTextBox() then
			return
		end

		if input.KeyCode == Enum.KeyCode.T then
			invoke("InviteNearest")
		elseif input.KeyCode == Enum.KeyCode.Y and invite then
			invoke("Accept")
		elseif input.KeyCode == Enum.KeyCode.N and invite then
			invoke("Decline")
		elseif input.KeyCode == Enum.KeyCode.O then
			toggleBossSplit()
		elseif input.KeyCode == Enum.KeyCode.G and state.inParty then
			invoke("Leave")
		end
	end)

	invoke("GetState")

	RunService.RenderStepped:Connect(function()
		if not state.inParty then
			return
		end

		for _, entry in rows do
			local member = Players:GetPlayerByUserId(entry.userId)
			if not member and type(entry.lookupName) == "string" then
				-- В Studio у тестовых игроков UserId может совпадать; ищем по нику.
				member = Players:FindFirstChild(entry.lookupName)
			end

			local character = member and member.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local row = entry.row

			if humanoid and humanoid.MaxHealth > 0 then
				local ratio = math.clamp(humanoid.Health / humanoid.MaxHealth, 0, 1)
				row.fill.Size = UDim2.fromScale(ratio, 1)
				row.fill.BackgroundColor3 = hpColor(ratio)
				row.hp.Text = ("%d/%d"):format(
					math.floor(humanoid.Health + 0.5),
					math.floor(humanoid.MaxHealth + 0.5)
				)
				row.hp.TextColor3 = COLORS.text
			elseif
				type(entry.health) == "number"
				and type(entry.maxHealth) == "number"
				and entry.maxHealth > 0
			then
				local ratio = math.clamp(entry.health / entry.maxHealth, 0, 1)
				row.fill.Size = UDim2.fromScale(ratio, 1)
				row.fill.BackgroundColor3 = hpColor(ratio)
				row.hp.Text = ("%d/%d"):format(
					math.floor(entry.health + 0.5),
					math.floor(entry.maxHealth + 0.5)
				)
				row.hp.TextColor3 = COLORS.text
			else
				row.fill.Size = UDim2.fromScale(0, 1)
				row.hp.Text = "--"
				row.hp.TextColor3 = COLORS.muted
			end
		end
	end)
end

return PartyController
