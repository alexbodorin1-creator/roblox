--!strict

-- Круглый город-хаб («Город Начал»): раскладка, размеры и стиль.
-- Собирает src/server/Tools/HubBuilder.luau (коды_документация.md, раздел 21).
--
-- Полярные координаты от центра города Center:
--   θ (градусы) = 0 — к главным воротам (−Z, выход в боевую зону), 90 — на +X, 180 — на +Z (гильдия), 270 — на −X.
--   Hub.pos(r, θ) — точка мира; Hub.at(r, θ, lx, lz) — точка в локальной системе «лицом к центру»
--   (−lz — к центру города, lx — вдоль окружности); Hub.facing(θ, a) — Facing (как в TownPack) для модели,
--   повёрнутой на a градусов относительно направления «к центру».
-- Высоту всегда берёт рейкаст в пол хаба / блоки, поэтому здесь только x/z.

local Hub = {}

Hub.Center = Vector2.new(0, 20)
Hub.FolderPath = { "World", "SafeZone", "Hub" }
Hub.GladePath = { "World", "Environment", "StartGlade" } -- стартовая поляна за главными воротами
Hub.BackupName = "MapBackup_BeforeRoundHub" -- ServerStorage: старый прямоугольный город

local rad = math.rad

function Hub.pos(r: number, th: number): Vector2
	return Hub.Center + Vector2.new(r * math.sin(rad(th)), -r * math.cos(rad(th)))
end

-- Оси локальной системы «лицом к центру» на угле θ (те же, что у CFrame.Angles(0, rad(180 − θ), 0)).
function Hub.at(r: number, th: number, lx: number?, lz: number?): Vector2
	local a = rad(180 - th)
	local x, z = lx or 0, lz or 0
	local p = Hub.pos(r, th)
	return p + Vector2.new(math.cos(a), -math.sin(a)) * x + Vector2.new(math.sin(a), math.cos(a)) * z
end

function Hub.facing(th: number, a: number?): number
	return 180 - th + (a or 0)
end

---------------------------------------------------------------------------
-- Пол
---------------------------------------------------------------------------
-- Все диски — цилиндры (Shape = Cylinder), верх задан высотой Top.
Hub.Floor = {
	Lawn = { Radius = 92, Top = 2.2, Key = "HubLawn" }, -- основа внутри стен — газон
	Ring = { Radius = 42, Top = 2.3, Key = "HubPaving" }, -- кольцевая мостовая вокруг площади
	AvenueWidth = 12, -- радиальные проспекты к воротам (мостовая)
	AvenueTop = 2.3,
	-- круглые дворики зон
	Courts = {
		{ Name = "MarketCourt", R = 60, Th = 315, Radius = 15 },
		{ Name = "SmithyCourt", R = 60, Th = 45, Radius = 15 },
		{ Name = "QuestCourt", R = 60, Th = 180, Radius = 17 },
	},
}

-- Центральная площадь: ступенчатые диски с каменным и бронзовым ободом.
Hub.Plaza = {
	Rings = {
		{ Radius = 30, Top = 2.62, Key = "HubStoneRim" }, -- каменный обод
		{ Radius = 28.6, Top = 2.66, Key = "Bronze" }, -- бронзовый обод
		{ Radius = 27.9, Top = 2.7, Key = "HubPlaza" }, -- светлая мостовая площади
		{ Radius = 15, Top = 2.72, Key = "Bronze" }, -- внутренний бронзовый круг
		{ Radius = 14.4, Top = 2.74, Key = "HubStoneRim" },
		{ Radius = 13.4, Top = 2.76, Key = "HubPlaza" },
	},
	Top = 2.76,
	-- фонтан с кристаллом-ориентиром в центре
	Basin = { Radius = 9, Height = 1.3, WaterRadius = 8.2 },
	Crystal = { Height = 7, Width = 2.6, FloatY = 11.5, Color = Color3.fromRGB(140, 226, 255) },
	SpawnOffset = Vector2.new(0, -17), -- точка появления игроков от центра (перед фонтаном, к воротам)
}

---------------------------------------------------------------------------
-- Стена, ворота, башни
---------------------------------------------------------------------------
Hub.Wall = {
	Radius = 90, -- осевая линия
	Thickness = 4,
	Bottom = 1,
	Height = 15, -- верх стены y = Bottom + Height
	SegmentDeg = 5,
	Merlon = Vector3.new(3.2, 2.2, 4.4),
	Key = "HubWall",
	CapKey = "HubWallCap",
}
-- Ворота одни — главные (боковые восточные/западные убраны: стена на 90° и 270° сплошная).
Hub.Gates = {
	{
		Name = "MainGate",
		Th = 0,
		Main = true,
		Inner = "⚔ БОЕВАЯ ЗОНА ⚔",
		Outer = "ГОРОД НАЧАЛ · SAFE ZONE",
	},
}
Hub.GateSize = { Opening = 14, Pillar = Vector3.new(4.5, 19, 7), ArchRadius = 7, ArchCenterY = 9 } -- y от низа стены
Hub.Towers = {
	Radius = 5.5,
	Height = 22,
	At = { -9, 9, 45, 90, 135, 180, 225, 270, 315 }, -- θ (по бокам главных ворот, по осям и диагоналям)
	CenterR = 91.5, -- башни чуть выступают наружу
	Key = "HubTower",
	RoofKey = "RoofRed",
}

---------------------------------------------------------------------------
-- Фонари: { r, θ, lx (сдвиг вдоль окружности), Key = тени }
---------------------------------------------------------------------------
Hub.Lamp = {
	Light = {
		Color = Color3.fromRGB(255, 180, 100),
		KeyRange = 18,
		KeyBrightness = 1.3,
		Range = 13,
		Brightness = 0.9,
	},
}
local L = {}
local function lamp(r: number, th: number, lx: number?, key: boolean?)
	table.insert(L, { R = r, Th = th, X = lx or 0, Key = key == true })
end
-- площадь: 8 по кругу, тени — у каждого второго
for i = 0, 7 do
	lamp(26, 22.5 + i * 45, 0, i % 2 == 0)
end
-- кольцо по осям (ключевые) и проспект к главным воротам (без теней)
for _, th in { 0, 90, 180, 270 } do
	lamp(45, th, -8, true)
end
lamp(74, 0, -8)
lamp(74, 0, 8)
-- дворики зон (у рынка — по бокам, чтобы не заслонять лавку)
lamp(60, 315, -15, false)
lamp(60, 315, 15, false)
lamp(60, 45, -12, false)
lamp(60, 45, 12, false)
lamp(62, 180, -14, false)
lamp(62, 180, 14, false)
-- снаружи главных ворот
lamp(100, 0, -10, false)
lamp(100, 0, 10, false)
Hub.Lamps = L

---------------------------------------------------------------------------
-- Зоны
---------------------------------------------------------------------------
-- NPC и интерактивы старого города переносятся сюда. Front — куда смотрел фасад модели до переноса
-- (Facing: 0 — −Z, 90 — −X, −90 — +X, 180 — +Z); новое направление — к центру зоны/города + Turn.
Hub.Npcs = {
	{ Path = { "World", "SafeZone", "NPCs", "BlacksmithStall" }, R = 74, Th = 45, X = 0, Front = 90 },
	{ Path = { "World", "SafeZone", "NPCs", "ContractBoard" }, R = 56, Th = 180, X = 9, Front = 90 },
}

-- Торговая зона: лавки с тентами (Local — позиция в системе дворика, Face — куда смотрит прилавок).
Hub.Market = {
	R = 60,
	Th = 315,
	Stalls = {
		-- Sign (необязательно) — табличка над тентом; сейчас ларьки без надписей
		{
			Local = Vector2.new(-10.5, 2),
			FaceTo = Vector2.new(0, 2),
			Awning = "AwningRed",
			Goods = "Potions",
		},
		{ Local = Vector2.new(10.5, 2), FaceTo = Vector2.new(0, 2), Awning = "AwningBlue", Goods = "Sacks" },
		{
			Local = Vector2.new(-6.5, -9),
			FaceTo = Vector2.new(-3, -20),
			Awning = "AwningGold",
			Goods = "Crates",
		},
	},
	Cart = { Local = Vector2.new(8, -9), Angle = 20 },
}

-- Лавка торговца «SHOP» (Tools/HubBuilder → buildShop): каменный цоколь, деревянный каркас, тент,
-- вывеска на цепях, прилавок и NPC-торговец. Якорь ShopAnchor с тегом Shop.StallTag открывает окно магазина.
-- R/Th/X — место в системе «лицом к центру» (фасад смотрит на площадь); заменяет старый MerchantStall.
Hub.Shop = {
	R = 75,
	Th = 315,
	X = 0,
	Width = 13, -- по фасаду
	Depth = 9,
	ShopId = "TownMerchant",
	Sign = "SHOP",
	Awning = { "AwningRed", "AwningCream" }, -- полосы тента: терракота / крем
	Merchant = {
		Name = "Торговец Брам",
		Skin = Color3.fromRGB(234, 196, 160),
		Hair = Color3.fromRGB(92, 58, 38),
		Shirt = Color3.fromRGB(196, 176, 140), -- льняная рубаха
		Apron = Color3.fromRGB(110, 70, 44), -- кожаный фартук
		Pants = Color3.fromRGB(64, 56, 52),
		IdleAnimation = "rbxassetid://507766388", -- стандартный idle R15 (ассет Roblox); голова сама следит за игроком
	},
}

-- Кузня: горн, наковальня, оружейная стойка, точило, бочка закалки.
Hub.Smithy = {
	R = 60,
	Th = 45,
	Forge = Vector2.new(-7, 3),
	Anvil = Vector2.new(-1, -1),
	Rack = Vector2.new(7, 3),
	Grindstone = Vector2.new(3, -6),
	Quench = Vector2.new(-3.5, 3.5),
	Cart = { Local = Vector2.new(-9, -8), Angle = -25 },
}

-- Квестовая зона: здание гильдии/таверны и доска заданий.
Hub.Quest = {
	Hall = {
		R = 78,
		Th = 180,
		Width = 28,
		Depth = 16,
		Sign = "ГИЛЬДИЯ ПРИКЛЮЧЕНЦЕВ · ТАВЕРНА",
	},
	Board = { R = 56, Th = 180, X = -9, Title = "ДОСКА ЗАДАНИЙ" },
	QuestGiver = { R = 52, Th = 180, X = -3 }, -- точка под стартового квестового NPC (атрибут NpcRole = QuestGiver)
}

---------------------------------------------------------------------------
-- Декор
---------------------------------------------------------------------------
Hub.Decor = {
	-- указатели на перекрёстках: { r, θ, lx, { {текст, цель (Vector2 мира)}, ... } }
	Signposts = {
		{
			R = 45,
			Th = 0,
			X = 8,
			To = {
				{ "Ворота · Поляна", Hub.pos(95, 0) },
				{ "Лавка · Рынок", Hub.pos(60, 315) },
				{ "Кузня", Hub.pos(60, 45) },
			},
		},
		{
			R = 45,
			Th = 90,
			X = 8,
			To = {
				{ "Кузня", Hub.pos(60, 45) },
				{ "Гильдия", Hub.pos(70, 180) },
				{ "Ворота", Hub.pos(95, 0) },
			},
		},
		{
			R = 45,
			Th = 270,
			X = 8,
			To = {
				{ "Лавка · Рынок", Hub.pos(60, 315) },
				{ "Гильдия", Hub.pos(70, 180) },
				{ "Ворота", Hub.pos(95, 0) },
			},
		},
		{
			R = 45,
			Th = 180,
			X = 8,
			To = {
				{ "Гильдия · Таверна", Hub.pos(70, 180) },
				{ "Площадь", Hub.pos(0, 0) },
				{ "Ворота", Hub.pos(95, 0) },
			},
		},
	},
	Well = { R = 48, Th = 216 },
	-- каменные клумбы: деревья из World.SafeZone.Decor пересаживаются в них по порядку
	Planters = {
		{ R = 37, Th = 45 },
		{ R = 37, Th = 135 },
		{ R = 37, Th = 225 },
		{ R = 37, Th = 315 },
		{ R = 64, Th = 168 },
		{ R = 64, Th = 192 },
	},
}

-- Снаружи главных ворот: тренировочные манекены (точки спавна Dummy_1/2 для Config/Enemies) и поляна с валунами/руинами.
Hub.Glade = {
	Dummies = { Vector2.new(-12, -86), Vector2.new(12, -86) },
	Boulders = {
		Vector2.new(-30, -92),
		Vector2.new(33, -95),
		Vector2.new(-44, -112),
		Vector2.new(46, -117),
		Vector2.new(-17, -116),
	},
	Columns = {
		{ At = Vector2.new(-34, -101), Height = 6 },
		{ At = Vector2.new(-29, -104), Height = 3.2 },
		{ At = Vector2.new(38, -106), Height = 5 },
	},
	Fallen = { At = Vector2.new(25, -93), Angle = 30, Length = 9 },
}

-- Безопасная зона: полосы-прямоугольники, вписанные в круг радиуса Radius (PvpService проверяет попадание
-- хотя бы в один бокс, поэтому объединение не выходит за окружность; вдоль осей зона кончается ≈ Radius − шаг).
Hub.SafeZone = { Radius = 88, Strips = 44, Height = 60 }

-- Что уходит в бэкап (старый прямоугольный город) при первой сборке.
Hub.Retire = {
	{ "World", "SafeZone", "Walls" },
	{ "World", "SafeZone", "Gate" },
	{ "World", "SafeZone", "SidePassages" },
	{ "World", "SafeZone", "Plaza" },
	{ "World", "SafeZone", "Houses" },
	{ "World", "SafeZone", "BuildPlots" },
	{ "World", "SafeZone", "SafeZoneBounds" },
	{ "World", "Environment", "LightingProps", "StreetLamps" },
	{ "World", "Environment", "LightingProps", "PlazaLamps" },
	{ "World", "SafeZone", "NPCs", "MerchantStall" }, -- старый ларёк торговца → новая лавка Hub.Shop
}
-- Пропсы из Environment.Props внутри этого радиуса тоже уходят в бэкап (старые клумбы/деревья города).
Hub.RetirePropsRadius = 96

return Hub
