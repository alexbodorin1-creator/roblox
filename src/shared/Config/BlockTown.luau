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
BlockTown.Bounds = { -120, -72, 120, 120 } -- совпадает с BlockWorld.Exclude: без щелей до ландшафта
BlockTown.Cell = 2
BlockTown.BaseLevel = 2 -- уровень, на котором стоят старые постройки (для подъёма на газоны)
BlockTown.Bottom = -3 -- низ всех блоков

-- Террейн внутри Bounds убирается (бэкап — ServerStorage.MapBackup_BeforeBlockTown).
BlockTown.ClearTerrain = { YFrom = -4, YTo = 80 }

-- Вид блоков. Tile — макс. размер одного блока (видимые швы сетки), Checker — второй тон шахматки.
-- Стиль: спокойные тёплые поверхности без «реалистичного шума» — на мостовой читаются тени и свет фонарей.
BlockTown.Kinds = {
	Street = {
		Material = Enum.Material.Sandstone,
		Color = Color3.fromRGB(206, 184, 146),
		Checker = Color3.fromRGB(198, 177, 140),
		Tile = 8,
	},
	Plaza = {
		Material = Enum.Material.Sandstone,
		Color = Color3.fromRGB(214, 192, 154),
		Checker = Color3.fromRGB(206, 185, 148),
		Tile = 8,
	},
	Lawn = {
		Material = Enum.Material.Grass,
		Color = Color3.fromRGB(96, 128, 72),
		Checker = Color3.fromRGB(92, 123, 69),
		Tile = 24,
	},
	Curb = {
		Material = Enum.Material.Concrete,
		Color = Color3.fromRGB(190, 182, 166),
		Checker = Color3.fromRGB(184, 176, 160),
		Tile = 12,
	},
	Terrace = {
		Material = Enum.Material.Sandstone,
		Color = Color3.fromRGB(200, 164, 128),
		Checker = Color3.fromRGB(192, 158, 122),
		Tile = 8,
	},
	Step = {
		Material = Enum.Material.Concrete,
		Color = Color3.fromRGB(190, 182, 166),
		Checker = Color3.fromRGB(184, 176, 160),
		Tile = 8,
	},
}

local Z = {}
local function zone(x0, z0, x1, z1, kind, level)
	table.insert(Z, { x0, z0, x1, z1, kind, level })
end

-- Основа под круглым хабом (Config/Hub): ровный газон на уровне 2. Улицы, площадь и дворики
-- теперь — цилиндрические диски хаба (Tools/HubBuilder); прежние зоны — в истории git.
zone(-120, -72, 120, 120, "Lawn", 2)

BlockTown.Zones = Z

-- Что поднимать на уровень блока под ним (старые постройки стояли на BaseLevel).
-- Пути от workspace; поднимается каждый ребёнок (модель/деталь), идемпотентно (атрибут BlockLift).
BlockTown.Resnap = {} -- модели хаба ставит HubBuilder/TownBuilder рейкастом
BlockTown.SpawnPath = { "World", "Spawns", "Players", "SpawnLocation" }

-- Башня на фоне убрана по запросу. Чтобы вернуть — задать таблицу Tower
-- { Position, Tiers = {{ширина, высота}, ...}, SpireHeight, Stone, StoneDark, Glow } (см. BlockTownBuilder.buildTower).
BlockTown.Tower = nil

return BlockTown
