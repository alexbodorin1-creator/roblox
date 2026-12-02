--!strict

-- Раскладка пака моделей стартового города («Город Начал») по расширенной карте.
-- Собирает и ставит всё src/server/Tools/TownBuilder.luau (см. коды_документация.md, раздел 16).
--
-- Координаты: x/z в стадах мира, высоту берёт рейкаст в землю (Terrain).
-- Facing — куда смотрит фасад модели (дверь, прилавок, фонарь):
--   0 — на север (−Z, к башне), 180 — на юг, 90 — на запад (−X), −90 — на восток (+X).
-- Модели: House1, House2, StreetLamp, Brazier, Crate, Barrel, Bench, MarketStall —
--   меши из Blender (blender_scripts/town_pack.py → ассет из Config/TownPackAsset);
--   Tree — клон существующего World.SafeZone.Decor.Tree.

export type Placement = {
	Model: string,
	X: number,
	Z: number,
	Facing: number?,
	Name: string?,
}

export type Rect = { number } -- { x0, z0, x1, z1 }

local TownPack = {}

-- Куда ставить: workspace.<путь>. Папка пересоздаётся при каждой сборке.
TownPack.FolderPath = { "World", "SafeZone", "TownPack" }

-- Насколько утопить основание в землю (убирает щели на неровностях рельефа).
TownPack.Sink = 0.15

-- Рельеф (TownBuilder.build({ terrain = true })): идемпотентно.
TownPack.Terrain = {
	GroundY = 2, -- уровень площади
	-- выровнять до GroundY (снести холмы, засеять травой)
	Flatten = {
		{ -124, -76, -64, 128 },
		{ 64, -76, 124, 128 },
		{ -64, 64, 64, 128 },
	} :: { Rect },
	-- замостить (Cobblestone)
	Streets = {
		-- совпадают с улицами Config/BlockTown (для проверки «модели не залезают на улицы»)
		{ -98, -68, -88, 96 }, -- западная улица (от бокового прохода на юг)
		{ 88, -68, 98, 96 }, -- восточная улица
		{ -98, 84, 98, 96 }, -- южный проспект
		{ -8, 40, 8, 84 }, -- от площади на юг
		{ -88, -24, -40, -12 }, -- от площади на запад
		{ 40, -24, 88, -12 }, -- от площади на восток
	} :: { Rect },
	-- грунтовые тропы наружу от боковых проходов (Ground)
	Paths = {
		{ -100, -108, -88, -72 },
		{ 88, -108, 100, -72 },
	} :: { Rect },
}

-- Свет и огонь, которые добавляются к шаблонам (по ключу материала меша).
TownPack.Lights = {
	StreetLamp = { Mesh = "GlowWarm", Light = { Range = 20, Brightness = 1.6, Color = Color3.fromRGB(255, 196, 128) } },
	Brazier = {
		Mesh = "GlowForge",
		Light = { Range = 16, Brightness = 2, Color = Color3.fromRGB(255, 150, 80) },
		Fire = { Size = 5, Heat = 6, Color = Color3.fromRGB(255, 140, 60), SecondaryColor = Color3.fromRGB(255, 220, 120) },
	},
}

-- Ключи материалов без коллизии (стекло, свечение, ткань навесов не мешает бою под ними).
TownPack.NoCollide = { WindowGlass = true, GlowWarm = true, GlowForge = true }

local P = {} :: { Placement }
local function put(model: string, x: number, z: number, facing: number?, name: string?)
	table.insert(P, { Model = model, X = x, Z = z, Facing = facing or 0, Name = name })
end

-- Дома: западная сторона (фасадом на восток, к западной улице), задом к стене x = −118.
put("House1", -108, -45, -90, "House_W1")
put("House2", -109.5, -10, -90, "Shop_W2")
put("House1", -108, 25, -90, "House_W3")
put("House2", -109.5, 60, -90, "Shop_W4")
-- восточная сторона (фасадом на запад)
put("House2", 109.5, -45, 90, "Shop_E1")
put("House1", 108, -10, 90, "House_E2")
put("House2", 109.5, 25, 90, "Shop_E3")
put("House1", 108, 60, 90, "House_E4")
-- южная сторона проспекта (фасадом на север), центр — рынок
put("House2", -100, 108, 0, "Shop_S1")
put("House1", -68, 108.5, 0, "House_S2")
put("House2", -36, 108, 0, "Shop_S3")
put("House2", 36, 108, 0, "Shop_S4")
put("House1", 68, 108.5, 0, "House_S5")
put("House2", 100, 108, 0, "Shop_S6")

-- Рынок напротив проезда от площади
put("MarketStall", -15, 104, 0, "Market_W")
put("MarketStall", 0, 108, 0, "Market_C")
put("MarketStall", 15, 104, 0, "Market_E")
put("Brazier", -21, 100.5) -- на рыночной террасе
put("Brazier", 21, 100.5)
-- прилавки у перекрёстков западной/восточной улиц с поперечными
put("MarketStall", -78, -32, 180, "Stall_W")
put("MarketStall", 78, -32, 180, "Stall_E")

-- Фонари: вдоль западной/восточной улиц (фонарь над улицей), проспекта и проезда на юг
for _, z in { -56, -28, 8, 40, 72 } do
	put("StreetLamp", -86, z, 90)
	put("StreetLamp", 86, z, -90)
end
for _, x in { -76, -44, 44, 76 } do
	put("StreetLamp", x, 82, 180)
end
put("StreetLamp", -10, 46, -90)
put("StreetLamp", 10, 66, 90)

-- Жаровни у боковых проходов в стене (с обеих сторон улицы)
for _, s in { -1, 1 } do
	put("Brazier", s * 84, -63)
	put("Brazier", s * 104, -63)
end

-- Скамьи на газонах лицом к улицам и у проезда на юг
put("Bench", -83, -44, 90)
put("Bench", -83, 24, 90)
put("Bench", 83, -44, -90)
put("Bench", 83, 24, -90)
put("Bench", -14, 74, -90)
put("Bench", 14, 74, 90)

-- Ящики и бочки: в промежутках между домами у стен, у рынка и в углах
local function cluster(x: number, z: number, turn: number)
	put("Crate", x, z, turn)
	put("Barrel", x + 0.3, z + 3.6, 0)
	put("Crate", x + (x < 0 and 3.3 or -3.3), z + 0.8, turn + 25)
end
for _, z in { -27.5, 7.5, 42.5 } do
	cluster(-113, z, 0)
	cluster(113, z, 0)
end
for _, x in { -84, -52, 52, 84 } do
	put("Crate", x, 115, 10)
	put("Barrel", x + 3.4, 115.5, 0)
end
put("Barrel", -22, 106, 0)
put("Crate", -22, 110, 15)
put("Barrel", 22, 106, 0)
put("Crate", 22, 110, -15)
cluster(-112, -64, 0) -- северо-западный угол у прохода
cluster(112, -64, 0)

-- Деревья на газонах (клон существующего дерева города)
for _, t in { { -72, -50 }, { -70, 50 }, { 72, -50 }, { 70, 50 }, { -40, 72 }, { 40, 72 } } do
	put("Tree", t[1], t[2], 0)
end

TownPack.Placements = P

return TownPack
