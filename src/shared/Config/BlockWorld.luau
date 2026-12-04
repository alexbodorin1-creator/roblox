--!strict

-- Блочный ландшафт вокруг города (вместо террейна): долина боёв на севере, холмы и горы по краям.
-- Высоты — снимок старого террейна (Config/BlockWorldHeights), собирает
-- src/server/Tools/BlockWorldBuilder.luau (коды_документация.md, раздел 19).

local BlockWorld = {}

BlockWorld.FolderPath = { "World", "Landscape" }

-- Город и стены строит BlockTownBuilder: клетки, задевающие этот прямоугольник, пропускаются.
BlockWorld.Exclude = { -120, -72, 120, 120 }

BlockWorld.Bottom = -8 -- низ всех блоков
BlockWorld.FloorLevel = 2 -- уровень пола долины (как у улиц города)
BlockWorld.WalkableMax = 9 -- ниже — ступени по 1 стад (проходимо пешком и рывком)
BlockWorld.TerraceStep = 4 -- выше — террасы по 4 стада (холмы и горы — фон и граница карты)
BlockWorld.SmoothFrom = 8 -- от этой высоты рельеф сглаживается 3×3 перед террасированием
BlockWorld.CapThickness = 1.2 -- толщина травяной/тропиночной «шапки» на террасах
BlockWorld.Tile = 16 -- макс. размер блока (видимые швы)
BlockWorld.RockFrom = 41 -- скала (по старому материалу) только выше этой высоты, ниже — трава
BlockWorld.PeakFrom = 49 -- выше — всегда камень

local rgb = Color3.fromRGB
BlockWorld.Kinds = {
	Grass = {
		Material = Enum.Material.Grass,
		Low = rgb(96, 128, 72),
		High = rgb(120, 136, 84),
		Checker = 0.04,
	},
	Path = {
		Material = Enum.Material.Ground,
		Low = rgb(160, 132, 96),
		High = rgb(160, 132, 96),
		Checker = 0.03,
	},
	Stone = {
		Material = Enum.Material.Sandstone,
		Low = rgb(214, 196, 160),
		High = rgb(214, 196, 160),
		Checker = 0.03,
	},
	Rock = {
		Material = Enum.Material.Concrete,
		Low = rgb(132, 134, 146),
		High = rgb(156, 158, 170),
		Checker = 0.04,
	}, -- серо-голубой камень вершин
}
BlockWorld.Body = { Material = Enum.Material.Concrete, Color = rgb(116, 110, 112), Checker = 0.04 } -- бока террас: спокойные, без пестроты
-- Checker — разброс яркости блоков (детерминированный «шум» по позиции), а не строгая шахматка.

-- Что посадить на новые высоты (вне города). Папки и крупные модели (> 40 стад) разбираются на части.
BlockWorld.Resnap = {
	{ "World", "CombatArea" },
	{ "World", "Environment", "Props" },
	{ "World", "Environment", "Ruins" },
	{ "World", "Environment", "LightingProps", "RuinBeacons" },
	{ "World", "Spawns", "Enemies" },
}

return BlockWorld
