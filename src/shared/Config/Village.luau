--!strict
-- Стартовая деревня-хаб (Workspace.StarterVillage). Собирает src/server/Tools/VillageBuilder.luau.
--
-- Система координат: локальная, от центра деревни (Origin).
--   −Z = север (кузница, лес), +Z = юг (главные ворота), +X = восток (рынок), −X = запад (жилая зона).
-- Планировка (радиусы, дороги, зоны) задана в «единицах карты»: 1 ед. = Unit стад (по схеме: 5 стад).
-- Размеры построек (стены, башни, ворота) — сразу в стадах.

local Village = {}

Village.Unit = 5
Village.Origin = Vector3.new(900, 0, 0) -- в стороне от старого круглого хаба (World.SafeZone.Hub в районе 0, 20)

-- Освещение (SetupLighting). В игре его перехватывает цикл суток (Config/DayNight) — это вид для Edit-режима.
Village.Lighting = {
	Props = {
		ClockTime = 14.2,
		GeographicLatitude = 30,
		Brightness = 2.6,
		Ambient = Color3.fromRGB(112, 122, 146),
		OutdoorAmbient = Color3.fromRGB(138, 150, 176),
		ColorShift_Top = Color3.fromRGB(255, 236, 206),
		ColorShift_Bottom = Color3.fromRGB(118, 138, 178),
		EnvironmentDiffuseScale = 0.7,
		EnvironmentSpecularScale = 0.5,
		ShadowSoftness = 0.2,
		FogEnd = 100000,
	},
	Atmosphere = {
		Density = 0.28,
		Offset = 0.18,
		Color = Color3.fromRGB(198, 214, 232),
		Decay = Color3.fromRGB(110, 124, 156),
		Glare = 0.3,
		Haze = 1.4,
	},
	Bloom = { Intensity = 0.35, Size = 24, Threshold = 1.6 },
	ColorCorrection = {
		Brightness = 0.02,
		Contrast = 0.06,
		Saturation = 0.08,
		TintColor = Color3.fromRGB(240, 246, 255), -- лёгкий холодный уход в тенях
	},
	SunRays = { Intensity = 0.04, Spread = 0.6 },
	Sky = { SunAngularSize = 14, MoonAngularSize = 9, CelestialBodiesShown = true, StarCount = 3000 },
}

-- Планировка (в единицах карты)
Village.Layout = {
	Rx = 40, -- полуось стены по X (200 стад)
	Rz = 33, -- полуось стены по Z (165 стад); ворота — в точке (0, Rz)
	PlazaR = 9, -- мощёная площадь (45 стад)
	Margin = 12, -- полоса «дикой» травы вокруг стены внутри сетки (60 стад)
	OuterMargin = 52, -- большие плиты травы за сеткой (260 стад), чтобы не было края мира у стен
	-- Радиальные дороги: отрезки {ax, az, bx, bz, ширина}
	Roads = {
		{ 0, 0, 0, 45, 3.2 }, -- главная: площадь → ворота → наружу
		{ 0, 0, 0, -29, 2.4 }, -- север
		{ 0, 0, 34, 0, 2.4 }, -- восток
		{ 0, 0, -34, -2, 2.4 }, -- запад
		{ 0, 0, 23, -21, 1.8 }, -- СВ
		{ 0, 0, -24, -19, 1.8 }, -- СЗ
		{ 0, 0, -20, 20, 1.8 }, -- ЮЗ
		{ 0, 0, 8.4, 8.4, 3.2 }, -- ЮВ: широкий проход от площади к магазину
	},
	-- Кольцевая улица: многоугольник по эллипсу (доля полуосей стены)
	Ring = { Scale = 0.62, Segments = 24, Width = 1.8 },
}

-- Основание: сетка ячеек → прямоугольники (жадное слияние)
Village.Ground = {
	Cell = 2, -- стад
	Bottom = -2, -- низ всех плит
	CurbWidth = 2, -- ширина бордюра (стад)
	Kinds = {
		Plaza = {
			Material = Enum.Material.Cobblestone,
			Color = Color3.fromRGB(170, 162, 148),
			Top = 1.4,
			Jitter = 0.03,
		},
		Road = {
			Material = Enum.Material.Cobblestone,
			Color = Color3.fromRGB(146, 142, 136),
			Top = 1.4,
			Jitter = 0.04,
		},
		Curb = {
			Material = Enum.Material.Concrete,
			Color = Color3.fromRGB(176, 178, 176),
			Top = 2.4,
			Jitter = 0.02,
		},
		Lawn = {
			Material = Enum.Material.Grass,
			Color = Color3.fromRGB(98, 124, 74),
			Top = 2.0,
			Jitter = 0.05,
		},
		Wild = {
			Material = Enum.Material.Grass,
			Color = Color3.fromRGB(78, 102, 64),
			Top = 2.0,
			Jitter = 0.06,
		},
	},
}

-- Площадь: декоративное кольцо в мостовой, клумба с деревом, колодец, точка появления
Village.Plaza = {
	InnerRing = { Radius = 0.55, Width = 2.2, Color = Color3.fromRGB(196, 186, 166) }, -- Radius — доля PlazaR
	Planter = {
		Radius = 10,
		Height = 1.6,
		Stone = Color3.fromRGB(150, 150, 156),
		Grass = Color3.fromRGB(96, 128, 70),
	},
	Tree = {
		Scale = 1.5, -- общий масштаб дерева (ствол, ветви, крона)
		Trunk = Color3.fromRGB(122, 92, 66),
		Leaves = { Color3.fromRGB(86, 122, 62), Color3.fromRGB(72, 108, 54), Color3.fromRGB(100, 134, 70) },
	},
	Well = {
		Pos = Vector2.new(-24, -20),
		Stone = Color3.fromRGB(140, 142, 150),
		Roof = Color3.fromRGB(150, 86, 62),
	}, -- стады
	Spawn = {
		Pos = Vector2.new(20, 20), -- стады: юго-восток площади, рядом с магазином
		LookAt = Vector2.new(52, 52), -- игрок появляется лицом к магазину
		Enabled = false, -- в плейсе уже есть точка появления хаба; true — чтобы появляться в деревне
	},
}

-- Стена и ворота (стады)
Village.Wall = {
	Segments = 128,
	Height = 16,
	Thickness = 6,
	Body = { Material = Enum.Material.Slate, Color = Color3.fromRGB(122, 128, 140) },
	Plinth = { Material = Enum.Material.Cobblestone, Color = Color3.fromRGB(104, 108, 116) },
	Cap = { Material = Enum.Material.Concrete, Color = Color3.fromRGB(180, 172, 154) },
	Towers = { -- углы по эллипсу, градусы: 0 = восток, 90 = юг (ворота), 270 = север
		Angles = { 0, 30, 60, 120, 150, 180, 210, 240, 270, 300, 330 },
		Size = 13,
		Height = 24,
	},
	Roof = { Material = Enum.Material.WoodPlanks, Color = Color3.fromRGB(150, 84, 60) },
	Timber = { Material = Enum.Material.Wood, Color = Color3.fromRGB(64, 52, 46) },
	Plaster = { Material = Enum.Material.Plaster, Color = Color3.fromRGB(214, 222, 228) },
}

Village.Gate = {
	Width = 16, -- проём
	Height = 18,
	TowerSize = 16,
	Door = { Material = Enum.Material.WoodPlanks, Color = Color3.fromRGB(118, 82, 56), OpenAngle = 78 },
	Iron = Color3.fromRGB(52, 52, 58),
	Banner = Color3.fromRGB(128, 40, 42),
	Trim = Color3.fromRGB(206, 170, 92),
	SignText = "ГОРОД НАЧАЛ",
}

-- ── Этап 2: постройки, природа, NPC ───────────────────────────────────────

-- Палитры фахверка: светлая штукатурка + тёмный каркас + приглушённая крыша
Village.Palette = {
	Plaster = { Color3.fromRGB(214, 222, 228), Color3.fromRGB(226, 220, 204), Color3.fromRGB(204, 214, 222) },
	Timber = { Color3.fromRGB(64, 52, 46), Color3.fromRGB(78, 62, 52), Color3.fromRGB(58, 58, 62) },
	Roof = {
		Color3.fromRGB(150, 84, 60),
		Color3.fromRGB(122, 92, 72),
		Color3.fromRGB(110, 116, 128),
		Color3.fromRGB(160, 104, 70),
	},
	Stone = Color3.fromRGB(128, 128, 134),
	Door = Color3.fromRGB(96, 66, 46),
	Glass = Color3.fromRGB(42, 54, 68),
	Sign = Color3.fromRGB(96, 68, 48),
	SignText = Color3.fromRGB(236, 206, 132),
}

-- Большой магазин у точки появления (единственная торговая постройка). Стады; перед смотрит на FaceTo.
-- Продаёт то же, что лавка SHOP первой карты: ShopService вешает подсказку на якорь с тегом ShopStall и этим ShopId.
Village.Shop = {
	Pos = Vector2.new(52, 52),
	FaceTo = Vector2.new(0, 0),
	W = 34, -- фасад
	D = 20,
	GroundH = 11, -- высота торгового зала
	UpperH = 8, -- фахверковый второй этаж
	ShopId = "TownMerchant",
	Sign = "SHOP",
	SubSign = "ОРУЖИЕ · ЗЕЛЬЯ · СНАРЯЖЕНИЕ",
	Awning = { Color3.fromRGB(176, 70, 58), Color3.fromRGB(238, 228, 206) },
	Plaster = Color3.fromRGB(230, 222, 204),
	Timber = Color3.fromRGB(70, 54, 44),
	Roof = Color3.fromRGB(156, 82, 58),
	Merchant = {
		Name = "Торговец Олвин",
		Skin = Color3.fromRGB(234, 196, 160),
		Hair = Color3.fromRGB(150, 110, 70),
		Shirt = Color3.fromRGB(70, 104, 120),
		Apron = Color3.fromRGB(110, 70, 44),
		Pants = Color3.fromRGB(64, 56, 52),
		IdleAnimation = "rbxassetid://507766388",
	},
}

-- Жилые дома: расставляются автоматически вдоль улиц (радиальных и кольцевой), лицом к дороге.
-- Кандидат пропускается, если задевает дорогу, стену, площадь, магазин, грядку, мельницу или другой дом.
Village.Houses = {
	Seed = 31,
	Spacing = 30, -- шаг вдоль дороги, стады
	Keep = 0.8, -- доля мест, где ставится дом
	Gap = 3, -- зазор между бордюром и фасадом
	StartAt = 12, -- отступ от начала дороги за краем площади
	WallClear = 0.88, -- углы дома не дальше этой доли эллипса стены
	SkipRoads = { 1, 8 }, -- без домов вдоль главной дороги и прохода к магазину
	Sizes = { -- { W, D, Floors }
		{ 14, 12, 1 },
		{ 16, 12, 2 },
		{ 18, 14, 2 },
		{ 14, 12, 2 },
		{ 16, 12, 1 },
	},
	Extra = {}, -- ручные дома: { Pos = Vector2 (стады), W, D, Floors, Style, FaceTo? }
}

Village.Farm = {
	Pos = Vector2.new(-31, 9), -- центр, единицы карты
	Size = Vector2.new(36, 26), -- стады
	Rows = 5,
	GateSide = "North", -- проход в изгороди к западной дороге
}

Village.Mill = { Pos = Vector2.new(-28, 17), Height = 20, Base = 12, BladeLength = 13, BladeAngle = 20 }

-- Деревья и кусты внутри стены (на газонах) и граница карты
Village.Foliage = {
	Seed = 2024,
	Spacing = 20, -- шаг сетки кандидатов, стады
	Keep = 0.7, -- доля кандидатов, где растёт дерево
	RoadClear = 7, -- отступ от края дороги
	BuildingClear = 6, -- отступ от построек
	WallClear = 0.9, -- не ближе к стене, чем эта доля эллипса
	BushChance = 0.35,
	Leaves = {
		Color3.fromRGB(84, 120, 62),
		Color3.fromRGB(70, 104, 56),
		Color3.fromRGB(98, 132, 70),
		Color3.fromRGB(78, 112, 74),
	},
	Trunk = Color3.fromRGB(104, 78, 58),
}

Village.Wilderness = {
	Seed = 77,
	ForestFrom = 1.07, -- густой лес между стеной и скалами (доли эллипса стены)
	ForestTo = 1.44,
	ForestSpacing = 15,
	CliffScale = 1.5, -- кольцо скал: непроходимая граница
	CliffSegments = 58,
	CliffHeight = { 22, 32 }, -- прыжок ~7 стад, так что и 20 непроходимо
	Rock = { Color3.fromRGB(120, 118, 116), Color3.fromRGB(106, 106, 110), Color3.fromRGB(134, 130, 122) },
	RoadGap = 18, -- полуширина ущелья под главную дорогу
	FarForest = { From = 1.6, To = 2.6, Spacing = 40 }, -- декоративные кроны за скалами, без коллизий
	Mountains = { From = 2.4, To = 2.9, Count = 18, Width = { 120, 180 }, Height = { 60, 120 }, Steps = 5 }, -- хребет на севере, ступенчатые пирамиды
	ExitZ = 53, -- единицы карты: конец дороги за воротами (маркер выхода и невидимый барьер)
}

-- Детали деревни (Props)
Village.Decor = {
	Seed = 9,
	Lamps = { Spacing = 34, Offset = 2.6, Height = 9 }, -- фонари вдоль дорог (Offset — от края дороги)
	PlazaLamps = 8,
	Benches = 6, -- скамьи по кругу площади, лицом к дереву
	FlowerColors = {
		Color3.fromRGB(214, 84, 84),
		Color3.fromRGB(236, 196, 76),
		Color3.fromRGB(176, 120, 206),
		Color3.fromRGB(240, 240, 236),
		Color3.fromRGB(236, 140, 70),
	},
	Boulders = 26, -- валуны на газонах
	FlowerPatches = 40,
	Smoke = true, -- дым из труб (ParticleEmitter)
}

function Village.u(n: number): number
	return n * Village.Unit
end

return Village
