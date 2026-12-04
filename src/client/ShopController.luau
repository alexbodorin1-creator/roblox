--!nonstrict

-- Окно магазина и сумки в стиле «деревянной лавки» (референс SHOP):
--   деревянная рама с металлическими уголками, каменная табличка с заголовком, факел и светящиеся руны;
--   слева каменные вкладки категорий, по центру каменная плита с сеткой тёмных карточек
--   (название · готовая 3D-модель · цена), справа деревянная панель выбранного предмета с кнопкой покупки.
--  * Открывается подсказкой «Открыть лавку» ([E] / тап) у торговца (ProximityPrompt ShopPrompt).
--  * B (или тач-кнопка BAG) — та же оболочка в режиме «Сумка» где угодно: взять меч, надеть артефакт, выпить зелье.
--  * H (или тач-кнопка HEAL) — быстрое зелье лечения.
--  * Закрыть: металлический уголок с крестиком, Esc, клик по затемнению, ButtonB геймпада; окно закрывается и само, если отойти.
-- Курсор: у окна тег ReleaseCursor — пока оно видно, CameraController держит MouseBehavior.Default,
-- после закрытия возвращает боевой режим (Shift-Lock), если он был включён.
-- Все действия — запросы ShopRequest на сервер; клиент только показывает ответ.
--
-- Раскладка (1120×700, вписывается в экран через UIScale): рама (балки BEAM, стойки POST) · вкладки слева ·
-- сетка карточек COLUMNS колонок (UIGridLayout + UIAspectRatioConstraint) · панель предмета справа (DETAIL_W).
-- Превью оружия — готовые 3D-модели из ReplicatedStorage.WeaponModels (ViewportFrame), остальное — силуэты.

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
-- Палитра: дерево рамы, металл уголков, серый камень, тёмно-синий фон, песочная активная вкладка
---------------------------------------------------------------------------

local rgb = Color3.fromHex

local T = {
	Outline = rgb("#0B0806"), -- тёмный контур всех деталей
	-- дерево рамы и панели предмета
	Wood = rgb("#8A5631"),
	WoodLight = rgb("#B0763F"),
	WoodDark = rgb("#5E3A1E"),
	WoodGrain = rgb("#4A2C15"),
	WoodInset = rgb("#3E2614"),
	WoodInsetDeep = rgb("#2A190C"),
	-- металл уголков
	MetalLight = rgb("#C9CDD3"),
	MetalDark = rgb("#5B6068"),
	Rivet = rgb("#363A41"),
	Copper = rgb("#B8743A"),
	-- камень
	Stone = rgb("#8D9096"),
	StoneLight = rgb("#B0B3B9"),
	StoneDark = rgb("#5F6269"),
	StoneEdge = rgb("#3E4148"),
	StoneText = rgb("#2E3138"),
	-- тёмный фон внутри рамы и карточки
	Bg = rgb("#1E2433"),
	BgDeep = rgb("#131721"),
	Card = rgb("#232A37"),
	CardHover = rgb("#2D3546"),
	CardEdge = rgb("#525A6B"),
	CardLip = rgb("#10141B"),
	Inset = rgb("#161B25"),
	-- активная вкладка (песочный камень)
	Tan = rgb("#E9CB9C"),
	TanLight = rgb("#F6E1BF"),
	TanLip = rgb("#A47B49"),
	TanText = rgb("#5B3317"),
	-- монета, текст, кнопки
	Gold = rgb("#E2B24A"),
	GoldLip = rgb("#9A7224"),
	Cream = rgb("#F4EEE2"),
	Muted = rgb("#B3AA9C"),
	Title = rgb("#C47C3E"),
	TitleStroke = rgb("#3A200E"),
	Buy = rgb("#C07A3F"),
	BuyLip = rgb("#653A1A"),
	BuyHover = rgb("#D38C4E"),
	Emerald = rgb("#3F9466"),
	EmeraldLip = rgb("#2A6847"),
	EmeraldHover = rgb("#4AA674"),
	Poor = rgb("#4A3A32"),
	PoorLip = rgb("#2B211C"),
	PoorText = rgb("#E39A8F"),
	Success = rgb("#7FD19C"),
	Frame = rgb("#1E2433"), -- фон уведомлений
	Dim = rgb("#07080B"),
	-- факел и руны
	Flame = rgb("#FF9F3A"),
	FlameCore = rgb("#FFF0A8"),
	RuneOrange = rgb("#FF9A3C"),
	RuneCyan = rgb("#4FE3E8"),
}

local FAMILY = "rbxasset://fonts/families/Montserrat.json"
local F = {
	SemiBold = Font.new(FAMILY, Enum.FontWeight.SemiBold),
	Bold = Font.new(FAMILY, Enum.FontWeight.Bold),
	ExtraBold = Font.new(FAMILY, Enum.FontWeight.ExtraBold),
	Black = Font.new(FAMILY, Enum.FontWeight.Heavy),
}

local WINDOW_W, WINDOW_H = 1120, 700
local BEAM = 58 -- высота верхней и нижней балок рамы
local POST = 46 -- ширина боковых стоек рамы
local CORNER = 78 -- металлические уголки рамы
local INNER_W, INNER_H = WINDOW_W - POST * 2, WINDOW_H - BEAM * 2 -- тёмное поле внутри рамы
local TAB_W, TAB_H, TAB_GAP = 196, 62, 14
local TABS_TOP = 104 -- вкладки начинаются под факелом
local DETAIL_W = 292 -- ширина деревянной панели предмета
local DETAIL_TOP = 24
local STONE_X = 18 + TAB_W + 18 -- левая кромка каменной плиты
local STONE_TOP = 30
local STONE_W = INNER_W - STONE_X - 18 - DETAIL_W - 16
local COLUMNS = 3
local GRID_GAP = 12
local CARD_ASPECT = 0.8 -- ширина / высота карточки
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
	selected = nil :: string?, -- Id товара в панели справа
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
	local label = new("TextLabel", {
		Name = props.name or "Text",
		BackgroundTransparency = 1,
		Text = props.text or "",
		TextColor3 = props.color or T.Cream,
		FontFace = props.font or F.Bold,
		TextSize = props.size or 14,
		TextXAlignment = props.align or Enum.TextXAlignment.Left,
		TextYAlignment = if props.wrap then Enum.TextYAlignment.Top else Enum.TextYAlignment.Center,
		TextWrapped = props.wrap == true,
		TextTruncate = props.truncate or Enum.TextTruncate.None,
		Size = props.frame or UDim2.new(1, 0, 0, (props.size or 14) + 6),
		Position = props.position or UDim2.new(),
		AnchorPoint = props.anchor or Vector2.zero,
		AutomaticSize = props.auto or Enum.AutomaticSize.None,
		LayoutOrder = props.order or 0,
		ZIndex = props.z or 1,
		Parent = props.parent,
	})
	-- обводка букв (как у надписей на референсе)
	if props.stroke then
		new("UIStroke", {
			Color = props.stroke,
			Thickness = props.strokeWidth or 1.5,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
			Parent = label,
		})
	end
	return label
end

-- Заглавные буквы с кириллицей: string.upper в Luau меняет только ASCII.
local function caps(s: string): string
	return (
		s:upper():gsub(utf8.charpattern, function(ch)
			local cp = utf8.codepoint(ch)
			if cp >= 0x430 and cp <= 0x44F then
				return utf8.char(cp - 0x20)
			elseif cp == 0x451 then
				return utf8.char(0x401)
			end
			return ch
		end)
	)
end

local function gradient(parent, top: Color3, bottom: Color3, rotation: number?)
	return new("UIGradient", {
		Color = ColorSequence.new(top, bottom),
		Rotation = rotation or 90,
		Parent = parent,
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
-- Детали рамы: дерево, металл, факел, руны
---------------------------------------------------------------------------

-- Доска: градиент по ширине, тёмный контур и тонкие волокна вдоль доски.
local function wood(parent, props)
	local z = props.z or 1
	local f = new("Frame", {
		Name = props.name or "Wood",
		BackgroundColor3 = Color3.new(1, 1, 1),
		Size = props.size,
		Position = props.position or UDim2.new(),
		AnchorPoint = props.anchor or Vector2.zero,
		ZIndex = z,
		Parent = parent,
	})
	gradient(f, T.WoodLight, T.Wood, if props.vertical then 0 else 90)
	corner(f, props.radius or 6)
	stroke(f, T.Outline, props.outline or 2.5)
	for _, k in props.grain or { 0.3, 0.62, 0.84 } do
		new("Frame", {
			Name = "Grain",
			BackgroundColor3 = T.WoodGrain,
			BackgroundTransparency = 0.5,
			BorderSizePixel = 0,
			Position = if props.vertical then UDim2.new(k, 0, 0, 8) else UDim2.new(0, 8, k, 0),
			Size = if props.vertical then UDim2.new(0, 2, 1, -16) else UDim2.new(1, -16, 0, 2),
			ZIndex = z,
			Parent = f,
		})
	end
	return f
end

-- Металлическая пластина: диагональный градиент, фаска и заклёпки по углам.
local function metal(parent, class: string, props)
	local z = props.z or 5
	local radius = props.radius or 8
	local p = new(class, {
		Name = props.name or "Metal",
		BackgroundColor3 = Color3.new(1, 1, 1),
		Size = props.size,
		Position = props.position or UDim2.new(),
		AnchorPoint = props.anchor or Vector2.zero,
		ZIndex = z,
		Parent = parent,
	})
	if class == "TextButton" then
		p.Text = ""
		p.AutoButtonColor = false
	end
	gradient(p, T.MetalLight, T.MetalDark, 45)
	corner(p, radius)
	stroke(p, T.Outline, 2.5)
	local bevel = new("Frame", {
		Name = "Bevel",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(4, 4),
		Size = UDim2.new(1, -8, 1, -8),
		ZIndex = z,
		Parent = p,
	})
	corner(bevel, math.max(2, radius - 3))
	stroke(bevel, T.MetalLight, 1.5).Transparency = 0.35
	if props.rivets ~= false then
		local inset = props.rivetInset or 12
		for _, ax in { 0, 1 } do
			for _, ay in { 0, 1 } do
				local r = new("Frame", {
					Name = "Rivet",
					BackgroundColor3 = T.Rivet,
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.new(
						ax,
						if ax == 0 then inset else -inset,
						ay,
						if ay == 0 then inset else -inset
					),
					Size = UDim2.fromOffset(9, 9),
					ZIndex = z,
					Parent = p,
				})
				corner(r, 5)
				stroke(r, T.MetalLight, 1).Transparency = 0.45
			end
		end
	end
	return p
end

-- Факел на стене: скоба, рукоять, мерцающее пламя и мягкое свечение.
local function torch(parent, position: UDim2)
	local holder = new("Frame", {
		Name = "Torch",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = position,
		Size = UDim2.fromOffset(40, 84),
		Parent = parent,
	})
	local glow = new("Frame", {
		Name = "Glow",
		BackgroundColor3 = T.Flame,
		BackgroundTransparency = 0.86,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(20, 22),
		Size = UDim2.fromOffset(96, 96),
		Parent = holder,
	})
	corner(glow, 48)
	local handle = new("Frame", {
		Name = "Handle",
		BackgroundColor3 = T.WoodDark,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromOffset(20, 34),
		Size = UDim2.fromOffset(12, 40),
		Parent = holder,
	})
	corner(handle, 4)
	stroke(handle, T.Outline, 2)
	local cup = new("Frame", {
		Name = "Cup",
		BackgroundColor3 = Color3.new(1, 1, 1),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromOffset(20, 30),
		Size = UDim2.fromOffset(24, 14),
		Parent = holder,
	})
	gradient(cup, T.MetalLight, T.MetalDark)
	corner(cup, 4)
	stroke(cup, T.Outline, 2)
	local bracket = new("Frame", {
		Name = "Bracket",
		BackgroundColor3 = T.MetalDark,
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0, 20, 1, 0),
		Size = UDim2.fromOffset(22, 12),
		Parent = holder,
	})
	corner(bracket, 3)
	stroke(bracket, T.Outline, 2)
	local flame = new("Frame", {
		Name = "Flame",
		BackgroundColor3 = Color3.new(1, 1, 1),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromOffset(20, 32),
		Size = UDim2.fromOffset(22, 30),
		Parent = holder,
	})
	gradient(flame, T.Flame, T.FlameCore)
	new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = flame })
	local core = new("Frame", {
		Name = "Core",
		BackgroundColor3 = T.FlameCore,
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -2),
		Size = UDim2.fromScale(0.45, 0.5),
		Parent = flame,
	})
	new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = core })
	-- мерцание: бесконечные твины размера и прозрачности свечения
	local flicker = TweenInfo.new(0.42, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
	TweenService:Create(flame, flicker, { Size = UDim2.fromOffset(19, 36), Rotation = 4 }):Play()
	TweenService:Create(
		glow,
		TweenInfo.new(0.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
		{ BackgroundTransparency = 0.92, Size = UDim2.fromOffset(84, 84) }
	):Play()
	return holder
end

-- Светящаяся руна из нескольких штрихов: { x, y, длина, поворот } в пикселях холста 18×24.
local RUNES = {
	{ { 9, 7, 12, 55 }, { 9, 16, 12, -55 } }, -- «<»
	{ { 5, 12, 22, 0 }, { 10, 6, 11, -55 }, { 10, 13, 11, -55 } }, -- ᚠ
	{ { 5, 12, 22, 0 }, { 10, 5, 10, -55 }, { 10, 10, 10, 55 }, { 11, 17, 11, -40 } }, -- ᚱ
}

local function rune(parent, position: UDim2, color: Color3, strokes)
	local holder = new("Frame", {
		Name = "Rune",
		BackgroundTransparency = 1,
		Position = position,
		Size = UDim2.fromOffset(18, 24),
		Parent = parent,
	})
	new("UIScale", { Scale = 1.25, Parent = holder })
	for _, s in strokes do
		local bar = new("Frame", {
			BackgroundColor3 = color,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(s[1], s[2]),
			Size = UDim2.fromOffset(3, s[3]),
			Rotation = s[4],
			Parent = holder,
		})
		corner(bar, 2)
		new("UIStroke", { Color = color, Thickness = 3, Transparency = 0.75, Parent = bar }) -- ореол
	end
	return holder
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

	-- Окно: прозрачный контейнер; в нём тень, рама, табличка и кнопка закрытия.
	local window = new("Frame", {
		Name = "Window",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 14),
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

	local shadow = new("Frame", {
		Name = "Shadow",
		BackgroundColor3 = T.Dim,
		BackgroundTransparency = 0.45,
		Position = UDim2.fromOffset(0, 14),
		Size = UDim2.fromScale(1, 1),
		Parent = window,
	})
	corner(shadow, 18)

	-- Рама: тёмное поле, стойки и балки из досок.
	local frame = new("Frame", {
		Name = "Frame",
		BackgroundColor3 = T.WoodDark,
		Size = UDim2.fromScale(1, 1),
		Active = true,
		Parent = window,
	})
	corner(frame, 12)
	stroke(frame, T.Outline, 3)
	local inner = new("Frame", {
		Name = "Inner",
		BackgroundColor3 = Color3.new(1, 1, 1),
		Position = UDim2.fromOffset(POST, BEAM),
		Size = UDim2.fromOffset(INNER_W, INNER_H),
		ZIndex = 1,
		Parent = frame,
	})
	gradient(inner, T.Bg, T.BgDeep)
	stroke(inner, T.Outline, 3)
	for _, side in { 0, 1 } do
		wood(frame, {
			name = "Post",
			vertical = true,
			size = UDim2.new(0, POST, 1, -BEAM),
			position = UDim2.new(side, if side == 0 then 0 else -POST, 0, BEAM / 2),
			grain = { 0.35, 0.7 },
			z = 2,
		})
	end
	wood(frame, { name = "BeamTop", size = UDim2.new(1, 0, 0, BEAM), grain = { 0.32, 0.68 }, z = 3 })
	wood(frame, {
		name = "BeamBottom",
		size = UDim2.new(1, 0, 0, BEAM),
		position = UDim2.new(0, 0, 1, -BEAM),
		grain = { 0.32, 0.68 },
		z = 3,
	})

	-- Металлические уголки (правый верхний — кнопка закрытия) с медной вставкой к центру окна.
	for _, c in { { 0, 0 }, { 0, 1 }, { 1, 1 } } do
		local plateFrame = metal(window, "Frame", {
			name = "Corner",
			size = UDim2.fromOffset(CORNER, CORNER),
			anchor = Vector2.new(c[1], c[2]),
			position = UDim2.new(c[1], if c[1] == 0 then -6 else 6, c[2], if c[2] == 0 then -6 else 6),
			z = 6,
		})
		local wedge = new("Frame", {
			Name = "Copper",
			BackgroundColor3 = T.Copper,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(if c[1] == 0 then 1 else 0, if c[2] == 0 then 1 else 0),
			Size = UDim2.fromOffset(22, 22),
			Rotation = 45,
			ZIndex = 6,
			Parent = plateFrame,
		})
		corner(wedge, 3)
		stroke(wedge, T.Outline, 2)
	end
	local close = metal(window, "TextButton", {
		name = "Close",
		size = UDim2.fromOffset(CORNER, CORNER),
		anchor = Vector2.new(1, 0),
		position = UDim2.new(1, 6, 0, -6),
		z = 6,
	})
	local closeScale = new("UIScale", { Parent = close })
	for _, rot in { 45, -45 } do
		local bar = new("Frame", {
			Name = "Cross",
			BackgroundColor3 = T.Tan,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(36, 9),
			Rotation = rot,
			ZIndex = 7,
			Parent = close,
		})
		corner(bar, 3)
		stroke(bar, T.Outline, 2)
	end
	close.MouseEnter:Connect(function()
		TweenService:Create(closeScale, TWEEN, { Scale = 1.07 }):Play()
	end)
	close.MouseLeave:Connect(function()
		TweenService:Create(closeScale, TWEEN, { Scale = 1 }):Play()
	end)
	close.Activated:Connect(function()
		ShopController.close()
	end)

	-- Каменная табличка с заголовком в деревянной оправе (над верхней балкой).
	local plaque = new("Frame", {
		Name = "Plaque",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0, 24),
		Size = UDim2.fromOffset(340, 94),
		ZIndex = 7,
		Parent = window,
	})
	wood(
		plaque,
		{ name = "Border", size = UDim2.fromScale(1, 1), radius = 20, outline = 3, grain = { 0.5 }, z = 7 }
	)
	local stone = new("Frame", {
		Name = "Stone",
		BackgroundColor3 = Color3.new(1, 1, 1),
		Position = UDim2.fromOffset(13, 13),
		Size = UDim2.new(1, -26, 1, -26),
		ZIndex = 8,
		Parent = plaque,
	})
	gradient(stone, T.StoneLight, T.StoneDark)
	corner(stone, 12)
	stroke(stone, T.Outline, 2.5)
	text({
		name = "TitleShadow",
		text = "ЛАВКА",
		color = T.Outline,
		font = F.Black,
		size = 40,
		frame = UDim2.fromScale(1, 1),
		position = UDim2.fromOffset(0, 3),
		align = Enum.TextXAlignment.Center,
		z = 8,
		parent = stone,
	}).TextTransparency =
		0.45
	ui.title = text({
		name = "Title",
		text = "ЛАВКА",
		color = T.Title,
		font = F.Black,
		size = 40,
		frame = UDim2.fromScale(1, 1),
		align = Enum.TextXAlignment.Center,
		stroke = T.TitleStroke,
		strokeWidth = 2.5,
		z = 9,
		parent = stone,
	})
	ui.titleShadow = stone:FindFirstChild("TitleShadow")

	-- Факел над вкладками и руны над каменной плитой.
	torch(inner, UDim2.fromOffset(18 + TAB_W / 2, 8))
	local runeColors = { T.RuneOrange, T.RuneCyan, T.RuneCyan }
	for i, strokes in RUNES do
		rune(inner, UDim2.fromOffset(STONE_X + STONE_W - 150 + i * 40, 2), runeColors[i], strokes)
	end

	-- Вкладки категорий (столбец слева)
	local tabs = new("Frame", {
		Name = "Tabs",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(18, TABS_TOP),
		Size = UDim2.fromOffset(TAB_W, INNER_H - TABS_TOP - 90),
		Parent = inner,
	})
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Vertical,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, TAB_GAP),
		Parent = tabs,
	})
	ui.tabs = {}
	local function addTab(id: string, title: string, order: number)
		local holder = new("Frame", {
			Name = "Tab_" .. id,
			BackgroundTransparency = 1,
			Size = UDim2.fromOffset(TAB_W, TAB_H),
			LayoutOrder = order,
			Parent = tabs,
		})
		ui.tabs[id] = { holder = holder, title = caps(title) }
	end
	for i, c in Shop.Categories do
		addTab(c.Id, c.Title, i)
	end
	addTab(BAG_TAB, "Сумка", 100)

	-- Баланс (внизу столбца вкладок)
	local bal = new("Frame", {
		Name = "Balance",
		BackgroundColor3 = T.Inset,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 18, 1, -18),
		Size = UDim2.fromOffset(TAB_W, 52),
		Parent = inner,
	})
	corner(bal, 10)
	stroke(bal, T.StoneEdge, 2)
	padding(bal, 12, 0, 12, 0)
	hlist(bal, 8, Enum.HorizontalAlignment.Center)
	coin(bal, 22, 1)
	ui.balance = text({
		text = "0",
		font = F.Black,
		size = 20,
		frame = UDim2.fromScale(0, 1),
		auto = Enum.AutomaticSize.X,
		order = 2,
		parent = bal,
	})
	text({
		text = caps(Economy.CurrencyName),
		color = T.Gold,
		font = F.ExtraBold,
		size = 13,
		frame = UDim2.fromScale(0, 1),
		auto = Enum.AutomaticSize.X,
		order = 3,
		parent = bal,
	})

	-- Каменная плита с сеткой карточек
	local slab = new("Frame", {
		Name = "Slab",
		BackgroundColor3 = Color3.new(1, 1, 1),
		Position = UDim2.fromOffset(STONE_X, STONE_TOP),
		Size = UDim2.fromOffset(STONE_W, INNER_H - STONE_TOP - 18),
		Parent = inner,
	})
	gradient(slab, T.StoneLight, T.StoneDark)
	corner(slab, 10)
	stroke(slab, T.Outline, 3)
	new("Frame", {
		Name = "Bevel",
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0.7,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(12, 3),
		Size = UDim2.new(1, -24, 0, 2),
		Parent = slab,
	})
	-- пара трещин по краям плиты
	for _, c in { { 0.06, 0.08, 34, 38 }, { 0.93, 0.9, 40, -32 }, { 0.5, 0.985, 46, 84 } } do
		new("Frame", {
			Name = "Crack",
			BackgroundColor3 = T.StoneEdge,
			BackgroundTransparency = 0.45,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(c[1], c[2]),
			Size = UDim2.fromOffset(2, c[3]),
			Rotation = c[4],
			Parent = slab,
		})
	end
	local grid = new("ScrollingFrame", {
		Name = "Grid",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(14, 14),
		Size = UDim2.new(1, -24, 1, -28),
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 5,
		ScrollBarImageColor3 = T.WoodDark,
		ScrollBarImageTransparency = 0.1,
		Parent = slab,
	})
	local layout = new("UIGridLayout", {
		CellSize = UDim2.new(1 / COLUMNS, -GRID_GAP, 1, 0),
		CellPadding = UDim2.fromOffset(GRID_GAP, GRID_GAP),
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = grid,
	})
	new("UIAspectRatioConstraint", { AspectRatio = CARD_ASPECT, Parent = layout })
	padding(grid, 2, 2, 10, 6)
	ui.grid = grid
	ui.empty = text({
		text = "",
		color = T.StoneText,
		font = F.ExtraBold,
		size = 16,
		frame = UDim2.new(1, -36, 0, 40),
		position = UDim2.new(0, 18, 0.4, 0),
		align = Enum.TextXAlignment.Center,
		parent = slab,
	})

	-- Деревянная панель выбранного предмета с металлическими скобами по углам.
	local detailH = INNER_H - DETAIL_TOP - 14
	local detail = wood(inner, {
		name = "Detail",
		vertical = true,
		size = UDim2.fromOffset(DETAIL_W, detailH),
		position = UDim2.fromOffset(INNER_W - 18 - DETAIL_W, DETAIL_TOP),
		radius = 8,
		outline = 3,
		grain = { 0.2, 0.5, 0.8 },
	})
	for _, ax in { 0, 1 } do
		for _, ay in { 0, 1 } do
			metal(inner, "Frame", {
				name = "Bracket",
				size = UDim2.fromOffset(28, 28),
				anchor = Vector2.new(0.5, 0.5),
				position = UDim2.fromOffset(
					INNER_W - 18 - DETAIL_W + ax * DETAIL_W,
					DETAIL_TOP + ay * detailH
				),
				radius = 5,
				rivets = false,
				z = 4,
			})
		end
	end
	ui.detail = new("Frame", {
		Name = "Content",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(16, 18),
		Size = UDim2.new(1, -32, 1, -34),
		Parent = detail,
	})

	gui.Parent = player:WaitForChild("PlayerGui")
	ui.gui = gui

	-- UIScale: окно (вместе с табличкой) целиком в экране; на ПК 1:1, на телефонах — уменьшение.
	local function rescale()
		local camera = workspace.CurrentCamera
		if not camera then
			return
		end
		local vp = camera.ViewportSize
		scale.Scale = math.clamp(math.min((vp.X - 40) / WINDOW_W, (vp.Y - 80) / WINDOW_H), 0.4, 1)
	end
	rescale()
	workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(rescale)
end

---------------------------------------------------------------------------
-- Вкладки: каменные плашки, активная — песочная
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
			color = Color3.fromRGB(226, 226, 226),
			lipColor = if active then T.TanLip else T.StoneEdge,
			hover = Color3.new(1, 1, 1),
			lip = 5,
			radius = 12,
			outline = 2.5,
			size = UDim2.fromScale(1, 1),
		}, function()
			if view.tab ~= id then
				view.tab = id
				view.selected = nil
				refresh()
			end
		end)
		if active then
			gradient(face, T.TanLight, T.Tan)
		else
			gradient(face, T.StoneLight, T.Stone)
		end
		text({
			text = tab.title,
			color = if active then T.TanText else T.StoneText,
			font = F.Black,
			size = 17,
			frame = UDim2.fromScale(1, 1),
			align = Enum.TextXAlignment.Center,
			parent = face,
		})
	end
end

---------------------------------------------------------------------------
-- Кнопки действий
---------------------------------------------------------------------------

-- Стили: Buy (дерево) | Poor (не хватает Col) | Equip/Use (изумруд) | Held (статус, неактивна)
local BUTTON_STYLES = {
	Buy = { color = T.Buy, lip = T.BuyLip, text = T.Cream, hover = T.BuyHover },
	Poor = { color = T.Poor, lip = T.PoorLip, text = T.PoorText },
	Equip = { color = T.Emerald, lip = T.EmeraldLip, text = T.Cream, hover = T.EmeraldHover },
	Use = { color = T.Emerald, lip = T.EmeraldLip, text = T.Cream, hover = T.EmeraldHover },
	Held = { color = T.WoodInsetDeep, lip = T.Outline, text = T.Gold },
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

---------------------------------------------------------------------------
-- Карточка: название · модель · плашка с ценой или статусом
---------------------------------------------------------------------------

local CURRENCY = caps(Economy.CurrencyName)

-- Что показать в плашке под моделью: { price? , label?, color }
local function cardStatus(item)
	if item.Kind == "Weapon" then
		if state and state.equippedWeapon == item.WeaponId then
			return { label = "В РУКАХ", color = T.Gold }
		elseif ownsWeapon(item.WeaponId) then
			return { label = "КУПЛЕНО", color = T.Success }
		end
	elseif item.Kind == "Artifact" then
		local a = artifactState(item.ArtifactId)
		if a then
			return {
				label = if a.equipped then "НАДЕТО" else "КУПЛЕНО",
				color = if a.equipped then T.Gold else T.Success,
			}
		end
	end
	if view.mode == "bag" then
		return { label = ("×%d"):format(stackCount(item.Id)), color = T.Cream }
	end
	if item.Price == 0 then
		return { label = "БЕСПЛАТНО", color = T.Success }
	end
	return { price = item.Price, color = if balance() >= item.Price then T.Cream else T.PoorText }
end

local function renderSlot(item, order: number)
	local selected = view.selected == item.Id
	local card, face = plate(ui.grid, "TextButton", {
		name = item.Id,
		color = T.Card,
		lipColor = T.CardLip,
		lip = 4,
		radius = 8,
		outline = 2,
		size = UDim2.fromOffset(100, 100), -- реальный размер задаёт UIGridLayout
		order = order,
	})
	local outline = card:FindFirstChildOfClass("UIStroke")
	outline.Color = if selected then T.Tan else T.CardEdge
	outline.Thickness = if selected then 3 else 2

	-- полоска редкости по верхней кромке
	local strip = new("Frame", {
		Name = "Rarity",
		BackgroundColor3 = rarityColor(item),
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 3),
		Size = UDim2.new(0.34, 0, 0, 3),
		ZIndex = 2,
		Parent = face,
	})
	corner(strip, 2)

	local name = text({
		name = "Name",
		text = caps(Shop.displayName(item)),
		font = F.ExtraBold,
		size = 13,
		frame = UDim2.new(1, -12, 0, 22),
		position = UDim2.fromOffset(6, 8),
		align = Enum.TextXAlignment.Center,
		stroke = T.Outline,
		strokeWidth = 1,
		parent = face,
	})
	-- длинные названия уменьшаются, а не обрезаются
	name.TextScaled = true
	name.TextWrapped = true
	new("UITextSizeConstraint", { MaxTextSize = 13, MinTextSize = 8, Parent = name })

	-- ниша с моделью
	local niche = new("Frame", {
		Name = "Preview",
		BackgroundColor3 = T.Inset,
		Position = UDim2.fromOffset(8, 33),
		Size = UDim2.new(1, -16, 1, -78),
		Parent = face,
	})
	corner(niche, 6)
	stroke(niche, T.CardLip, 1.5)
	preview(niche, item)
	if Shop.isStackable(item) and stackCount(item.Id) > 0 then
		local badge = new("Frame", {
			Name = "Count",
			BackgroundColor3 = T.BgDeep,
			AnchorPoint = Vector2.new(1, 1),
			Position = UDim2.new(1, -5, 1, -5),
			Size = UDim2.fromOffset(0, 20),
			AutomaticSize = Enum.AutomaticSize.X,
			ZIndex = 3,
			Parent = niche,
		})
		corner(badge, 6)
		stroke(badge, T.CardEdge, 1.5)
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

	-- плашка с ценой
	local status = cardStatus(item)
	local pill = new("Frame", {
		Name = "Price",
		BackgroundColor3 = T.BgDeep,
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -8),
		Size = UDim2.new(1, -18, 0, 30),
		Parent = face,
	})
	corner(pill, 7)
	stroke(pill, T.CardEdge, 1.5)
	local row = new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Parent = pill })
	hlist(row, 6, Enum.HorizontalAlignment.Center)
	if status.price then
		coin(row, 17, 1)
	end
	text({
		text = if status.price then formatNumber(status.price) .. " " .. CURRENCY else status.label,
		color = status.color,
		font = F.Black,
		size = 14,
		frame = UDim2.fromScale(0, 1),
		auto = Enum.AutomaticSize.X,
		order = 2,
		parent = row,
	})

	-- клик выбирает предмет для панели справа; наведение подсвечивает
	card.MouseEnter:Connect(function()
		TweenService:Create(face, TWEEN, { BackgroundColor3 = T.CardHover }):Play()
	end)
	card.MouseLeave:Connect(function()
		TweenService:Create(face, TWEEN, { BackgroundColor3 = T.Card }):Play()
	end)
	card.Activated:Connect(function()
		if view.selected ~= item.Id then
			view.selected = item.Id
			refresh()
		end
	end)
end

---------------------------------------------------------------------------
-- Панель предмета справа
---------------------------------------------------------------------------

local function statRow(parent, label: string, order: number, accent: Color3)
	local row = new("Frame", {
		Name = "Stat",
		BackgroundColor3 = T.Outline,
		BackgroundTransparency = 0.6,
		Size = UDim2.new(1, 0, 0, 26),
		LayoutOrder = order,
		Parent = parent,
	})
	corner(row, 6)
	local gem = new("Frame", {
		Name = "Gem",
		BackgroundColor3 = accent,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 14, 0.5, 0),
		Size = UDim2.fromOffset(9, 9),
		Rotation = 45,
		Parent = row,
	})
	stroke(gem, T.Outline, 1.5)
	text({
		text = label,
		font = F.Bold,
		size = 13,
		frame = UDim2.new(1, -34, 1, 0),
		position = UDim2.fromOffset(28, 0),
		truncate = Enum.TextTruncate.AtEnd,
		parent = row,
	})
end

-- Деревянная кнопка панели: { label?, price?, style, onClick? }
local function actionButton(parent, a, props)
	local s = BUTTON_STYLES[a.style]
	local _, face = plateButton(parent, {
		name = props.name or ("Action_" .. a.style),
		color = s.color,
		lipColor = s.lip,
		hover = s.hover,
		lip = props.lip or 5,
		radius = 10,
		outline = 2.5,
		size = props.size,
		position = props.position,
		anchor = props.anchor,
		order = props.order,
	}, a.onClick)
	new("Frame", {
		Name = "Shine",
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0.82,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(10, 4),
		Size = UDim2.new(1, -20, 0, 2),
		Parent = face,
	})
	local row = new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Parent = face })
	hlist(row, 8, Enum.HorizontalAlignment.Center)
	local size = props.textSize or 20
	text({
		text = a.label,
		color = s.text,
		font = F.Black,
		size = size,
		frame = UDim2.fromScale(0, 1),
		auto = Enum.AutomaticSize.X,
		stroke = T.Outline,
		strokeWidth = if size >= 18 then 2 else 1.5,
		order = 1,
		parent = row,
	})
	if a.price then
		coin(row, size - 2, 2)
		text({
			text = formatNumber(a.price),
			color = s.text,
			font = F.Black,
			size = size,
			frame = UDim2.fromScale(0, 1),
			auto = Enum.AutomaticSize.X,
			stroke = T.Outline,
			strokeWidth = 2,
			order = 3,
			parent = row,
		})
	end
end

local function renderInfo(item)
	for _, child in ui.detail:GetChildren() do
		child:Destroy()
	end
	if not item then
		return
	end

	-- заголовок и редкость
	text({
		name = "Title",
		text = caps(Shop.displayName(item)),
		font = F.Black,
		size = 21,
		frame = UDim2.new(1, 0, 0, 28),
		align = Enum.TextXAlignment.Center,
		truncate = Enum.TextTruncate.AtEnd,
		stroke = T.Outline,
		strokeWidth = 2,
		parent = ui.detail,
	})
	text({
		name = "Rarity",
		text = Shop.RarityNames[item.Rarity] or item.Rarity,
		color = rarityColor(item),
		font = F.ExtraBold,
		size = 12,
		frame = UDim2.new(1, 0, 0, 16),
		position = UDim2.fromOffset(0, 30),
		align = Enum.TextXAlignment.Center,
		stroke = T.Outline,
		strokeWidth = 1,
		parent = ui.detail,
	})

	-- крупное превью в тёмной нише
	local box = new("Frame", {
		Name = "Preview",
		BackgroundColor3 = Color3.new(1, 1, 1),
		Position = UDim2.fromOffset(0, 52),
		Size = UDim2.new(1, 0, 0, 170),
		Parent = ui.detail,
	})
	gradient(box, T.WoodInset, T.WoodInsetDeep)
	corner(box, 8)
	stroke(box, T.Outline, 2)
	preview(box, item)

	-- дополнительные кнопки: «выпить» и покупка пачкой у прилавка
	local extras = {}
	if view.mode == "shop" and Shop.isStackable(item) then
		if item.Kind == "Consumable" and stackCount(item.Id) > 0 then
			table.insert(extras, {
				label = "ВЫПИТЬ",
				style = "Use",
				onClick = function()
					invoke("UseItem", { itemId = item.Id })
				end,
			})
		end
		local qty = Shop.MaxBulk
		local price = item.Price * qty
		if stackCount(item.Id) + qty <= Shop.maxStack(item) then
			table.insert(extras, {
				label = ("×%d · %s"):format(qty, formatNumber(price)),
				style = if balance() >= price then "Buy" else "Poor",
				onClick = function()
					buy(item, qty)
				end,
			})
		end
	end

	local MAIN_H, EXTRA_H, GAP = 58, 40, 10
	local statsTop = 52 + 170 + GAP
	local reserved = MAIN_H + GAP + (if #extras > 0 then EXTRA_H + 8 else 0)

	-- характеристики и описание
	local stats = new("Frame", {
		Name = "Stats",
		BackgroundColor3 = Color3.new(1, 1, 1),
		Position = UDim2.fromOffset(0, statsTop),
		Size = UDim2.new(1, 0, 1, -statsTop - reserved),
		ClipsDescendants = true,
		Parent = ui.detail,
	})
	gradient(stats, T.WoodInset, T.WoodInsetDeep)
	corner(stats, 8)
	stroke(stats, T.Outline, 2)
	padding(stats, 10, 10, 10, 10)
	new("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 6),
		Parent = stats,
	})
	for i, label in chipsOf(item) do
		statRow(stats, label, i, rarityColor(item))
	end
	local description = Shop.description(item)
	if description ~= "" then
		text({
			name = "Description",
			text = description,
			color = T.Muted,
			font = F.SemiBold,
			size = 12,
			frame = UDim2.fromScale(1, 0),
			auto = Enum.AutomaticSize.Y,
			wrap = true,
			order = 100,
			parent = stats,
		})
	end

	-- главная кнопка: купить / экипировать / надеть / использовать / статус
	local main = slotAction(item)
	actionButton(ui.detail, {
		label = main.label or "КУПИТЬ",
		price = main.price,
		style = main.style,
		onClick = main.onClick,
	}, {
		name = "Main",
		size = UDim2.new(1, 0, 0, MAIN_H),
		anchor = Vector2.new(0, 1),
		position = UDim2.fromScale(0, 1),
		textSize = 22,
	})
	if #extras > 0 then
		local row = new("Frame", {
			Name = "Extras",
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, 0, 1, -(MAIN_H + 8)),
			Size = UDim2.new(1, 0, 0, EXTRA_H),
			Parent = ui.detail,
		})
		hlist(row, 8, Enum.HorizontalAlignment.Center)
		for i, a in extras do
			actionButton(row, a, {
				size = UDim2.new(1 / #extras, -8 * (#extras - 1) / #extras, 1, 0),
				order = i,
				lip = 4,
				textSize = 14,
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
	ui.titleShadow.Text = ui.title.Text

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
