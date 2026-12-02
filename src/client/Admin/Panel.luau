--!nonstrict

local TweenService = game:GetService("TweenService")

local Theme = require(script.Parent.Theme)

local Panel = {}

local function formatNumber(value)
	local text = ("%d"):format(math.floor(tonumber(value) or 0))
	local grouped = string.gsub(string.reverse(text), "(%d%d%d)", "%1 ")
	local formatted = string.reverse(grouped)

	return (string.gsub(formatted, "^ ", ""))
end

function Panel.new(player, remote)
	local invoke
	local showMessage
	local render
	local itemRow

	local playerGui = player:WaitForChild("PlayerGui")
	local camera = workspace.CurrentCamera
	local viewport = if camera then camera.ViewportSize else Vector2.new(1280, 720)

	local width = math.min(380, math.max(300, viewport.X - 48))
	local height = math.min(540, math.max(380, viewport.Y - 140))

	local visible = false
	local busy = false
	local equipNext = false
	local messageToken = 0

	local gui = Theme.create("ScreenGui", {
		Name = "AdminGui",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 60,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		Parent = playerGui,
	})

	local toggle = Theme.button({
		text = "АДМИН",
		textSize = 11,
		font = Theme.FontBold,
		textColor = Theme.Colors.Accent,
		size = UDim2.fromOffset(104, 36),
		anchor = Vector2.new(1, 1),
		position = UDim2.new(1, -18, 1, -18),
		strokeColor = Theme.Colors.AccentSoft,
		radius = 12,
		parent = gui,
	})
	toggle.TextXAlignment = Enum.TextXAlignment.Center

	local dot = Theme.create("Frame", {
		Size = UDim2.fromOffset(6, 6),
		Position = UDim2.fromOffset(14, 15),
		BackgroundColor3 = Theme.Colors.Accent,
		Parent = toggle,
	})
	Theme.corner(dot, 3)

	local panel = Theme.create("Frame", {
		Name = "Panel",
		Size = UDim2.fromOffset(width, height),
		Position = UDim2.new(1, -18, 1, -54),
		AnchorPoint = Vector2.new(1, 1),
		BackgroundColor3 = Theme.Colors.Panel,
		BackgroundTransparency = 0.03,
		Visible = false,
		Parent = gui,
	})
	Theme.corner(panel, 16)
	game:GetService("CollectionService"):AddTag(panel, "ReleaseCursor") -- курсор свободен, пока панель открыта

	local panelStroke = Theme.stroke(panel, Theme.Colors.Stroke, 1)
	local strokeGradient = Instance.new("UIGradient")
	strokeGradient.Color = ColorSequence.new(Theme.Colors.AccentSoft, Theme.Colors.Stroke)
	strokeGradient.Rotation = 135
	strokeGradient.Parent = panelStroke

	local header = Theme.create("Frame", {
		Size = UDim2.new(1, 0, 0, 54),
		BackgroundTransparency = 1,
		Parent = panel,
	})

	Theme.label({
		text = "АДМИН-ПАНЕЛЬ",
		textSize = 13,
		font = Theme.FontBold,
		size = UDim2.new(1, -76, 0, 18),
		position = UDim2.fromOffset(16, 12),
		parent = header,
	})

	Theme.label({
		text = ("инструменты разработчика · %s"):format(player.DisplayName),
		textSize = 11,
		color = Theme.Colors.Muted,
		size = UDim2.new(1, -76, 0, 16),
		position = UDim2.fromOffset(16, 30),
		parent = header,
	})

	local close = Theme.button({
		text = "×",
		textSize = 16,
		size = UDim2.fromOffset(28, 26),
		anchor = Vector2.new(1, 0),
		position = UDim2.new(1, -12, 0, 12),
		color = Theme.Colors.Surface,
		radius = 8,
		parent = header,
	})

	local info = Theme.label({
		text = "HP —   |   Col —   |   Этаж —",
		textSize = 12,
		size = UDim2.new(1, -32, 0, 18),
		position = UDim2.fromOffset(16, 62),
		parent = panel,
	})

	local message = Theme.label({
		text = "",
		textSize = 11,
		color = Theme.Colors.Muted,
		size = UDim2.new(1, -32, 0, 16),
		position = UDim2.fromOffset(16, 82),
		parent = panel,
	})

	Theme.create("Frame", {
		Size = UDim2.new(1, -32, 0, 1),
		Position = UDim2.fromOffset(16, 102),
		BackgroundColor3 = Theme.Colors.Stroke,
		BackgroundTransparency = 0.4,
		Parent = panel,
	})

	local content = Theme.create("ScrollingFrame", {
		Size = UDim2.new(1, -16, 1, -120),
		Position = UDim2.fromOffset(8, 110),
		BackgroundTransparency = 1,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 2,
		ScrollBarImageColor3 = Theme.Colors.Stroke,
		ScrollBarImageTransparency = 0.4,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		Parent = panel,
	})

	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 8)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = content

	local contentPadding = Instance.new("UIPadding")
	contentPadding.PaddingLeft = UDim.new(0, 8)
	contentPadding.PaddingRight = UDim.new(0, 12)
	contentPadding.PaddingTop = UDim.new(0, 4)
	contentPadding.PaddingBottom = UDim.new(0, 12)
	contentPadding.Parent = content

	local order = 0
	local function nextOrder()
		order += 1
		return order
	end

	local function sectionTitle(text)
		return Theme.label({
			text = text,
			textSize = 10,
			font = Theme.FontBold,
			color = Theme.Colors.Muted,
			size = UDim2.new(1, 0, 0, 16),
			layoutOrder = nextOrder(),
			parent = content,
		})
	end

	sectionTitle("ВЫДАТЬ ПРЕДМЕТ")

	local itemIdBox = Theme.textbox({
		placeholder = "id артефакта, например titan_heart",
		size = UDim2.new(1, 0, 0, 34),
		layoutOrder = nextOrder(),
		parent = content,
	})

	local equipButton = Theme.button({
		text = "надеть сразу: выкл",
		textSize = 11,
		textColor = Theme.Colors.Muted,
		size = UDim2.new(1, 0, 0, 28),
		color = Theme.Colors.Surface,
		layoutOrder = nextOrder(),
		parent = content,
	})

	equipButton.Activated:Connect(function()
		equipNext = not equipNext

		equipButton.Text = "надеть сразу: " .. (if equipNext then "вкл" else "выкл")
		equipButton.TextColor3 = if equipNext then Theme.Colors.Accent else Theme.Colors.Muted
		Theme.setBase(equipButton, if equipNext then Theme.Colors.AccentSoft else Theme.Colors.Surface)
	end)

	local giveItemButton = Theme.button({
		text = "Выдать предмет",
		textSize = 12,
		font = Theme.FontBold,
		size = UDim2.new(1, 0, 0, 34),
		color = Theme.Colors.AccentSoft,
		layoutOrder = nextOrder(),
		parent = content,
	})

	giveItemButton.Activated:Connect(function()
		local itemId = (string.gsub(itemIdBox.Text, "%s+", ""))

		if #itemId == 0 then
			showMessage("Укажи id предмета", false)
			return
		end

		invoke("giveItem", { itemId = itemId, equipped = equipNext })
	end)

	sectionTitle("ЭКОНОМИКА")

	local amountBox = Theme.textbox({
		placeholder = "сумма, например 1000",
		size = UDim2.new(1, 0, 0, 34),
		layoutOrder = nextOrder(),
		parent = content,
	})

	local quickRow = Theme.create("Frame", {
		Size = UDim2.new(1, 0, 0, 28),
		BackgroundTransparency = 1,
		LayoutOrder = nextOrder(),
		Parent = content,
	})

	local quickLayout = Instance.new("UIListLayout")
	quickLayout.FillDirection = Enum.FillDirection.Horizontal
	quickLayout.Padding = UDim.new(0, 6)
	quickLayout.SortOrder = Enum.SortOrder.LayoutOrder
	quickLayout.Parent = quickRow

	for index, amount in { 100, 1000, 10000, 100000 } do
		local quickButton = Theme.button({
			text = "+" .. formatNumber(amount),
			textSize = 11,
			size = UDim2.new(0.25, -5, 1, 0),
			layoutOrder = index,
			parent = quickRow,
		})

		quickButton.Activated:Connect(function()
			invoke("giveMoney", { amount = amount })
		end)
	end

	local giveMoneyButton = Theme.button({
		text = "Начислить Col",
		textSize = 12,
		font = Theme.FontBold,
		size = UDim2.new(1, 0, 0, 34),
		color = Theme.Colors.AccentSoft,
		layoutOrder = nextOrder(),
		parent = content,
	})

	giveMoneyButton.Activated:Connect(function()
		local amount = tonumber(amountBox.Text)

		if not amount then
			showMessage("Введи сумму числом", false)
			return
		end

		invoke("giveMoney", { amount = amount })
	end)

	sectionTitle("ПЕРСОНАЖ")

	local characterRow = Theme.create("Frame", {
		Size = UDim2.new(1, 0, 0, 30),
		BackgroundTransparency = 1,
		LayoutOrder = nextOrder(),
		Parent = content,
	})

	local characterLayout = Instance.new("UIListLayout")
	characterLayout.FillDirection = Enum.FillDirection.Horizontal
	characterLayout.Padding = UDim.new(0, 6)
	characterLayout.SortOrder = Enum.SortOrder.LayoutOrder
	characterLayout.Parent = characterRow

	local healButton = Theme.button({
		text = "Вылечить",
		textSize = 11,
		size = UDim2.new(0.5, -3, 1, 0),
		layoutOrder = 1,
		parent = characterRow,
	})

	healButton.Activated:Connect(function()
		invoke("heal")
	end)

	local killButton = Theme.button({
		text = "Убить",
		textSize = 11,
		textColor = Theme.Colors.Danger,
		size = UDim2.new(0.5, -3, 1, 0),
		layoutOrder = 2,
		parent = characterRow,
	})

	killButton.Activated:Connect(function()
		invoke("kill")
	end)

	local clearButton = Theme.button({
		text = "Очистить инвентарь",
		textSize = 11,
		textColor = Theme.Colors.Danger,
		size = UDim2.new(1, 0, 0, 28),
		color = Theme.Colors.Surface,
		layoutOrder = nextOrder(),
		parent = content,
	})

	clearButton.Activated:Connect(function()
		invoke("clearInventory")
	end)

	sectionTitle("ИНВЕНТАРЬ")

	local inventoryHolder = Theme.create("Frame", {
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = nextOrder(),
		Parent = content,
	})

	local inventoryLayout = Instance.new("UIListLayout")
	inventoryLayout.Padding = UDim.new(0, 6)
	inventoryLayout.SortOrder = Enum.SortOrder.LayoutOrder
	inventoryLayout.Parent = inventoryHolder

	local emptyLabel = Theme.label({
		text = "пусто",
		textSize = 11,
		color = Theme.Colors.Muted,
		size = UDim2.new(1, 0, 0, 18),
		layoutOrder = 0,
		parent = inventoryHolder,
	})

	showMessage = function(text, success)
		messageToken += 1
		local token = messageToken

		message.Text = text
		message.TextColor3 = if success then Theme.Colors.Success else Theme.Colors.Danger

		task.delay(4, function()
			if token == messageToken then
				message.Text = ""
			end
		end)
	end

	itemRow = function(item)
		local row = Theme.create("Frame", {
			Size = UDim2.new(1, 0, 0, 38),
			BackgroundColor3 = Theme.Colors.Surface,
			BackgroundTransparency = 0.25,
			LayoutOrder = nextOrder(),
			Parent = inventoryHolder,
		})
		Theme.corner(row, 8)
		Theme.stroke(row, Theme.Colors.Stroke, 1, 0.45)

		Theme.label({
			text = item.name,
			textSize = 12,
			truncate = Enum.TextTruncate.AtEnd,
			size = UDim2.new(1, -104, 0, 16),
			position = UDim2.fromOffset(10, 4),
			parent = row,
		})

		Theme.label({
			text = ("%s · %s"):format(item.rarity, string.sub(item.uid, 1, 8)),
			textSize = 9,
			color = Theme.Colors.Muted,
			size = UDim2.new(1, -104, 0, 12),
			position = UDim2.fromOffset(10, 21),
			parent = row,
		})

		local equip = Theme.button({
			text = if item.equipped then "снять" else "надеть",
			textSize = 11,
			size = UDim2.fromOffset(56, 24),
			anchor = Vector2.new(1, 0.5),
			position = UDim2.new(1, -36, 0.5, 0),
			color = if item.equipped then Theme.Colors.AccentSoft else Theme.Colors.Raised,
			parent = row,
		})

		equip.Activated:Connect(function()
			invoke("setEquipped", { uid = item.uid, equipped = not item.equipped })
		end)

		local remove = Theme.button({
			text = "×",
			textSize = 13,
			size = UDim2.fromOffset(26, 24),
			anchor = Vector2.new(1, 0.5),
			position = UDim2.new(1, -6, 0.5, 0),
			color = Theme.Colors.Raised,
			parent = row,
		})

		remove.Activated:Connect(function()
			invoke("removeItem", { uid = item.uid })
		end)
	end

	render = function(snapshot)
		if type(snapshot) ~= "table" then
			return
		end

		info.Text = ("HP %d/%d   |   Col %s   |   Этаж %d"):format(
			math.floor(snapshot.health or 0),
			math.floor(snapshot.maxHealth or 0),
			formatNumber(snapshot.gold or 0),
			math.floor(snapshot.floor or 1)
		)

		for _, child in inventoryHolder:GetChildren() do
			if child:IsA("Frame") then
				child:Destroy()
			end
		end

		local items = snapshot.items or {}
		emptyLabel.Visible = #items == 0

		for _, item in items do
			itemRow(item)
		end
	end

	invoke = function(action, args)
		if busy then
			return
		end

		busy = true
		local ok, result = pcall(function()
			return remote:InvokeServer(action, args)
		end)
		busy = false

		if not ok then
			showMessage("Сервер не ответил", false)
			return
		end

		if type(result) ~= "table" then
			showMessage("Некорректный ответ сервера", false)
			return
		end

		if result.state then
			render(result.state)
		end

		local text = result.message
		if type(text) ~= "string" or #text == 0 then
			text = if result.ok then "Готово" else "Отказано"
		end

		showMessage(text, result.ok == true)
	end

	local targetPosition = UDim2.new(1, -18, 1, -70)
	local hiddenPosition = UDim2.new(1, -18, 1, -54)

	local function setPanelVisible(isVisible)
		visible = isVisible

		if visible then
			panel.Visible = true
			panel.Position = hiddenPosition
			TweenService:Create(panel, Theme.Tween.Slow, { Position = targetPosition }):Play()
			invoke("state")
			return
		end

		TweenService:Create(panel, Theme.Tween.Fast, { Position = hiddenPosition }):Play()

		task.delay(0.15, function()
			if not visible then
				panel.Visible = false
			end
		end)
	end

	toggle.Activated:Connect(function()
		setPanelVisible(not visible)
	end)

	close.Activated:Connect(function()
		setPanelVisible(false)
	end)

	task.spawn(function()
		invoke("state")
	end)

	task.spawn(function()
		while gui.Parent do
			task.wait(5)
			if visible and not busy then
				invoke("state")
			end
		end
	end)

	return { gui = gui, panel = panel }
end

return Panel
