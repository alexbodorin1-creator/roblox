--!strict

-- Блочный (ступенчатый) стартовый город: ровные блоки и чёткие уровни высот вместо террейна.
-- Собирает src/server/Tools/BlockTownBuilder.luau (коды_документация.md, раздел 18).
--
-- Сетка: ячейки Cell × Cell стад внутри Bounds. Зоны применяются по порядку, следующая
-- перекрывает предыдущую. Каждая зона: { x0, z0, x1, z1, Kind, Level }.
-- Level — высота верхней грани блока (y). Уровни:
--   2 — улицы и площадь (на этой высоте стоял весь старый город),
--   3 — газоны (на 1 стад выше улиц: персонаж заходит без прыжка),
--   4 — рыночная терраса (на неё ведёт каменная ступень уровня 3).
-- Газон, соседствующий с более низкой ячейкой, автоматически становится каменным бордюром (Curb).

export type Zone = { any }

local BlockTown = {}

BlockTown.FolderPath = { "World", "SafeZone", "BlockTown" }
BlockTown.Bounds = { -116, -68, 116, 118 } -- внутренние грани стен
BlockTown.Cell = 2
BlockTown.BaseLevel = 2 -- уровень, на котором стоят старые постройки (для подъёма на газоны)
BlockTown.Bottom = -3 -- низ всех блоков

-- Террейн внутри Bounds убирается (бэкап — ServerStorage.MapBackup_BeforeBlockTown).
BlockTown.ClearTerrain = { YFrom = -4, YTo = 80 }

-- Вид блоков. Tile — макс. размер одного блока (видимые швы сетки), Checker — второй тон шахматки.
BlockTown.Kinds = {
	Street = { Material = Enum.Material.Slate, Color = Color3.fromRGB(176, 166, 148), Checker = Color3.fromRGB(160, 150, 134), Tile = 8 },
	Plaza = { Material = Enum.Material.Slate, Color = Color3.fromRGB(190, 180, 160), Checker = Color3.fromRGB(170, 160, 142), Tile = 8 },
	Lawn = { Material = Enum.Material.LeafyGrass, Color = Color3.fromRGB(98, 124, 60), Checker = Color3.fromRGB(90, 116, 56), Tile = 24 },
	Curb = { Material = Enum.Material.Concrete, Color = Color3.fromRGB(198, 190, 172), Checker = Color3.fromRGB(186, 178, 160), Tile = 12 },
	Terrace = { Material = Enum.Material.Slate, Color = Color3.fromRGB(150, 128, 104), Checker = Color3.fromRGB(138, 118, 96), Tile = 8 },
	Step = { Material = Enum.Material.Concrete, Color = Color3.fromRGB(198, 190, 172), Checker = Color3.fromRGB(186, 178, 160), Tile = 8 },
}

local Z = {}
local function zone(x0, z0, x1, z1, kind, level)
	table.insert(Z, { x0, z0, x1, z1, kind, level })
end

-- Основа: весь город — газон.
zone(-116, -68, 116, 118, "Lawn", 3)

-- Улицы (уровень 2)
zone(-98, -68, -88, 96, "Street", 2) -- западная (от бокового прохода на юг)
zone(88, -68, 98, 96, "Street", 2) -- восточная
zone(-98, 84, 98, 96, "Street", 2) -- южный проспект
zone(-98, -24, 98, -12, "Street", 2) -- поперечная через площадь
zone(-8, -68, 8, -24, "Street", 2) -- от ворот к площади
zone(-8, 36, 8, 84, "Street", 2) -- от площади к проспекту

-- Площадь: ступенчатый «круг» из блоков вокруг обелиска (центр ≈ (0, −2), радиус ≈ 40)
zone(-12, -40, 12, -36, "Plaza", 2)
zone(-20, -36, 20, -32, "Plaza", 2)
zone(-28, -32, 28, -28, "Plaza", 2)
zone(-32, -28, 32, -24, "Plaza", 2)
zone(-40, -12, 40, 12, "Plaza", 2)
zone(-36, 12, 36, 20, "Plaza", 2)
zone(-32, 20, 32, 28, "Plaza", 2)
zone(-28, 28, 28, 32, "Plaza", 2)
zone(-20, 32, 20, 36, "Plaza", 2)
zone(-12, 36, 12, 40, "Plaza", 2)
zone(-36, -24, 36, -12, "Plaza", 2) -- центр поперечной улицы — часть площади
zone(-48, -12, 48, 12, "Plaza", 2) -- карманы под лавки торговца и кузнеца (NPCs)

-- Клумба-островок под старым деревом посреди южной дороги (Decor/Tree у (0, 55))
zone(-4, 51, 4, 59, "Lawn", 3)

-- Рыночная терраса на юге (уровень 4) и ступень к ней с проспекта (уровень 3)
zone(-24, 96, 24, 98, "Step", 3)
zone(-24, 98, 24, 118, "Terrace", 4)

BlockTown.Zones = Z

-- Что поднимать на уровень блока под ним (старые постройки стояли на BaseLevel).
-- Пути от workspace; поднимается каждый ребёнок (модель/деталь), идемпотентно (атрибут BlockLift).
BlockTown.Resnap = {
	{ "World", "SafeZone", "Houses" },
	{ "World", "SafeZone", "Decor" },
	{ "World", "SafeZone", "NPCs" },
	{ "World", "SafeZone", "BuildPlots" },
	{ "World", "Environment", "LightingProps", "StreetLamps" },
	{ "World", "Environment", "LightingProps", "PlazaLamps" },
	{ "World", "Environment", "Props", "Trees" },
}
BlockTown.SpawnPath = { "World", "Spawns", "Players", "SpawnLocation" }

-- Башня на фоне убрана по запросу. Чтобы вернуть — задать таблицу Tower
-- { Position, Tiers = {{ширина, высота}, ...}, SpireHeight, Stone, StoneDark, Glow } (см. BlockTownBuilder.buildTower).
BlockTown.Tower = nil

return BlockTown
