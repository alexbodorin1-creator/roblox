--!strict

-- Палитра и материалы сцены («Город Начал», «Изумрудные Луга»).
--
-- Каждая деталь мира помечена атрибутом MaterialKey = "<ключ из Styles>".
-- MaterialApplier красит такие детали по этой таблице (при старте сервера и из Studio).
--
-- Variant — необязательная заготовка MaterialVariant. Пока ColorMap пустой
-- или не похож на "rbxassetid://<число>", вариант НЕ создаётся и деталь
-- остаётся на встроенном Material. Чтобы включить свою текстуру — впиши ID:
--   Variant = { Name = "Tower_CityStone", ColorMap = "rbxassetid://123", NormalMap = "rbxassetid://456" }

export type Variant = {
	Name: string,
	ColorMap: string?,
	NormalMap: string?,
	RoughnessMap: string?,
	MetalnessMap: string?,
	StudsPerTile: number?,
}

export type Style = {
	Material: Enum.Material,
	Color: Color3?, -- nil = оставить цвет детали (листва, цветы — у них своя вариация)
	Reflectance: number?,
	Transparency: number?,
	CastShadow: boolean?,
	Variant: Variant?,
}

local Materials = {}

Materials.Attribute = "MaterialKey"

-- Палитра: стилизованная аниме-RPG — сливочные и серо-голубые стены, пастельные крыши, тёмный металл фонарей.
local P = {
	stoneLight = Color3.fromRGB(222, 212, 192),
	stoneMid = Color3.fromRGB(204, 198, 188),
	stoneDark = Color3.fromRGB(150, 158, 172),
	trim = Color3.fromRGB(226, 216, 196),
	marble = Color3.fromRGB(228, 222, 208),
	plaster = Color3.fromRGB(232, 220, 198),
	woodWarm = Color3.fromRGB(124, 88, 58),
	woodPlank = Color3.fromRGB(140, 108, 80),
	woodDark = Color3.fromRGB(86, 60, 42),
	roofRed = Color3.fromRGB(200, 98, 84),
	roofSlate = Color3.fromRGB(106, 134, 176),
	roofBrown = Color3.fromRGB(178, 114, 80),
	metal = Color3.fromRGB(62, 60, 62),
	brass = Color3.fromRGB(150, 124, 86),
	clothGreen = Color3.fromRGB(78, 114, 88),
	clothRust = Color3.fromRGB(126, 78, 62),
	clothBanner = Color3.fromRGB(46, 78, 120),
	-- Neon под Bloom ярче своего цвета: держим свечение приглушённым, иначе выгорает в белый.
	glowWarm = Color3.fromRGB(226, 140, 62),
	glowCrystal = Color3.fromRGB(70, 150, 200),
	glowForge = Color3.fromRGB(232, 104, 44),
	ruin = Color3.fromRGB(164, 158, 142),
	ruinMoss = Color3.fromRGB(114, 128, 90),
	boulder = Color3.fromRGB(124, 120, 110),
	water = Color3.fromRGB(72, 152, 172),
	windowWarm = Color3.fromRGB(255, 214, 152),
	trunk = Color3.fromRGB(96, 70, 50),
	paper = Color3.fromRGB(236, 226, 198),
}
Materials.Palette = P

local M = Enum.Material

Materials.Styles = {
	-- Город
	CityStone = { Material = M.Concrete, Color = P.stoneLight, Variant = { Name = "Tower_CityStone" } },
	CityStoneDark = { Material = M.Concrete, Color = P.stoneDark, Variant = { Name = "Tower_CityStone" } },
	Paving = {
		Material = M.Sandstone,
		Color = Color3.fromRGB(214, 196, 160),
		Variant = { Name = "Tower_Paving" },
	},
	Trim = { Material = M.SmoothPlastic, Color = P.trim },
	Slate = { Material = M.Concrete, Color = P.stoneDark },
	Marble = { Material = M.Marble, Color = P.marble, Reflectance = 0.04 },
	Plaster = { Material = M.SmoothPlastic, Color = P.plaster },
	Brick = { Material = M.Concrete, Color = Color3.fromRGB(178, 128, 104) }, -- приглушённый, без пёстрой кладки

	-- Дерево
	WarmWood = { Material = M.Wood, Color = P.woodWarm, Variant = { Name = "Tower_WarmWood" } },
	WoodPlanks = { Material = M.WoodPlanks, Color = P.woodPlank, Variant = { Name = "Tower_WoodPlanks" } },
	DarkWood = { Material = M.Wood, Color = P.woodDark },
	RoofRed = { Material = M.SmoothPlastic, Color = P.roofRed },
	RoofSlate = { Material = M.SmoothPlastic, Color = P.roofSlate },
	RoofBrown = { Material = M.SmoothPlastic, Color = P.roofBrown },

	-- Металл
	ForgedMetal = {
		Material = M.Metal,
		Color = Color3.fromRGB(46, 46, 54),
		Reflectance = 0.06,
		Variant = { Name = "Tower_ForgedMetal" },
	},
	Brass = { Material = M.Metal, Color = P.brass, Reflectance = 0.12 },

	-- Ткань
	ClothGreen = { Material = M.Fabric, Color = P.clothGreen },
	ClothRust = { Material = M.Fabric, Color = P.clothRust },
	ClothBanner = { Material = M.Fabric, Color = P.clothBanner },
	Paper = { Material = M.SmoothPlastic, Color = P.paper, CastShadow = false },
	Burlap = { Material = M.Fabric, Color = Color3.fromRGB(176, 150, 110) },

	-- Витрина лавки (флаконы)
	PotionHeal = {
		Material = M.Glass,
		Color = Color3.fromRGB(196, 72, 72),
		Transparency = 0.15,
		Reflectance = 0.1,
		CastShadow = false,
	},
	PotionStamina = {
		Material = M.Glass,
		Color = Color3.fromRGB(84, 160, 210),
		Transparency = 0.15,
		Reflectance = 0.1,
		CastShadow = false,
	},

	-- Свечение (без теней, чтобы не было чёрных пятен под фонарями)
	GlowWarm = { Material = M.Neon, Color = P.glowWarm, CastShadow = false }, -- янтарная сердцевина фонаря
	LampGlass = {
		Material = M.Glass,
		Color = Color3.fromRGB(255, 224, 176),
		Transparency = 0.55,
		Reflectance = 0.05,
		CastShadow = false,
	}, -- плафон
	GlowCrystal = { Material = M.Neon, Color = P.glowCrystal, CastShadow = false },
	GlowForge = { Material = M.Neon, Color = P.glowForge, CastShadow = false },

	-- Стекло / вода
	WindowGlass = {
		Material = M.Glass,
		Color = P.windowWarm,
		Transparency = 0.25,
		Reflectance = 0.1,
		CastShadow = false,
	},
	Water = {
		Material = M.Glass,
		Color = P.water,
		Transparency = 0.35,
		Reflectance = 0.15,
		CastShadow = false,
	},

	-- Руины и природа
	RuinStone = { Material = M.Cobblestone, Color = P.ruin, Variant = { Name = "Tower_RuinStone" } },
	RuinMoss = { Material = M.Cobblestone, Color = P.ruinMoss, Variant = { Name = "Tower_RuinStone" } },
	RuinMarble = { Material = M.Marble, Color = Color3.fromRGB(206, 200, 186) },
	RuinSlate = { Material = M.Slate, Color = Color3.fromRGB(130, 126, 116) },
	Boulder = { Material = M.Rock, Color = P.boulder },
	Trunk = { Material = M.Wood, Color = P.trunk },
	Foliage = { Material = M.LeafyGrass }, -- цвет листвы оставляем (своя вариация)
	Flower = { Material = M.SmoothPlastic, CastShadow = false },

	-- Круглый хаб (Config/Hub, Tools/HubBuilder): чистые стилизованные поверхности без шума
	HubLawn = { Material = M.Grass, Color = Color3.fromRGB(98, 132, 74) },
	HubPaving = { Material = M.Sand, Color = Color3.fromRGB(226, 208, 170) }, -- песочно-кремовая мостовая
	HubPlaza = { Material = M.Sand, Color = Color3.fromRGB(238, 224, 192) },
	HubStoneRim = { Material = M.Concrete, Color = Color3.fromRGB(178, 184, 196) }, -- светлый серо-голубой камень
	HubWall = { Material = M.Concrete, Color = Color3.fromRGB(226, 216, 196) }, -- кремовая стена
	HubWallCap = { Material = M.Concrete, Color = Color3.fromRGB(196, 190, 182) },
	HubTower = { Material = M.Concrete, Color = Color3.fromRGB(156, 166, 184) }, -- серо-голубые башни/цоколи
	Bronze = { Material = M.Metal, Color = Color3.fromRGB(184, 128, 68), Reflectance = 0.12 },
	Steel = { Material = M.Metal, Color = Color3.fromRGB(196, 202, 212), Reflectance = 0.15 },
	StoneBlue = { Material = M.Concrete, Color = Color3.fromRGB(132, 142, 160) }, -- валуны поляны
	AwningRed = { Material = M.Fabric, Color = Color3.fromRGB(210, 86, 76), CastShadow = false },
	AwningBlue = { Material = M.Fabric, Color = Color3.fromRGB(82, 132, 200), CastShadow = false },
	AwningGold = { Material = M.Fabric, Color = Color3.fromRGB(230, 178, 70), CastShadow = false },
	AwningCream = { Material = M.Fabric, Color = Color3.fromRGB(246, 234, 208), CastShadow = false },
	-- Фонарь хаба: тёплая сердцевина из стекла (без Neon) — цвет и свет ведёт цикл суток (DayNight.Glow.Lamps)
	LampCore = {
		Material = M.Glass,
		Color = Color3.fromRGB(150, 112, 74),
		Transparency = 0.2,
		Reflectance = 0.05,
		CastShadow = false,
	},

	-- Заглушки NPC
	NpcPlaceholder = { Material = M.ForceField, Color = P.glowWarm, CastShadow = false },
} :: { [string]: Style }

function Materials.get(key: string): Style?
	return Materials.Styles[key]
end

return Materials
