--!nonstrict

-- Окно магазина и сумки в стиле SAO HUD.
--  * Открывается подсказкой «Торговать» у ларька (ProximityPrompt ShopPrompt) — вкладки товаров + «Сумка».
--  * B (или тач-кнопка BAG) — только «Сумка» в любом месте: взять меч, надеть артефакт, выпить зелье.
--  * H (или тач-кнопка HEAL) — быстрое зелье лечения.
-- Все действия — запросы ShopRequest на сервер; клиент только показывает ответ и уведомление.
-- Money Bar обновляется сам: сервер шлёт MoneyChanged при списании.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Shop = require(Config:WaitForChild("Shop"))
local Weapons = require(Config:WaitForChild("Weapons"))
local Artifacts = require(Config:WaitForChild("Artifacts"))
local Economy = require(Config:WaitForChild("Economy"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Theme = require(script.Parent:WaitForChild("Admin"):WaitForChild("Theme"))

local player = Players.LocalPlayer

local ShopController = {}

local C = Theme.Colors
local GOLD = Color3.fromRGB(255, 215, 110)
local WINDOW_W, WINDOW_H = 700, 450
local TAB_W = 150
local BAG_TAB = "Bag"
local ACTION_BAG = "Shop_Bag"
local ACTION_HEAL = "Item_QuickHeal"

local CameraController
local request: RemoteFunction
local state = nil -- последний снимок сервера
local busy = false

local ui = {}
local view = {
	open = false,
	mode = "shop", -- "shop" (у ларька) | "bag" (сумка где угодно)
	shopId = "TownMerchant",
	anchor = nil :: BasePart?,
	tab = "Weapons",
}

---------------------------------------------------------------------------
-- Утилиты
---------------------------------------------------------------------------

local function formatNumber(n: number): string
	local s = tostring(math.floor(n + 0.5))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

local function sound(ok: boolean)
	local s = Instance.new("Sound")
	s.SoundId = if ok then "rbxasset://sounds/electronicpingshort.wav" else "rbxasset://sounds/clickfast.wav"
	s.Volume = if ok then 0.4 else 0.6
	SoundService:PlayLocalSound(s)
	task.delay(2, function()
		s:Destroy()
	end)
end

local function stackCount(itemId: string): number
	return state and state.stacks and state.stacks[itemId] or 0
end

local function ownsWeapon(weaponId: string): boolean
	return state ~= nil and table.find(state.ownedWeapons or {}, weaponId) ~= nil
end

local function artifactState(artifactId: string)
	return state and state.artifacts and state.artifacts[artifactId]
end

local function balance(): number
	local value = player:GetAttribute(Economy.Attribute)
	if type(value) == "number" then
		return value
	end
	return state and state.balance or 0
end

local function statLine(item): string
	if item.Kind == "Weapon" then
		local w = Weapons.get(item.WeaponId)
		local dmg = {}
		for _, hit in w.Combo do
			table.insert(dmg, tostring(hit.Damage))
		end
		return ("Урон %s · Дальность %s · Целей %d"):format(table.concat(dmg, "/"), tostring(w.Range), w.MaxTargets)
	elseif item.Kind == "Artifact" then
		local def = Artifacts.get(item.ArtifactId)
		if not def then
			return ""
		end
		local parts = {}
		local names = { MaxHealth = "HP", Defense = "Защита", WalkSpeed = "Скорость" }
		for stat, value in def.modifiers do
			table.insert(parts, ("+%s %s"):format(tostring(value), names[stat] or stat))
		end
		table.sort(parts)
		return table.concat(parts, " · ")
	elseif item.Kind == "Consumable" and item.Effect then
		local parts = {}
		if item.Effect.Heal then
			table.insert(parts, ("+%d HP"):format(item.Effect.Heal))
		end
		if item.Effect.Stamina then
			table.insert(parts, ("+%d выносливости"):format(item.Effect.Stamina))
		end
		return table.concat(parts, " · ")
	end
	return "Материал"
end

local function subtitleOf(item): string
	if item.Kind == "Weapon" then
		return ("Тир %d · одноручный меч"):format(Weapons.get(item.WeaponId).Tier)
	elseif item.Kind == "Artifact" then
		return "Снаряжение · " .. item.Rarity
	elseif item.Kind == "Consumable" then
		return "Расходник · " .. item.Rarity
	end
	return "Материал · " .. item.Rarity
end

---------------------------------------------------------------------------
-- Уведомления (низ экрана по центру, работают и при закрытом окне)
---------------------------------------------------------------------------

local function toast(text: string, ok: boolean)
	if not ui.toasts or not text or text == "" then
		return
	end
	local color = if ok then C.Success else C.Danger
	local pill = Theme.create("Frame", {
		BackgroundColor3 = C.Panel,
		BackgroundTransparency = 0.1,
		Size = UDim2.fromOffset(0, 34),
		AutomaticSize = Enum.AutomaticSize.X,
		LayoutOrder = math.floor(os.clock() * 1000),
		Parent = ui.toasts,
	})
	Theme.corner(pill, 8)
	local stroke = Theme.stroke(pill, color, 1, 0.3)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 14)
	pad.PaddingRight = UDim.new(0, 14)
	pad.Parent = pill
	local mark = Theme.label({
		text = if ok then "+" else "!",
		color = color,
		font = Theme.FontBold,
		textSize = 14,
		size = UDim2.fromOffset(18, 34),
		parent = pill,
	})
	local label = Theme.label({
		text = text,
		textSize = 14,
		font = Theme.FontBold,
		size = UDim2.fromOffset(0, 34),
		position = UDim2.fromOffset(22, 0),
		parent = pill,
	})
	label.AutomaticSize = Enum.AutomaticSize.X

	local children = {}
	for _, child in ui.toasts:GetChildren() do
		if child:IsA("Frame") then
			table.insert(children, child)
		end
	end
	if #children > 4 then
		table.sort(children, function(a, b)
			return a.LayoutOrder < b.LayoutOrder
		end)
		children[1]:Destroy()
	end

	task.delay(2.2, function()
		if not pill.Parent then
			return
		end
		local info = TweenInfo.new(0.35)
		TweenService:Create(pill, info, { BackgroundTransparency = 1 }):Play()
		TweenService:Create(stroke, info, { Transparency = 1 }):Play()
		TweenService:Create(mark, info, { TextTransparency = 1 }):Play()
		TweenService:Create(label, info, { TextTransparency = 1 }):Play()
		task.delay(0.4, function()
			pill:Destroy()
		end)
	end)
end

---------------------------------------------------------------------------
-- Сеть
---------------------------------------------------------------------------

local refresh -- forward

local function updateQuickHeal()
	local total = 0
	for _, item in Shop.Items do
		if item.Kind == "Consumable" and item.Effect and item.Effect.Heal then
			total += stackCount(item.Id)
		end
	end
	ContextActionService:SetTitle(ACTION_HEAL, "HEAL " .. total)
end

local function invoke(action: string, args, silent: boolean?)
	if busy then
		return nil
	end
	busy = true
	local ok, result = pcall(request.InvokeServer, request, action, args)
	busy = false

	if not ok or type(result) ~= "table" then
		if not silent then
			toast("Нет связи с сервером", false)
		end
		return nil
	end
	if type(result.state) == "table" then
		state = result.state
	end
	if not silent then
		toast(result.message, result.ok == true)
		sound(result.ok == true)
	end
	updateQuickHeal()
	if view.open then
		refresh()
	end
	return result
end

---------------------------------------------------------------------------
-- Построение окна
---------------------------------------------------------------------------

local function button(props)
	local b = Theme.button({
		text = props.text,
		size = props.size or UDim2.fromOffset(110, 30),
		position = props.position,
		anchor = props.anchor,
		color = props.color,
		strokeColor = props.strokeColor,
		textColor = props.textColor,
		font = Theme.FontBold,
		textSize = props.textSize or 12,
		layoutOrder = props.layoutOrder,
		parent = props.parent,
	})
	if props.onClick then
		b.Activated:Connect(props.onClick)
	end
	return b
end

local function badge(parent, text: string, color: Color3, position: UDim2)
	local f = Theme.create("Frame", {
		BackgroundColor3 = color,
		BackgroundTransparency = 0.82,
		Size = UDim2.fromOffset(110, 30),
		AnchorPoint = Vector2.new(1, 0),
		Position = position,
		Parent = parent,
	})
	Theme.corner(f, 8)
	Theme.stroke(f, color, 1, 0.4)
	Theme.label({
		text = text,
		color = color,
		font = Theme.FontBold,
		textSize = 12,
		align = Enum.TextXAlignment.Center,
		size = UDim2.fromScale(1, 1),
		parent = f,
	})
	return f
end

local function build()
	local gui = Theme.create("ScreenGui", {
		Name = "ShopGui",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 5,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	})

	-- Уведомления
	local toasts = Theme.create("Frame", {
		Name = "Toasts",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -28), -- низ по центру, под окном
		Size = UDim2.fromOffset(600, 200),
		ZIndex = 10, -- поверх окна
		Parent = gui,
	})
	local tl = Instance.new("UIListLayout")
	tl.HorizontalAlignment = Enum.HorizontalAlignment.Center
	tl.VerticalAlignment = Enum.VerticalAlignment.Bottom
	tl.SortOrder = Enum.SortOrder.LayoutOrder
	tl.Padding = UDim.new(0, 6)
	tl.Parent = toasts
	ui.toasts = toasts

	-- Окно
	local window = Theme.create("Frame", {
		Name = "Window",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.52),
		Size = UDim2.fromOffset(WINDOW_W, WINDOW_H),
		BackgroundColor3 = C.Panel,
		BackgroundTransparency = 0.06,
		Visible = false,
		Parent = gui,
	})
	Theme.corner(window, 10)
	Theme.stroke(window, C.Accent, 1, 0.55)
	local scale = Instance.new("UIScale")
	scale.Parent = window
	ui.window, ui.scale = window, scale

	-- SAO-акцент сверху
	local accent = Theme.create("Frame", {
		BackgroundColor3 = C.Accent,
		Size = UDim2.new(1, -20, 0, 2),
		Position = UDim2.fromOffset(10, 0),
		Parent = window,
	})
	local grad = Instance.new("UIGradient")
	grad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.5, 0),
		NumberSequenceKeypoint.new(1, 1),
	})
	grad.Parent = accent

	-- Шапка
	ui.title = Theme.label({
		text = "ОРУЖЕЙНАЯ ЛАВКА",
		font = Theme.FontBold,
		textSize = 18,
		position = UDim2.fromOffset(20, 12),
		size = UDim2.new(1, -300, 0, 22),
		parent = window,
	})
	ui.subtitle = Theme.label({
		text = "",
		color = C.Muted,
		textSize = 12,
		position = UDim2.fromOffset(20, 34),
		size = UDim2.new(1, -300, 0, 16),
		parent = window,
	})

	local money = Theme.create("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -60, 0, 14),
		Size = UDim2.fromOffset(170, 32),
		BackgroundColor3 = C.Surface,
		Parent = window,
	})
	Theme.corner(money, 8)
	Theme.stroke(money, GOLD, 1, 0.6)
	Theme.label({
		text = Economy.CurrencyName:upper(),
		color = GOLD,
		font = Theme.FontBold,
		textSize = 12,
		position = UDim2.fromOffset(12, 0),
		size = UDim2.new(0, 40, 1, 0),
		parent = money,
	})
	ui.balance = Theme.label({
		text = "0",
		font = Theme.FontBold,
		textSize = 16,
		align = Enum.TextXAlignment.Right,
		position = UDim2.fromOffset(50, 0),
		size = UDim2.new(1, -62, 1, 0),
		parent = money,
	})

	button({
		text = "X",
		textSize = 14,
		size = UDim2.fromOffset(34, 32),
		anchor = Vector2.new(1, 0),
		position = UDim2.new(1, -16, 0, 14),
		parent = window,
		onClick = function()
			ShopController.close()
		end,
	})

	-- Вкладки
	local tabs = Theme.create("Frame", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(16, 64),
		Size = UDim2.new(0, TAB_W - 16, 1, -100),
		Parent = window,
	})
	local tabLayout = Instance.new("UIListLayout")
	tabLayout.Padding = UDim.new(0, 6)
	tabLayout.SortOrder = Enum.SortOrder.LayoutOrder
	tabLayout.Parent = tabs
	ui.tabButtons = {}

	local function addTab(id: string, title: string, order: number)
		local b = button({
			text = title,
			size = UDim2.new(1, 0, 0, 36),
			layoutOrder = order,
			parent = tabs,
			onClick = function()
				view.tab = id
				refresh()
			end,
		})
		b.TextXAlignment = Enum.TextXAlignment.Left
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0, 14)
		pad.Parent = b
		ui.tabButtons[id] = b
	end
	for i, category in Shop.Categories do
		addTab(category.Id, category.Title, i)
	end
	addTab(BAG_TAB, "Сумка", 100)

	-- Список
	local list = Theme.create("ScrollingFrame", {
		Position = UDim2.fromOffset(TAB_W + 8, 64),
		Size = UDim2.new(1, -TAB_W - 24, 1, -100),
		BackgroundTransparency = 1,
		ScrollBarThickness = 4,
		ScrollBarImageColor3 = C.Accent,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		Parent = window,
	})
	local listLayout = Instance.new("UIListLayout")
	listLayout.Padding = UDim.new(0, 8)
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Parent = list
	local listPad = Instance.new("UIPadding")
	listPad.PaddingRight = UDim.new(0, 8)
	listPad.PaddingBottom = UDim.new(0, 8)
	listPad.Parent = list
	ui.list = list

	ui.hint = Theme.label({
		text = "",
		color = C.Muted,
		textSize = 11,
		position = UDim2.new(0, 20, 1, -28),
		size = UDim2.new(1, -40, 0, 18),
		parent = window,
	})

	gui.Parent = player:WaitForChild("PlayerGui")
	ui.gui = gui

	local function rescale()
		local camera = workspace.CurrentCamera
		if not camera then
			return
		end
		local vp = camera.ViewportSize
		scale.Scale = math.clamp(math.min((vp.X - 24) / WINDOW_W, (vp.Y - 72) / WINDOW_H), 0.45, 1)
	end
	rescale()
	workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(rescale)
end

---------------------------------------------------------------------------
-- Карточки
---------------------------------------------------------------------------

-- reserve — ширина правой зоны под цену/кнопки (текст слева не заезжает под неё).
local function card(item, order: number, reserve: number)
	local rarity = Shop.RarityColors[item.Rarity] or C.Text
	local frame = Theme.create("Frame", {
		BackgroundColor3 = C.Surface,
		Size = UDim2.new(1, 0, 0, 78),
		LayoutOrder = order,
		Parent = ui.list,
	})
	Theme.corner(frame, 8)
	Theme.stroke(frame, C.Stroke, 1, 0.3)
	Theme.create("Frame", {
		BackgroundColor3 = rarity,
		Size = UDim2.new(0, 3, 1, -16),
		Position = UDim2.fromOffset(6, 8),
		Parent = frame,
	})
	Theme.label({
		text = Shop.displayName(item),
		color = rarity,
		font = Theme.FontBold,
		textSize = 15,
		position = UDim2.fromOffset(18, 8),
		size = UDim2.new(1, -250, 0, 20),
		truncate = Enum.TextTruncate.AtEnd,
		parent = frame,
	})
	Theme.label({
		text = subtitleOf(item),
		color = C.Muted,
		textSize = 11,
		position = UDim2.fromOffset(18, 27),
		size = UDim2.new(1, -250, 0, 14),
		parent = frame,
	})
	Theme.label({
		text = Shop.description(item),
		color = C.Text,
		textSize = 12,
		position = UDim2.fromOffset(18, 42),
		size = UDim2.new(1, -18 - reserve, 0, 16),
		truncate = Enum.TextTruncate.AtEnd,
		parent = frame,
	})
	Theme.label({
		text = statLine(item),
		color = C.Accent,
		textSize = 12,
		font = Theme.FontBold,
		position = UDim2.fromOffset(18, 58),
		size = UDim2.new(1, -18 - reserve, 0, 14),
		parent = frame,
	})
	return frame
end

local function priceLabel(frame, text: string, color: Color3?)
	Theme.label({
		text = text,
		color = color or GOLD,
		font = Theme.FontBold,
		textSize = 14,
		align = Enum.TextXAlignment.Right,
		anchor = Vector2.new(1, 0),
		position = UDim2.new(1, -12, 0, 8),
		size = UDim2.fromOffset(220, 20),
		parent = frame,
	})
end

local BUY_COLOR = Color3.fromRGB(60, 52, 26)
local USE_COLOR = Color3.fromRGB(26, 60, 44)

local function buyButton(frame, item, qty: number, position: UDim2, width: number?)
	local affordable = balance() >= item.Price * qty
	button({
		text = if qty > 1 then ("КУПИТЬ ×%d"):format(qty) else "КУПИТЬ",
		size = UDim2.fromOffset(width or 110, 30),
		anchor = Vector2.new(1, 0),
		position = position,
		color = if affordable then BUY_COLOR else C.Raised,
		strokeColor = if affordable then GOLD else C.Stroke,
		textColor = if affordable then GOLD else C.Muted,
		parent = frame,
		onClick = function()
			invoke("Buy", { itemId = item.Id, qty = qty })
		end,
	})
end

local ROW1 = UDim2.new(1, -12, 0, 38)
local ROW1_LEFT = UDim2.new(1, -128, 0, 38)

local function renderWeapon(item, order: number, inBag: boolean)
	local frame = card(item, order, 132)
	local equipped = state and state.equippedWeapon == item.WeaponId
	if equipped then
		priceLabel(frame, "ЭКИПИРОВАНО", C.Success)
		badge(frame, "В РУКАХ", C.Success, ROW1)
	elseif ownsWeapon(item.WeaponId) then
		priceLabel(frame, "КУПЛЕНО", C.Muted)
		button({
			text = "ВЗЯТЬ В РУКИ",
			anchor = Vector2.new(1, 0),
			position = ROW1,
			color = C.AccentSoft,
			strokeColor = C.Accent,
			parent = frame,
			onClick = function()
				invoke("EquipWeapon", { weaponId = item.WeaponId })
			end,
		})
	elseif not inBag then
		priceLabel(frame, ("%s %s"):format(formatNumber(item.Price), Economy.CurrencyName))
		buyButton(frame, item, 1, ROW1)
	end
end

local function renderArtifact(item, order: number, inBag: boolean)
	local frame = card(item, order, 132)
	local owned = artifactState(item.ArtifactId)
	if owned then
		priceLabel(frame, if owned.equipped then "НАДЕТО" else "В СУМКЕ", if owned.equipped then C.Success else C.Muted)
		button({
			text = if owned.equipped then "СНЯТЬ" else "НАДЕТЬ",
			anchor = Vector2.new(1, 0),
			position = ROW1,
			color = if owned.equipped then C.Raised else C.AccentSoft,
			strokeColor = if owned.equipped then C.Stroke else C.Accent,
			parent = frame,
			onClick = function()
				invoke("ToggleArtifact", { artifactId = item.ArtifactId })
			end,
		})
	elseif not inBag then
		priceLabel(frame, ("%s %s"):format(formatNumber(item.Price), Economy.CurrencyName))
		buyButton(frame, item, 1, ROW1)
	end
end

local function renderStack(item, order: number, inBag: boolean)
	local have = stackCount(item.Id)
	local reserve = if inBag then 132 elseif item.Kind == "Consumable" and have > 0 then 290 else 172
	local frame = card(item, order, reserve)
	local limit = Shop.maxStack(item)
	if inBag then
		priceLabel(frame, ("×%d"):format(have), C.Text)
	else
		priceLabel(frame, ("%s %s / шт. · в сумке %d/%d"):format(formatNumber(item.Price), Economy.CurrencyName, have, limit))
	end

	if item.Kind == "Consumable" and have > 0 then
		button({
			text = "ИСПОЛЬЗОВАТЬ",
			size = UDim2.fromOffset(110, 30),
			anchor = Vector2.new(1, 0),
			position = if inBag then ROW1 else UDim2.new(1, -168, 0, 38),
			color = USE_COLOR,
			strokeColor = C.Success,
			textColor = C.Success,
			parent = frame,
			onClick = function()
				invoke("UseItem", { itemId = item.Id })
			end,
		})
	end
	if not inBag then
		buyButton(frame, item, 1, UDim2.new(1, -90, 0, 38), 72)
		buyButton(frame, item, Shop.MaxBulk, ROW1, 72)
	end
end

local function render(item, order: number, inBag: boolean)
	if item.Kind == "Weapon" then
		renderWeapon(item, order, inBag)
	elseif item.Kind == "Artifact" then
		renderArtifact(item, order, inBag)
	else
		renderStack(item, order, inBag)
	end
end

local function section(text: string, order: number)
	Theme.label({
		text = text,
		color = C.Muted,
		font = Theme.FontBold,
		textSize = 12,
		size = UDim2.new(1, 0, 0, 20),
		layoutOrder = order,
		parent = ui.list,
	})
end

function refresh()
	if not ui.list then
		return
	end
	for _, child in ui.list:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end

	ui.balance.Text = formatNumber(balance())

	-- Вкладки: в режиме «сумка» товаров нет.
	for id, b in ui.tabButtons do
		b.Visible = view.mode == "shop" or id == BAG_TAB
		local active = id == view.tab
		Theme.setBase(b, if active then C.AccentSoft else C.Raised)
		b.TextColor3 = if active then C.Text else C.Muted
	end

	if not state then
		section("Загрузка…", 1)
		return
	end

	if view.tab == BAG_TAB then
		local order = 0
		local function nextOrder()
			order += 1
			return order
		end
		section("ОРУЖИЕ", nextOrder())
		for _, item in Shop.Items do
			if item.Kind == "Weapon" and ownsWeapon(item.WeaponId) then
				render(item, nextOrder(), true)
			end
		end
		local anyGear = false
		for _, item in Shop.Items do
			if item.Kind == "Artifact" and artifactState(item.ArtifactId) then
				if not anyGear then
					section("СНАРЯЖЕНИЕ", nextOrder())
					anyGear = true
				end
				render(item, nextOrder(), true)
			end
		end
		local anyStack = false
		for _, item in Shop.Items do
			if Shop.isStackable(item) and stackCount(item.Id) > 0 then
				if not anyStack then
					section("РАСХОДНИКИ И МАТЕРИАЛЫ", nextOrder())
					anyStack = true
				end
				render(item, nextOrder(), true)
			end
		end
		if not anyGear and not anyStack then
			section("Больше в сумке ничего нет — загляните в лавку на площади.", nextOrder())
		end
	else
		for i, item in Shop.Items do
			if item.Category == view.tab then
				render(item, i, false)
			end
		end
	end
	ui.list.CanvasPosition = Vector2.zero
end

---------------------------------------------------------------------------
-- Открыть / закрыть
---------------------------------------------------------------------------

local function setHeader()
	if view.mode == "shop" then
		local stall = Shop.Stalls[view.shopId] or Shop.Stalls.TownMerchant
		ui.title.Text = stall.Title
		ui.subtitle.Text = stall.Subtitle
		ui.hint.Text = "Цены в Col · покупка только у прилавка · H — быстрое зелье · B — сумка"
	else
		ui.title.Text = "СУМКА"
		ui.subtitle.Text = "Купленное оружие, снаряжение и расходники"
		ui.hint.Text = "Покупать — у Оружейной лавки на площади · H — быстрое зелье · B — закрыть"
	end
end

function ShopController.open(mode: string, shopId: string?, anchor: BasePart?)
	view.mode = mode
	view.shopId = shopId or view.shopId
	view.anchor = anchor
	if mode == "bag" then
		view.tab = BAG_TAB
	elseif view.tab == BAG_TAB or not view.open then
		view.tab = Shop.Categories[1].Id
	end
	view.open = true

	if CameraController and CameraController.isShiftLock() then
		CameraController.setShiftLock(false)
	end

	setHeader()
	ui.window.Visible = true
	local target = ui.scale.Scale
	ui.scale.Scale = target * 0.94
	TweenService:Create(ui.scale, Theme.Tween.Slow, { Scale = target }):Play()
	refresh()
	task.spawn(invoke, "GetState", nil, true)
end

function ShopController.close()
	view.open = false
	view.anchor = nil
	if ui.window then
		ui.window.Visible = false
	end
end

function ShopController.isOpen(): boolean
	return view.open
end

---------------------------------------------------------------------------
-- Быстрое зелье
---------------------------------------------------------------------------

local function quickHeal()
	if not state then
		return
	end
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return
	end
	local missing = humanoid.MaxHealth - humanoid.Health

	-- Самое слабое зелье, которого хватает на недостающее HP; иначе самое сильное.
	local potions = {}
	for _, item in Shop.Items do
		if item.Kind == "Consumable" and item.Effect and item.Effect.Heal and stackCount(item.Id) > 0 then
			table.insert(potions, item)
		end
	end
	if #potions == 0 then
		toast("Нет зелий лечения", false)
		sound(false)
		return
	end
	table.sort(potions, function(a, b)
		return a.Effect.Heal < b.Effect.Heal
	end)
	local pick = potions[#potions]
	for _, item in potions do
		if item.Effect.Heal >= missing then
			pick = item
			break
		end
	end
	invoke("UseItem", { itemId = pick.Id })
end

---------------------------------------------------------------------------
-- Инициализация
---------------------------------------------------------------------------

function ShopController.init(_combatClient, cameraController)
	CameraController = cameraController
	request = Remotes.getFunction(Remotes.FunctionNames.ShopRequest)
	build()

	-- Подсказка «Торговать» у ларька (создаёт сервер).
	ProximityPromptService.PromptTriggered:Connect(function(prompt, who)
		if who ~= player or prompt.Name ~= Shop.PromptName then
			return
		end
		local anchor = prompt.Parent
		ShopController.open("shop", prompt:GetAttribute(Shop.ShopIdAttribute), if anchor and anchor:IsA("BasePart") then anchor else nil)
	end)

	ContextActionService:BindAction(ACTION_BAG, function(_, inputState)
		if inputState == Enum.UserInputState.Begin then
			if view.open then
				ShopController.close()
			else
				ShopController.open("bag")
			end
		end
		return Enum.ContextActionResult.Sink
	end, true, Enum.KeyCode.B)
	ContextActionService:BindAction(ACTION_HEAL, function(_, inputState)
		if inputState == Enum.UserInputState.Begin then
			quickHeal()
		end
		return Enum.ContextActionResult.Sink
	end, true, Enum.KeyCode.H, Enum.KeyCode.DPadUp)
	ContextActionService:SetTitle(ACTION_BAG, "BAG")
	ContextActionService:SetPosition(ACTION_BAG, UDim2.new(1, -300, 1, -150))
	ContextActionService:SetPosition(ACTION_HEAL, UDim2.new(1, -165, 1, -270))
	updateQuickHeal()

	-- Баланс в шапке окна — вместе с Money Bar.
	player:GetAttributeChangedSignal(Economy.Attribute):Connect(function()
		if view.open and ui.balance then
			ui.balance.Text = formatNumber(balance())
		end
	end)

	-- Закрыть окно лавки, если отошли или умерли.
	RunService.Heartbeat:Connect(function()
		if not view.open then
			return
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not root or not humanoid or humanoid.Health <= 0 then
			ShopController.close()
		elseif view.mode == "shop" and view.anchor and (view.anchor.Position - root.Position).Magnitude > Shop.CloseDistance then
			ShopController.close()
			toast("Вы отошли от лавки", false)
		end
	end)

	-- Стартовый снимок (профиль может грузиться пару секунд).
	task.spawn(function()
		for _ = 1, 10 do
			local result = invoke("GetState", nil, true)
			if result and result.ok then
				return
			end
			task.wait(1.5)
		end
	end)
end

return ShopController
