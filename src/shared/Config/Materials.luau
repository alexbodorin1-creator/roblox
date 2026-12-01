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

-- Базовая палитра: тёплый светлый камень, тёмное дерево, приглушённые акценты.
local P = {
	stoneLight = Color3.fromRGB(198, 188, 168),
	stoneMid = Color3.fromRGB(168, 160, 146),
	stoneDark = Color3.fromRGB(138, 131, 119),
	trim = Color3.fromRGB(216, 207, 186),
	marble = Color3.fromRGB(228, 222, 208),
	plaster = Color3.fromRGB(230, 219, 196),
	woodWarm = Color3.fromRGB(124, 88, 58),
	woodPlank = Color3.fromRGB(140, 108, 80),
	woodDark = Color3.fromRGB(86, 60, 42),
	roofRed = Color3.fromRGB(136, 74, 60),
	roofSlate = Color3.fromRGB(84, 96, 118),
	roofBrown = Color3.fromRGB(118, 82, 58),
	metal = Color3.fromRGB(62, 60, 62),
	brass = Color3.fromRGB(150, 124, 86),
	clothGreen = Color3.fromRGB(78, 114, 88),
	clothRust = Color3.fromRGB(126, 78, 62),
	clothBanner = Color3.fromRGB(46, 78, 120),
	-- Neon под Bloom ярче своего цвета: держим свечение приглушённым, иначе выгорает в белый.
	glowWarm = Color3.fromRGB(186, 116, 62),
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
	CityStone = { Material = M.Cobblestone, Color = P.stoneLight, Variant = { Name = "Tower_CityStone" } },
	CityStoneDark = { Material = M.Cobblestone, Color = P.stoneDark, Variant = { Name = "Tower_CityStone" } },
	Paving = { Material = M.Cobblestone, Color = P.stoneMid, Variant = { Name = "Tower_Paving" } },
	Trim = { Material = M.Limestone, Color = P.trim },
	Slate = { Material = M.Slate, Color = P.stoneDark },
	Marble = { Material = M.Marble, Color = P.marble, Reflectance = 0.04 },
	Plaster = { Material = M.Plaster, Color = P.plaster },
	Brick = { Material = M.Brick, Color = Color3.fromRGB(118, 88, 76) },

	-- Дерево
	WarmWood = { Material = M.Wood, Color = P.woodWarm, Variant = { Name = "Tower_WarmWood" } },
	WoodPlanks = { Material = M.WoodPlanks, Color = P.woodPlank, Variant = { Name = "Tower_WoodPlanks" } },
	DarkWood = { Material = M.Wood, Color = P.woodDark },
	RoofRed = { Material = M.WoodPlanks, Color = P.roofRed },
	RoofSlate = { Material = M.WoodPlanks, Color = P.roofSlate },
	RoofBrown = { Material = M.WoodPlanks, Color = P.roofBrown },

	-- Металл
	ForgedMetal = { Material = M.Metal, Color = P.metal, Reflectance = 0.06, Variant = { Name = "Tower_ForgedMetal" } },
	Brass = { Material = M.Metal, Color = P.brass, Reflectance = 0.12 },

	-- Ткань
	ClothGreen = { Material = M.Fabric, Color = P.clothGreen },
	ClothRust = { Material = M.Fabric, Color = P.clothRust },
	ClothBanner = { Material = M.Fabric, Color = P.clothBanner },
	Paper = { Material = M.SmoothPlastic, Color = P.paper, CastShadow = false },
	Burlap = { Material = M.Fabric, Color = Color3.fromRGB(176, 150, 110) },

	-- Витрина лавки (флаконы)
	PotionHeal = { Material = M.Glass, Color = Color3.fromRGB(196, 72, 72), Transparency = 0.15, Reflectance = 0.1, CastShadow = false },
	PotionStamina = { Material = M.Glass, Color = Color3.fromRGB(84, 160, 210), Transparency = 0.15, Reflectance = 0.1, CastShadow = false },

	-- Свечение (без теней, чтобы не было чёрных пятен под фонарями)
	GlowWarm = { Material = M.Neon, Color = P.glowWarm, Transparency = 0.25, CastShadow = false },
	GlowCrystal = { Material = M.Neon, Color = P.glowCrystal, CastShadow = false },
	GlowForge = { Material = M.Neon, Color = P.glowForge, CastShadow = false },

	-- Стекло / вода
	WindowGlass = { Material = M.Glass, Color = P.windowWarm, Transparency = 0.25, Reflectance = 0.1, CastShadow = false },
	Water = { Material = M.Glass, Color = P.water, Transparency = 0.35, Reflectance = 0.15, CastShadow = false },

	-- Руины и природа
	RuinStone = { Material = M.Cobblestone, Color = P.ruin, Variant = { Name = "Tower_RuinStone" } },
	RuinMoss = { Material = M.Cobblestone, Color = P.ruinMoss, Variant = { Name = "Tower_RuinStone" } },
	RuinMarble = { Material = M.Marble, Color = Color3.fromRGB(206, 200, 186) },
	RuinSlate = { Material = M.Slate, Color = Color3.fromRGB(130, 126, 116) },
	Boulder = { Material = M.Rock, Color = P.boulder },
	Trunk = { Material = M.Wood, Color = P.trunk },
	Foliage = { Material = M.LeafyGrass }, -- цвет листвы оставляем (своя вариация)
	Flower = { Material = M.SmoothPlastic, CastShadow = false },

	-- Заглушки NPC
	NpcPlaceholder = { Material = M.ForceField, Color = P.glowWarm, CastShadow = false },
} :: { [string]: Style }

function Materials.get(key: string): Style?
	return Materials.Styles[key]
end

return Materials
