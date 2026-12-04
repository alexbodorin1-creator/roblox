--!nonstrict

-- Окно магазина и сумки в игровом стиле: объёмная тёмная рамка, золотая лента-баннер с заголовком,
-- круглая кнопка закрытия, сетка слотов с объёмной кнопкой в каждом слоте и компактная полоса характеристик.
--  * Открывается подсказкой «Открыть лавку» ([E] / тап) у торговца (ProximityPrompt ShopPrompt).
--  * B (или тач-кнопка BAG) — та же оболочка в режиме «Сумка» где угодно: взять меч, надеть артефакт, выпить зелье.
--  * H (или тач-кнопка HEAL) — быстрое зелье лечения.
--  * Закрыть: круглая кнопка X, Esc, клик по затемнению, ButtonB геймпада; окно закрывается и само, если отойти.
-- Курсор: у окна тег ReleaseCursor — пока оно видно, CameraController держит MouseBehavior.Default,
-- после закрытия возвращает боевой режим (Shift-Lock), если он был включён.
-- Все действия — запросы ShopRequest на сервер; клиент только показывает ответ.
--
-- Раскладка (960×660, вписывается в экран через UIScale, пропорции — UIAspectRatioConstraint):
--   лента-баннер над верхней кромкой · ряд вкладок + баланс · сетка слотов 5 колонок (UIGridLayout,
--   ячейки в долях ширины + UIAspectRatioConstraint) · полоса характеристик выбранного предмета.

local CollectionService = game:GetService("CollectionService")
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Shop = require(Config:WaitForChild("Shop"))
local Weapons = require(Config:WaitForChild("Weapons"))
local Artifacts = require(Config:WaitForChild("Artifacts"))
local Economy = require(Config:WaitForChild("Economy"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Hitbox = require(Shared:WaitForChild("Util"):WaitForChild("Hitbox"))

local player = Players.LocalPlayer

local ShopController = {}

---------------------------------------------------------------------------
-- Палитра (графит, тёплое золото/бронза COL, крем; терракота и изумруд — как в городе)
---------------------------------------------------------------------------

local rgb = Color3.fromHex

local T = {
	Outline = rgb("#06070A"), -- тёмный контур всех объёмных деталей
	Frame = rgb("#151922"), -- массивная внешняя рамка
	FrameLip = rgb("#0B0D12"), -- нижняя грань рамки (объём)
	Bevel = rgb("#2A3040"), -- светлая фаска по верхней кромке рамки
	Rim = rgb("#7A5C2E"), -- бронзовый кант внутри рамки
	Panel = rgb("#1C202B"), -- поле внутри рамки
	Slot = rgb("#252A3A"),
	SlotHover = rgb("#2D3346"),
	Inset = rgb("#11141B"),
	Gold = rgb("#D4A853"),
	GoldLip = rgb("#97732F"),
	GoldDeep = rgb("#6E5222"),
	GoldHover = rgb("#E2B964"),
	GoldText = rgb("#2A1D10"),
	Cream = rgb("#F3EFE6"),
	Muted = rgb("#8E98B2"),
	Emerald = rgb("#3F9466"),
	EmeraldLip = rgb("#2A6847"),
	EmeraldHover = rgb("#4AA674"),
	Terracotta = rgb("#B4513F"),
	TerracottaLip = rgb("#7E3329"),
	TerracottaHover = rgb("#C8604C"),
	Poor = rgb("#3A2C31"), -- кнопка «не хватает Col»
	PoorLip = rgb("#261C20"),
	PoorText = rgb("#C98F8F"),
	Success = rgb("#6FBF8E"),
	Dim = rgb("#07080B"),
}

local FAMILY = "rbxasset://fonts/families/Montserrat.json"
local F = {
	SemiBold = Font.new(FAMILY, Enum.FontWeight.SemiBold),
	Bold = Font.new(FAMILY, Enum.FontWeight.Bold),
	ExtraBold = Font.new(FAMILY, Enum.FontWeight.ExtraBold),
	Black = Font.new(FAMILY, Enum.FontWeight.Heavy),
}

local WINDOW_W, WINDOW_H = 960, 660
local BORDER = 14 -- толщина массивной рамки
local COLUMNS = 5
local GRID_GAP = 12
local SLOT_ASPECT = 0.82 -- ширина / высота слота
local GRID_TOP = 96 -- отступ сетки от верха поля (под баннером и вкладками)
local INFO_H = 84 -- высота полосы характеристик
local BAG_TAB = "Bag"
local ACTION_BAG = "Shop_Bag"
local ACTION_HEAL = "Item_QuickHeal"
local ACTION_CLOSE = "Shop_Close"
local TWEEN = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local request: RemoteFunction
local state = nil -- последний снимок сервера
local busy = false

local ui = {}
local view = {
	open = false,
	mode = "shop", -- "shop" (у торговца) | "bag" (сумка где угодно)
	shopId = "TownMerchant",
	anchor = nil :: BasePart?,
	tab = "Weapons",
	selected = nil :: string?, -- Id товара в полосе характеристик
}

---------------------------------------------------------------------------
-- Конструкторы
---------------------------------------------------------------------------

local function new(class: string, props)
	local inst = Instance.new(class)
	local parent = props.Parent
	props.Parent = nil
	for k, v in props do
		inst[k] = v
	end
	if parent then
		inst.Parent = parent
	end
	return inst
end

local function corner(parent, r: number)
	return new("UICorner", { CornerRadius = UDim.new(0, r), Parent = parent })
end

local function stroke(parent, color: Color3, thickness: number?)
	return new("UIStroke", {
		Color = color,
		Thickness = thickness or 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Parent = parent,
	})
end

local function padding(parent, l: number, t: number?, r: number?, b: number?)
	return new("UIPadding", {
		PaddingLeft = UDim.new(0, l),
		PaddingTop = UDim.new(0, t or l),
		PaddingRight = UDim.new(0, r or l),
		PaddingBottom = UDim.new(0, b or t or l),
		Parent = parent,
	})
end

local function text(props)
	return new("TextLabel", {
		Name = props.name or "Text",
		BackgroundTransparency = 1,
		Text = props.text or "",
		TextColor3 = props.color or T.Cream,
		FontFace = props.font or F.Bold,
		TextSize = props.size or 14,
		TextXAlignment = props.align or Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
		TextTruncate = props.truncate or Enum.TextTruncate.None,
		Size = props.frame or UDim2.new(1, 0, 0, (props.size or 14) + 6),
		Position = props.position or UDim2.new(),
		AnchorPoint = props.anchor or Vector2.zero,
		AutomaticSize = props.auto or Enum.AutomaticSize.None,
		LayoutOrder = props.order or 0,
		ZIndex = props.z or 1,
		Parent = props.parent,
	})
end

local function hlist(parent, gap: number, align)
	return new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		HorizontalAlignment = align or Enum.HorizontalAlignment.Left,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, gap),
		Parent = parent,
	})
end

-- Монета Col: золотой круг с тёмным контуром и внутренним кольцом.
local function coin(parent, size: number, order: number?)
	local c = new("Frame", {
		Name = "Coin",
		BackgroundColor3 = T.Gold,
		Size = UDim2.fromOffset(size, size),
		LayoutOrder = order or 0,
		Parent = parent,
	})
	new("UICorner", { CornerRadius = UDim.new(1, 0), Parent = c })
	stroke(c, T.Outline, 1.5)
	local ring = new("Frame", {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.52, 0.52),
		Parent = c,
	})
	new("UICorner", { CornerRadius = UDim.new(1, 0), Parent = ring })
	stroke(ring, T.GoldLip, math.max(1, size / 9))
	return c
end

-- Объёмная плашка: нижняя грань (корень, цвет lip) + лицевая часть сверху, общий тёмный контур.
-- Возвращает (корень, лицевая часть). Содержимое кладётся на лицевую часть.
local function plate(parent, class: string, props)
	local lip = props.lip or 4
	local radius = props.radius or UDim.new(0, 8)
	if type(radius) == "number" then
		radius = UDim.new(0, radius)
	end
	local root = new(class, {
		Name = props.name or "Plate",
		BackgroundColor3 = props.lipColor,
		Size = props.size,
		Position = props.position or UDim2.new(),
		AnchorPoint = props.anchor or Vector2.zero,
		LayoutOrder = props.order or 0,
		ZIndex = props.z or 1,
		Parent = parent,
	})
	if class == "TextButton" then
		root.AutoButtonColor = false
		root.Text = ""
	end
	new("UICorner", { CornerRadius = radius, Parent = root })
	stroke(root, T.Outline, props.outline or 2)
	local face = new("Frame", {
		Name = "Face",
		BackgroundColor3 = props.color,
		Size = UDim2.new(1, 0, 1, -lip),
		ZIndex = props.z or 1,
		Parent = root,
	})
	new("UICorner", { CornerRadius = radius, Parent = face })
	return root, face
end

-- Кнопка-плашка: лицевая часть светлеет при наведении и «проседает» при нажатии.
-- Без onClick кнопка неактивна (статус: «В РУКАХ», «СУМКА ПОЛНА»).
local function plateButton(parent, props, onClick)
	local root, face = plate(parent, "TextButton", props)
	local lip = props.lip or 4
	local base = props.color
	if onClick then
		root.MouseEnter:Connect(function()
			TweenService:Create(face, TWEEN, { BackgroundColor3 = props.hover or base }):Play()
		end)
		root.MouseLeave:Connect(function()
			TweenService:Create(face, TWEEN, { BackgroundColor3 = base, Position = UDim2.new() }):Play()
		end)
		root.MouseButton1Down:Connect(function()
			TweenService:Create(face, TWEEN, { Position = UDim2.fromOffset(0, lip - 1) }):Play()
		end)
		root.MouseButton1Up:Connect(function()
			TweenService:Create(face, TWEEN, { Position = UDim2.new() }):Play()
		end)
		root.Activated:Connect(onClick)
	else
		root.Active = false
	end
	return root, face
end

local function formatNumber(n: number): string
	local s = tostring(math.floor(n + 0.5))
	local out = s:reverse():gsub("(%d%d%d)", "%1 "):reverse()
	return (out:gsub("^ ", ""))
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

---------------------------------------------------------------------------
-- Данные
---------------------------------------------------------------------------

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

local function owned(item): boolean
	if item.Kind == "Weapon" then
		return ownsWeapon(item.WeaponId)
	elseif item.Kind == "Artifact" then
		return artifactState(item.ArtifactId) ~= nil
	end
	return stackCount(item.Id) > 0
end

local function rarityColor(item): Color3
	return Shop.RarityColors[item.Rarity] or T.Muted
end

local function categoryOf(id: string)
	for _, c in Shop.Categories do
		if c.Id == id then
			return c
		end
	end
	return nil
end

-- Товары текущей вкладки (в «Сумке» — только то, что есть у игрока).
local function visibleItems(): { any }
	local list = {}
	if view.tab == BAG_TAB then
		for _, item in Shop.Items do
			if owned(item) then
				table.insert(list, item)
			end
		end
		return list
	end
	local cat = categoryOf(view.tab)
	local include = { [view.tab] = true }
	for _, extra in (cat and cat.Include or {}) do
		include[extra] = true
	end
	for _, item in Shop.Items do
		if include[item.Category] then
			table.insert(list, item)
		end
	end
	return list
end

local STAT_NAMES = { MaxHealth = "HP", Defense = "Защита", WalkSpeed = "Скорость" }

-- Короткие «чипы» характеристик для полосы снизу (без прогресс-баров).
local function chipsOf(item): { string }
	local chips = {}
	if item.Kind == "Weapon" then
		local w = Weapons.get(item.WeaponId)
		local dmg, recovery = {}, 0
		for _, hit in w.Combo do
			table.insert(dmg, tostring(hit.Damage))
			recovery += hit.Recovery
		end
		table.insert(chips, "Урон " .. table.concat(dmg, "·"))
		table.insert(chips, ("Темп %.2f с"):format(recovery / #w.Combo))
		table.insert(chips, ("Дальность %.1f"):format(Hitbox.weaponRange(w)))
		table.insert(chips, ("Целей %d"):format(w.MaxTargets))
	elseif item.Kind == "Artifact" then
		local def = Artifacts.get(item.ArtifactId)
		local keys = {}
		for stat in (def and def.modifiers or {}) do
			table.insert(keys, stat)
		end
		table.sort(keys)
		for _, stat in keys do
			table.insert(chips, ("+%s %s"):format(tostring(def.modifiers[stat]), STAT_NAMES[stat] or stat))
		end
	elseif item.Kind == "Consumable" and item.Effect then
		if item.Effect.Heal then
			table.insert(chips, ("+%d HP"):format(item.Effect.Heal))
		end
		if item.Effect.Stamina then
			table.insert(chips, ("+%d выносливости"):format(item.Effect.Stamina))
		end
	end
	if Shop.isStackable(item) then
		table.insert(chips, ("В сумке %d/%d"):format(stackCount(item.Id), Shop.maxStack(item)))
	end
	return chips
end

---------------------------------------------------------------------------
-- Превью предмета: меч — 3D в ViewportFrame, остальное — простые силуэты
---------------------------------------------------------------------------

local function swordModel(look): Model
	local m = Instance.new("Model")
	local template
	local id = look and look.ModelAssetId
	if type(id) == "number" and id > 0 then
		local folder = ReplicatedStorage:FindFirstChild("WeaponModels")
		template = folder and folder:FindFirstChild(tostring(id))
	end
	if template then
		for _, src in template:GetChildren() do
			if src:IsA("BasePart") then
				local p = src:Clone()
				p.Anchored = true
				if p.Name == "Glow" or p.Name == "Glow2" then
					p.Material = Enum.Material.Neon
					p.Color = if p.Name == "Glow2"
						then (look.Glow2Color or Color3.fromRGB(170, 90, 255))
						else (look.GlowColor or Color3.fromRGB(255, 200, 60));
					(p :: MeshPart).TextureID = ""
				elseif look.UsePalette then
					-- цвета в текстуре-палитре, как в SwordBuilder
					p.Material = Enum.Material.SmoothPlastic
					p.Color = Color3.new(1, 1, 1)
					if look.PaletteTexture and look.PaletteTexture ~= "" then
						(p :: MeshPart).TextureID = look.PaletteTexture
					end
				elseif p.Name == "Blade" then
					p.Material = look.BladeMaterial or Enum.Material.Metal
					p.Color = look.BladeColor
				elseif p.Name == "Grip" then
					p.Color = look.GripColor or Color3.fromRGB(46, 34, 28)
				else
					p.Color = look.GuardColor
				end
				p.Parent = m
			end
		end
	end
	if #m:GetChildren() == 0 then
		-- запасной клинок из деталей (система хвата: клинок по −Z)
		local function piece(name, size, cf, color, mat)
			new("Part", {
				Name = name,
				Anchored = true,
				Size = size,
				CFrame = cf,
				Color = color,
				Material = mat or Enum.Material.Metal,
				Parent = m,
			})
		end
		piece("Blade", Vector3.new(0.12, 0.36, 3.4), CFrame.new(0, 0, -2.0), look.BladeColor)
		piece("Tip", Vector3.new(0.1, 0.2, 0.4), CFrame.new(0, 0, -3.85), look.BladeColor)
		piece("Guard", Vector3.new(0.22, 1.0, 0.2), CFrame.new(0, 0, -0.2), look.GuardColor)
		piece(
			"Grip",
			Vector3.new(0.16, 0.16, 0.8),
			CFrame.new(0, 0, 0.3),
			look.GripColor or Color3.fromRGB(46, 34, 28),
			Enum.Material.Fabric
		)
		piece("Pommel", Vector3.new(0.24, 0.24, 0.24), CFrame.new(0, 0, 0.78), look.GuardColor)
	end
	return m
end

local function swordViewport(parent, item)
	local look = Weapons.get(item.WeaponId).Look
	local vp = new("ViewportFrame", {
		Name = "Viewport",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Ambient = Color3.fromRGB(150, 150, 160),
		LightColor = Color3.fromRGB(255, 240, 220),
		LightDirection = Vector3.new(-0.4, -1, -0.6),
		ZIndex = 2,
		Parent = parent,
	})
	local m = swordModel(look)
	-- Базис клинка по самой детали (оси импорта меша не важны): L — от рукояти к острию, W — ширина.
	-- Разворачиваем так, чтобы остриё смотрело вверх-вправо, а плоскость клинка — в камеру (+Z).
	local blade = m:FindFirstChild("Blade") or m:FindFirstChildWhichIsA("BasePart")
	local grip = m:FindFirstChild("Grip")
	local axes = {
		{ blade.CFrame.XVector, blade.Size.X },
		{ blade.CFrame.YVector, blade.Size.Y },
		{ blade.CFrame.ZVector, blade.Size.Z },
	}
	table.sort(axes, function(a, b)
		return a[2] > b[2]
	end)
	local L, W = axes[1][1], axes[2][1]
	if grip and (blade.Position - grip.Position):Dot(L) < 0 then
		L = -L
	end
	local srcBasis = CFrame.fromMatrix(Vector3.zero, L, W, L:Cross(W))
	local u = Vector3.new(1, 1, 0).Unit
	local w = Vector3.new(-1, 1, 0).Unit
	local rot = CFrame.fromMatrix(Vector3.zero, u, w, u:Cross(w)) * srcBasis:Inverse()
	-- только позиция центра: поворот рамки модели берётся от pivot (первой детали) и исказил бы базис
	local center = m:GetBoundingBox().Position
	for _, p in m:GetChildren() do
		p.CFrame = rot * (p.CFrame - center)
	end
	m.WorldPivot = CFrame.identity
	m.Parent = vp
	local camera = Instance.new("Camera")
	camera.FieldOfView = 30
	local c2, s2 = m:GetBoundingBox()
	local radius = s2.Magnitude / 2
	camera.CFrame =
		CFrame.lookAt(c2.Position + Vector3.new(0, 0, radius / math.tan(math.rad(15)) * 0.86), c2.Position)
	camera.Parent = vp
	vp.CurrentCamera = camera
	return vp
end

-- Силуэты из фреймов (без картинок-ассетов), тонированные цветом редкости/эффекта.
local function glyph(parent, item)
	local holder = new("Frame", {
		Name = "Glyph",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.62, 0.62),
		ZIndex = 2,
		Parent = parent,
	})
	new("UIAspectRatioConstraint", { AspectRatio = 1, Parent = holder })
	local color = rarityColor(item)
	-- координаты в долях 64×64
	local function block(
		size: Vector2,
		pos: Vector2,
		c: Color3,
		round: boolean?,
		rot: number?,
		transparency: number?
	)
		local f = new("Frame", {
			BackgroundColor3 = c,
			BackgroundTransparency = transparency or 0,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(pos.X / 64, pos.Y / 64),
			Size = UDim2.fromScale(size.X / 64, size.Y / 64),
			Rotation = rot or 0,
			ZIndex = 2,
			Parent = holder,
		})
		new("UICorner", { CornerRadius = if round then UDim.new(0.5, 0) else UDim.new(0.18, 0), Parent = f })
		if not transparency then
			stroke(f, T.Outline, 2)
		end
		return f
	end
	if item.Kind == "Consumable" then
		local liquid = if item.Effect and item.Effect.Stamina
			then Color3.fromRGB(90, 170, 220)
			else Color3.fromRGB(200, 82, 78)
		block(Vector2.new(13, 15), Vector2.new(32, 18), liquid:Lerp(Color3.new(1, 1, 1), 0.15))
		block(Vector2.new(38, 38), Vector2.new(32, 41), liquid, true)
		block(Vector2.new(16, 7), Vector2.new(32, 9), Color3.fromRGB(150, 110, 70))
		block(Vector2.new(8, 8), Vector2.new(23, 34), Color3.new(1, 1, 1), true, 0, 0.5)
	elseif item.Kind == "Artifact" then
		block(Vector2.new(38, 38), Vector2.new(32, 32), color, false, 45)
		block(Vector2.new(20, 20), Vector2.new(32, 32), T.Inset, false, 45)
		block(Vector2.new(9, 9), Vector2.new(32, 32), color:Lerp(Color3.new(1, 1, 1), 0.35), false, 45)
	else
		block(Vector2.new(30, 30), Vector2.new(27, 37), color, false, 30)
		block(Vector2.new(18, 18), Vector2.new(43, 23), color:Lerp(Color3.new(1, 1, 1), 0.25), false, 15)
	end
	return holder
end

local function preview(parent, item)
	if item.Kind == "Weapon" then
		return swordViewport(parent, item)
	end
	return glyph(parent, item)
end

---------------------------------------------------------------------------
-- Уведомления (низ экрана по центру, работают и при закрытом окне)
---------------------------------------------------------------------------

local function toast(message: string, ok: boolean)
	if not ui.toasts or not message or message == "" then
		return
	end
	local color = if ok then T.Success else T.PoorText
	local pill = new("Frame", {
		BackgroundColor3 = T.Frame,
		Size = UDim2.fromOffset(0, 38),
		AutomaticSize = Enum.AutomaticSize.X,
		LayoutOrder = math.floor(os.clock() * 1000),
		Parent = ui.toasts,
	})
	corner(pill, 10)
	local st = stroke(pill, T.Outline, 2)
	padding(pill, 14, 0, 16, 0)
	hlist(pill, 10)
	local dot = new("Frame", { BackgroundColor3 = color, Size = UDim2.fromOffset(8, 8), Parent = pill })
	corner(dot, 4)
	local label = text({
		text = message,
		font = F.Bold,
		size = 14,
		frame = UDim2.fromScale(0, 1),
		auto = Enum.AutomaticSize.X,
		order = 1,
		parent = pill,
	})

	local pills = {}
	for _, child in ui.toasts:GetChildren() do
		if child:IsA("Frame") then
			table.insert(pills, child)
		end
	end
	if #pills > 4 then
		table.sort(pills, function(a, b)
			return a.LayoutOrder < b.LayoutOrder
		end)
		pills[1]:Destroy()
	end
	task.delay(2.4, function()
		if not pill.Parent then
			return
		end
		local info = TweenInfo.new(0.35)
		TweenService:Create(pill, info, { BackgroundTransparency = 1 }):Play()
		TweenService:Create(st, info, { Transparency = 1 }):Play()
		TweenService:Create(dot, info, { BackgroundTransparency = 1 }):Play()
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
-- Каркас окна
---------------------------------------------------------------------------

local function build()
	local gui = new("ScreenGui", {
		Name = "ShopGui",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 5,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	})

	-- Затемнение сцены; клик мимо окна закрывает его.
	local dim = new("TextButton", {
		Name = "Dim",
		AutoButtonColor = false,
		Text = "",
		BackgroundColor3 = T.Dim,
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Visible = false,
		Parent = gui,
	})
	dim.Activated:Connect(function()
		ShopController.close()
	end)
	ui.dim = dim

	-- Уведомления (над нижней кромкой экрана)
	local toasts = new("Frame", {
		Name = "Toasts",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -24),
		Size = UDim2.fromOffset(640, 220),
		ZIndex = 10,
		Parent = gui,
	})
	new("UIListLayout", {
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Bottom,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 6),
		Parent = toasts,
	})
	ui.toasts = toasts

	-- Окно: прозрачный контейнер; в нём тень, массивная рамка, баннер и кнопка закрытия.
	local window = new("Frame", {
		Name = "Window",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 16),
		Size = UDim2.fromOffset(WINDOW_W, WINDOW_H),
		BackgroundTransparency = 1,
		Visible = false,
		Active = true, -- клики по окну не проходят в затемнение
		ZIndex = 2,
		Parent = gui,
	})
	new("UIAspectRatioConstraint", { AspectRatio = WINDOW_W / WINDOW_H, Parent = window })
	local scale = new("UIScale", { Parent = window })
	ui.window, ui.scale = window, scale
	CollectionService:AddTag(window, "ReleaseCursor")

	-- мягкая тень под рамкой
	local shadow = new("Frame", {
		Name = "Shadow",
		BackgroundColor3 = T.Dim,
		BackgroundTransparency = 0.45,
		Position = UDim2.fromOffset(0, 12),
		Size = UDim2.fromScale(1, 1),
		Parent = window,
	})
	corner(shadow, 24)

	-- массивная рамка: нижняя грань + лицевая часть + фаска + бронзовый кант + поле
	local frame, frameFace = plate(window, "Frame", {
		name = "Frame",
		color = T.Frame,
		lipColor = T.FrameLip,
		lip = 8,
		radius = 22,
		outline = 3,
		size = UDim2.fromScale(1, 1),
	})
	frame.Active = true
	new("Frame", {
		Name = "Bevel",
		BackgroundColor3 = T.Bevel,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(22, 3),
		Size = UDim2.new(1, -44, 0, 2),
		Parent = frameFace,
	})
	local panel = new("Frame", {
		Name = "Panel",
		BackgroundColor3 = T.Panel,
		Position = UDim2.fromOffset(BORDER, BORDER),
		Size = UDim2.new(1, -BORDER * 2, 1, -BORDER * 2),
		Parent = frameFace,
	})
	corner(panel, 14)
	stroke(panel, T.Rim, 2)
	ui.panel = panel

	-- Лента-баннер над верхней кромкой: два «хвоста» по бокам + объёмная золотая плашка с заголовком.
	local banner = new("Frame", {
		Name = "Banner",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0, 4),
		Size = UDim2.fromOffset(320, 62),
		ZIndex = 3,
		Parent = window,
	})
	for _, side in { -1, 1 } do
		plate(banner, "Frame", {
			name = if side < 0 then "TailLeft" else "TailRight",
			color = T.GoldLip,
			lipColor = T.GoldDeep,
			lip = 4,
			radius = 8,
			outline = 3,
			size = UDim2.fromOffset(80, 44),
			anchor = Vector2.new(0.5, 0.5),
			position = UDim2.new(0.5, side * 168, 0.5, 10),
			z = 3,
		})
	end
	local _, bannerFace = plate(banner, "Frame", {
		name = "Ribbon",
		color = T.Gold,
		lipColor = T.GoldLip,
		lip = 6,
		radius = 12,
		outline = 3,
		size = UDim2.fromScale(1, 1),
		z = 4,
	})
	-- светлая фаска ленты
	new("Frame", {
		Name = "Shine",
		BackgroundColor3 = T.GoldHover,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(14, 4),
		Size = UDim2.new(1, -28, 0, 3),
		ZIndex = 4,
		Parent = bannerFace,
	})
	ui.title = text({
		name = "Title",
		text = "ЛАВКА",
		color = T.GoldText,
		font = F.Black,
		size = 30,
		frame = UDim2.fromScale(1, 1),
		align = Enum.TextXAlignment.Center,
		z = 5,
		parent = bannerFace,
	})

	-- Круглая кнопка закрытия на правом верхнем углу рамки.
	local _, closeFace = plateButton(window, {
		name = "Close",
		color = T.Terracotta,
		lipColor = T.TerracottaLip,
		hover = T.TerracottaHover,
		lip = 5,
		radius = UDim.new(1, 0),
		outline = 3,
		size = UDim2.fromOffset(52, 52),
		anchor = Vector2.new(0.5, 0.5),
		position = UDim2.new(1, -12, 0, 12),
		z = 6,
	}, function()
		ShopController.close()
	end)
	for _, rot in { 45, -45 } do
		local bar = new("Frame", {
			BackgroundColor3 = T.Cream,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(22, 5),
			Rotation = rot,
			ZIndex = 6,
			Parent = closeFace,
		})
		corner(bar, 3)
	end

	-- Ряд вкладок и баланс (ниже баннера)
	local top = new("Frame", {
		Name = "Top",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(18, 40),
		Size = UDim2.new(1, -36, 0, 42),
		Parent = panel,
	})
	local tabs = new(
		"Frame",
		{ Name = "Tabs", BackgroundTransparency = 1, Size = UDim2.new(1, -220, 1, 0), Parent = top }
	)
	hlist(tabs, 8)
	ui.tabs = {}
	local function addTab(id: string, title: string, order: number)
		local holder = new("Frame", {
			Name = "Tab_" .. id,
			BackgroundTransparency = 1,
			Size = UDim2.fromOffset(150, 42),
			LayoutOrder = order,
			Parent = tabs,
		})
		ui.tabs[id] = { holder = holder, title = title }
	end
	for i, c in Shop.Categories do
		addTab(c.Id, c.Title, i)
	end
	addTab(BAG_TAB, "Сумка", 100)

	local _, balFace = plate(top, "Frame", {
		name = "Balance",
		color = T.Inset,
		lipColor = T.Outline,
		lip = 3,
		radius = 10,
		size = UDim2.fromOffset(200, 42),
		anchor = Vector2.new(1, 0),
		position = UDim2.fromScale(1, 0),
	})
	padding(balFace, 12, 0, 14, 0)
	hlist(balFace, 8, Enum.HorizontalAlignment.Right)
	coin(balFace, 20, 1)
	ui.balance = text({
		text = "0",
		font = F.Black,
		size = 18,
		frame = UDim2.fromScale(0, 1),
		auto = Enum.AutomaticSize.X,
		order = 2,
		parent = balFace,
	})
	text({
		text = Economy.CurrencyName:upper(),
		color = T.Gold,
		font = F.ExtraBold,
		size = 12,
		frame = UDim2.fromScale(0, 1),
		auto = Enum.AutomaticSize.X,
		order = 3,
		parent = balFace,
	})

	-- Сетка слотов: ширина ячейки — доля ширины сетки, высоту задаёт UIAspectRatioConstraint внутри UIGridLayout.
	local grid = new("ScrollingFrame", {
		Name = "Grid",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(18, GRID_TOP),
		Size = UDim2.new(1, -36, 1, -GRID_TOP - INFO_H - 26),
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 4,
		ScrollBarImageColor3 = T.Gold,
		ScrollBarImageTransparency = 0.3,
		Parent = panel,
	})
	local layout = new("UIGridLayout", {
		CellSize = UDim2.new(1 / COLUMNS, -GRID_GAP, 1, 0),
		CellPadding = UDim2.fromOffset(GRID_GAP, GRID_GAP),
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = grid,
	})
	new("UIAspectRatioConstraint", { AspectRatio = SLOT_ASPECT, Parent = layout })
	padding(grid, 2, 4, 6, 8)
	ui.grid = grid
	ui.empty = text({
		text = "",
		color = T.Muted,
		font = F.SemiBold,
		size = 15,
		frame = UDim2.new(1, -36, 0, 40),
		position = UDim2.fromOffset(18, GRID_TOP + 30),
		align = Enum.TextXAlignment.Center,
		parent = panel,
	})

	-- Полоса характеристик выбранного предмета (внизу поля, сетку не трогает).
	local _, infoFace = plate(panel, "Frame", {
		name = "Info",
		color = T.Inset,
		lipColor = T.Outline,
		lip = 4,
		radius = 12,
		size = UDim2.new(1, -36, 0, INFO_H),
		anchor = Vector2.new(0, 1),
		position = UDim2.new(0, 18, 1, -14),
	})
	padding(infoFace, 16, 8, 12, 8)
	ui.info = infoFace

	gui.Parent = player:WaitForChild("PlayerGui")
	ui.gui = gui

	-- UIScale: окно (вместе с баннером) целиком в экране; на ПК 1:1, на телефонах — уменьшение.
	local function rescale()
		local camera = workspace.CurrentCamera
		if not camera then
			return
		end
		local vp = camera.ViewportSize
		scale.Scale = math.clamp(math.min((vp.X - 40) / WINDOW_W, (vp.Y - 90) / WINDOW_H), 0.45, 1)
	end
	rescale()
	workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(rescale)
end

---------------------------------------------------------------------------
-- Вкладки
---------------------------------------------------------------------------

local function renderTabs()
	for id, tab in ui.tabs do
		for _, child in tab.holder:GetChildren() do
			child:Destroy()
		end
		tab.holder.Visible = if view.mode == "shop" then id ~= BAG_TAB else id == BAG_TAB
		local active = id == view.tab
		local _, face = plateButton(tab.holder, {
			name = "Button",
			color = if active then T.Gold else T.Slot,
			lipColor = if active then T.GoldLip else T.Outline,
			hover = if active then T.GoldHover else T.SlotHover,
			lip = 4,
			radius = 10,
			size = UDim2.fromScale(1, 1),
		}, function()
			if view.tab ~= id then
				view.tab = id
				view.selected = nil
				refresh()
			end
		end)
		text({
			text = tab.title,
			color = if active then T.GoldText else T.Muted,
			font = F.ExtraBold,
			size = 15,
			frame = UDim2.fromScale(1, 1),
			align = Enum.TextXAlignment.Center,
			parent = face,
		})
	end
end

---------------------------------------------------------------------------
-- Слот: превью + объёмная кнопка
---------------------------------------------------------------------------

-- Стили кнопок слота: Buy (золото) | Poor (не хватает Col) | Equip/Use (изумруд) | Held (статус, неактивна)
local BUTTON_STYLES = {
	Buy = { color = T.Gold, lip = T.GoldLip, text = T.GoldText, hover = T.GoldHover },
	Poor = { color = T.Poor, lip = T.PoorLip, text = T.PoorText },
	Equip = { color = T.Emerald, lip = T.EmeraldLip, text = T.Cream, hover = T.EmeraldHover },
	Use = { color = T.Emerald, lip = T.EmeraldLip, text = T.Cream, hover = T.EmeraldHover },
	Held = { color = T.Inset, lip = T.Outline, text = T.Gold },
}

local function buy(item, qty: number)
	invoke("Buy", { itemId = item.Id, qty = qty })
end

-- Что показывает главная кнопка слота: { label?, price?, style, onClick? }
local function slotAction(item)
	if item.Kind == "Weapon" then
		if state and state.equippedWeapon == item.WeaponId then
			return { label = "В РУКАХ", style = "Held" }
		elseif ownsWeapon(item.WeaponId) then
			return {
				label = "ЭКИПИРОВАТЬ",
				style = "Equip",
				onClick = function()
					invoke("EquipWeapon", { weaponId = item.WeaponId })
				end,
			}
		end
	elseif item.Kind == "Artifact" then
		local a = artifactState(item.ArtifactId)
		if a then
			return {
				label = if a.equipped then "СНЯТЬ" else "НАДЕТЬ",
				style = if a.equipped then "Held" else "Equip",
				onClick = function()
					invoke("ToggleArtifact", { artifactId = item.ArtifactId })
				end,
			}
		end
	end
	if view.mode == "bag" then
		if item.Kind == "Consumable" then
			return {
				label = "ИСПОЛЬЗОВАТЬ",
				style = "Use",
				onClick = function()
					invoke("UseItem", { itemId = item.Id })
				end,
			}
		end
		return { label = ("×%d"):format(stackCount(item.Id)), style = "Held" }
	end
	if Shop.isStackable(item) and stackCount(item.Id) >= Shop.maxStack(item) then
		return { label = "СУМКА ПОЛНА", style = "Held" }
	end
	if item.Price == 0 then
		return {
			label = "БЕСПЛАТНО",
			style = "Buy",
			onClick = function()
				buy(item, 1)
			end,
		}
	end
	-- цена на кнопке; без денег кнопка приглушена, но кликается — сервер ответит «не хватает Col»
	return {
		price = item.Price,
		style = if balance() >= item.Price then "Buy" else "Poor",
		onClick = function()
			buy(item, 1)
		end,
	}
end

local function renderSlot(item, order: number)
	local selected = view.selected == item.Id
	local rc = rarityColor(item)
	local slot, face = plate(ui.grid, "TextButton", {
		name = item.Id,
		color = T.Slot,
		lipColor = T.Outline,
		lip = 5,
		radius = 12,
		size = UDim2.fromOffset(100, 100), -- реальный размер задаёт UIGridLayout
		order = order,
	})
	if selected then
		local outline = slot:FindFirstChildOfClass("UIStroke")
		outline.Color = T.Gold
		outline.Thickness = 3
	end

	-- превью: тёмная ниша, полоска редкости сверху
	local niche = new("Frame", {
		Name = "Preview",
		BackgroundColor3 = T.Inset,
		Position = UDim2.fromOffset(8, 8),
		Size = UDim2.new(1, -16, 1, -76),
		Parent = face,
	})
	corner(niche, 9)
	stroke(niche, T.Outline, 2)
	local strip = new("Frame", {
		Name = "Rarity",
		BackgroundColor3 = rc,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 5),
		Size = UDim2.new(0.36, 0, 0, 4),
		ZIndex = 3,
		Parent = niche,
	})
	corner(strip, 2)
	preview(niche, item)
	if Shop.isStackable(item) and stackCount(item.Id) > 0 then
		local badge = new("Frame", {
			Name = "Count",
			BackgroundColor3 = T.Frame,
			AnchorPoint = Vector2.new(1, 1),
			Position = UDim2.new(1, -5, 1, -5),
			Size = UDim2.fromOffset(0, 20),
			AutomaticSize = Enum.AutomaticSize.X,
			ZIndex = 3,
			Parent = niche,
		})
		corner(badge, 6)
		stroke(badge, T.Outline, 1.5)
		padding(badge, 6, 0, 6, 0)
		text({
			text = "×" .. stackCount(item.Id),
			font = F.ExtraBold,
			size = 12,
			frame = UDim2.fromScale(0, 1),
			auto = Enum.AutomaticSize.X,
			z = 3,
			parent = badge,
		})
	end

	-- название
	text({
		name = "Name",
		text = Shop.displayName(item),
		font = F.ExtraBold,
		size = 13,
		frame = UDim2.new(1, -16, 0, 20),
		position = UDim2.new(0, 8, 1, -66),
		align = Enum.TextXAlignment.Center,
		truncate = Enum.TextTruncate.AtEnd,
		parent = face,
	})

	-- объёмная кнопка внизу слота
	local action = slotAction(item)
	local s = BUTTON_STYLES[action.style]
	local _, btnFace = plateButton(face, {
		name = "Action",
		color = s.color,
		lipColor = s.lip,
		hover = s.hover,
		lip = 4,
		radius = 8,
		size = UDim2.new(1, -16, 0, 38),
		anchor = Vector2.new(0, 1),
		position = UDim2.new(0, 8, 1, -8),
	}, action.onClick)
	if action.price then
		local row =
			new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Parent = btnFace })
		hlist(row, 6, Enum.HorizontalAlignment.Center)
		coin(row, 16, 1)
		text({
			text = formatNumber(action.price),
			color = s.text,
			font = F.Black,
			size = 17,
			frame = UDim2.fromScale(0, 1),
			auto = Enum.AutomaticSize.X,
			order = 2,
			parent = row,
		})
	else
		text({
			text = action.label,
			color = s.text,
			font = F.Black,
			size = 13,
			frame = UDim2.fromScale(1, 1),
			align = Enum.TextXAlignment.Center,
			parent = btnFace,
		})
	end

	-- клик по слоту выбирает предмет для полосы характеристик; наведение подсвечивает
	slot.MouseEnter:Connect(function()
		TweenService:Create(face, TWEEN, { BackgroundColor3 = T.SlotHover }):Play()
	end)
	slot.MouseLeave:Connect(function()
		TweenService:Create(face, TWEEN, { BackgroundColor3 = T.Slot }):Play()
	end)
	slot.Activated:Connect(function()
		if view.selected ~= item.Id then
			view.selected = item.Id
			refresh()
		end
	end)
end

---------------------------------------------------------------------------
-- Полоса характеристик
---------------------------------------------------------------------------

local function chip(parent, label: string, order: number)
	local c = new("Frame", {
		Name = "Chip",
		BackgroundColor3 = T.Slot,
		Size = UDim2.fromOffset(0, 30),
		AutomaticSize = Enum.AutomaticSize.X,
		LayoutOrder = order,
		Parent = parent,
	})
	corner(c, 8)
	stroke(c, T.Outline, 1.5)
	padding(c, 10, 0, 10, 0)
	text({
		text = label,
		font = F.Bold,
		size = 13,
		frame = UDim2.fromScale(0, 1),
		auto = Enum.AutomaticSize.X,
		parent = c,
	})
end

local function renderInfo(item)
	for _, child in ui.info:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	if not item then
		return
	end

	-- справа: покупка пачкой и «выпить» для расходников у прилавка
	local actions = {}
	if view.mode == "shop" and Shop.isStackable(item) then
		if item.Kind == "Consumable" and stackCount(item.Id) > 0 then
			table.insert(actions, {
				label = "ВЫПИТЬ",
				style = "Use",
				width = 84,
				onClick = function()
					invoke("UseItem", { itemId = item.Id })
				end,
			})
		end
		local qty = Shop.MaxBulk
		local price = item.Price * qty
		if stackCount(item.Id) + qty <= Shop.maxStack(item) then
			table.insert(actions, {
				label = ("×%d · %s"):format(qty, formatNumber(price)),
				style = if balance() >= price then "Buy" else "Poor",
				width = 110,
				onClick = function()
					buy(item, qty)
				end,
			})
		end
	end
	local actionsW = 0
	for _, a in actions do
		actionsW += a.width + 8
	end

	-- слева: редкость и название
	local head = new(
		"Frame",
		{ Name = "Head", BackgroundTransparency = 1, Size = UDim2.new(0, 220, 1, 0), Parent = ui.info }
	)
	text({
		text = Shop.RarityNames[item.Rarity] or item.Rarity,
		color = rarityColor(item),
		font = F.ExtraBold,
		size = 11,
		frame = UDim2.new(1, 0, 0, 16),
		position = UDim2.fromOffset(0, 8),
		parent = head,
	})
	text({
		text = Shop.displayName(item),
		font = F.Black,
		size = 18,
		frame = UDim2.new(1, 0, 0, 26),
		position = UDim2.fromOffset(0, 26),
		truncate = Enum.TextTruncate.AtEnd,
		parent = head,
	})

	-- середина: чипы характеристик
	local chips = new("Frame", {
		Name = "Chips",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(232, 0),
		Size = UDim2.new(1, -232 - actionsW, 1, 0),
		ClipsDescendants = true,
		Parent = ui.info,
	})
	hlist(chips, 8)
	for i, label in chipsOf(item) do
		chip(chips, label, i)
	end

	if #actions > 0 then
		local right = new("Frame", {
			Name = "Actions",
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(1, 0),
			Size = UDim2.new(0, actionsW, 1, 0),
			Parent = ui.info,
		})
		hlist(right, 8, Enum.HorizontalAlignment.Right)
		for i, a in actions do
			local s = BUTTON_STYLES[a.style]
			local _, f = plateButton(right, {
				name = "Small_" .. a.style,
				color = s.color,
				lipColor = s.lip,
				hover = s.hover,
				lip = 4,
				radius = 8,
				size = UDim2.fromOffset(a.width, 42),
				order = i,
			}, a.onClick)
			text({
				text = a.label,
				color = s.text,
				font = F.Black,
				size = 13,
				frame = UDim2.fromScale(1, 1),
				align = Enum.TextXAlignment.Center,
				parent = f,
			})
		end
	end
end

---------------------------------------------------------------------------
-- Обновление окна
---------------------------------------------------------------------------

function refresh()
	if not ui.grid then
		return
	end
	ui.balance.Text = formatNumber(balance())
	renderTabs()

	for _, child in ui.grid:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end

	if not state then
		ui.empty.Text = "Загрузка…"
		renderInfo(nil)
		return
	end

	local items = visibleItems()
	ui.empty.Text = if #items == 0 then "Сумка пуста" else ""

	local selected = nil
	for _, item in items do
		if item.Id == view.selected then
			selected = item
		end
	end
	if not selected then
		selected = items[1]
		view.selected = selected and selected.Id
	end
	for i, item in items do
		renderSlot(item, i)
	end
	renderInfo(selected)
end

---------------------------------------------------------------------------
-- Открыть / закрыть
---------------------------------------------------------------------------

function ShopController.open(mode: string, shopId: string?, anchor: BasePart?)
	local wasOpen = view.open
	view.mode = mode
	view.shopId = shopId or view.shopId
	view.anchor = anchor
	if mode == "bag" then
		view.tab = BAG_TAB
	elseif view.tab == BAG_TAB or not wasOpen then
		view.tab = Shop.Categories[1].Id
	end
	view.selected = nil
	view.open = true

	local stall = Shop.Stalls[view.shopId] or Shop.Stalls.TownMerchant
	ui.title.Text = if mode == "bag" then "СУМКА" else (stall.Banner or stall.Title)

	-- Курсор освобождается сам, пока окно видно (тег ReleaseCursor → MouseBehavior.Default).
	ui.dim.Visible = true
	ui.window.Visible = true
	if not wasOpen then
		ui.dim.BackgroundTransparency = 1
		TweenService:Create(ui.dim, TweenInfo.new(0.2), { BackgroundTransparency = 0.4 }):Play()
		local target = ui.scale.Scale
		ui.scale.Scale = target * 0.94
		TweenService:Create(
			ui.scale,
			TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Scale = target }
		):Play()
	end
	refresh()
	task.spawn(invoke, "GetState", nil, true)
end

function ShopController.close()
	if not view.open then
		return
	end
	view.open = false
	view.anchor = nil
	if ui.window then
		ui.window.Visible = false
		ui.dim.Visible = false
	end
	-- Боевой режим (Shift-Lock / захват курсора) CameraController вернёт сам: окно с тегом ReleaseCursor скрыто.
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

function ShopController.init(_combatClient, _cameraController)
	request = Remotes.getFunction(Remotes.FunctionNames.ShopRequest)
	build()

	-- Подсказка «Открыть лавку» у торговца (создаёт сервер).
	ProximityPromptService.PromptTriggered:Connect(function(prompt, who)
		if who ~= player or prompt.Name ~= Shop.PromptName then
			return
		end
		local anchor = prompt.Parent
		ShopController.open(
			"shop",
			prompt:GetAttribute(Shop.ShopIdAttribute),
			if anchor and anchor:IsA("BasePart") then anchor else nil
		)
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

	-- Закрыть: Esc (Roblox помечает его как gameProcessed, поэтому слушаем без фильтра) и ButtonB геймпада.
	UserInputService.InputBegan:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.Escape and view.open then
			ShopController.close()
		end
	end)
	ContextActionService:BindAction(ACTION_CLOSE, function(_, inputState)
		if inputState == Enum.UserInputState.Begin and view.open then
			ShopController.close()
			return Enum.ContextActionResult.Sink
		end
		return Enum.ContextActionResult.Pass
	end, false, Enum.KeyCode.ButtonB)

	-- Баланс и доступность кнопок — вместе с Money Bar.
	player:GetAttributeChangedSignal(Economy.Attribute):Connect(function()
		if view.open then
			refresh()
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
		elseif
			view.mode == "shop"
			and view.anchor
			and (view.anchor.Position - root.Position).Magnitude > Shop.CloseDistance
		then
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
