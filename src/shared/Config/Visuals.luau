--!strict

-- Графика стартовой локации: свет, атмосфера, цветокоррекция, цвета рельефа и листвы.
-- Применяет src/shared/Util/VisualsApplier.luau (на старте сервера и из Studio, см. коды_документация.md, раздел 17).
--
-- Идея кадра: позднее послеобеденное солнце (~16:20) с юго-запада — длинные объёмные тени
-- от домов и стен через улицы, тёплый свет и холодноватые тени, лёгкая дымка к дальним стенам
-- и горам. Контраст умеренный, насыщенность чуть ниже стандартной, чтобы зелень не «кислила».

local Visuals = {}

-- Lighting.Technology из скрипта не меняется (только в окне Properties):
-- Lighting → Technology = Future. На слабых устройствах Roblox сам понижает качество.
Visuals.Technology = "Future"

Visuals.Lighting = {
	ClockTime = 16.3, -- солнце ~25° над горизонтом: длинные тени, но кадр ещё дневной
	GeographicLatitude = 38,
	Brightness = 2.4,
	ExposureCompensation = 0.05,
	Ambient = Color3.fromRGB(70, 72, 84), -- внутренние/закрытые места: прохладная тень
	OutdoorAmbient = Color3.fromRGB(122, 126, 140), -- тени на улице: голубоватые, не чёрные
	ColorShift_Top = Color3.fromRGB(255, 226, 186), -- тёплый солнечный свет
	ColorShift_Bottom = Color3.fromRGB(70, 78, 96), -- отражённый от земли: холодный
	EnvironmentDiffuseScale = 0.55,
	EnvironmentSpecularScale = 0.45,
	GlobalShadows = true,
	ShadowSoftness = 0.18, -- чёткие тени читаются лучше в бою
	FogStart = 0,
	FogEnd = 100000, -- туман отключён: глубину даёт Atmosphere
}

-- Дымка: город (до ~120 стад) почти чистый, стены и горы за ним уходят в тёплую голубизну.
Visuals.Atmosphere = {
	Density = 0.27,
	Offset = 0.06,
	Color = Color3.fromRGB(199, 205, 214),
	Decay = Color3.fromRGB(122, 138, 160),
	Glare = 0.25,
	Haze = 1.2,
}

Visuals.ColorCorrection = {
	Enabled = true,
	Brightness = 0,
	Contrast = 0.1,
	Saturation = -0.06,
	TintColor = Color3.fromRGB(255, 249, 240),
}

Visuals.Bloom = { Enabled = true, Intensity = 0.25, Size = 24, Threshold = 1.8 }
Visuals.SunRays = { Enabled = true, Intensity = 0.04, Spread = 0.5 }
Visuals.DepthOfField = { Enabled = false } -- мешает читать бой, держим выключенным

Visuals.Sky = { SunAngularSize = 14, MoonAngularSize = 11 }

-- Цвета материалов рельефа: приглушённая тёплая гамма под камень города (CityStone) и дерево.
Visuals.Terrain = {
	Decoration = true, -- анимированная трава на Grass
	Colors = {
		Grass = Color3.fromRGB(104, 126, 64),
		LeafyGrass = Color3.fromRGB(92, 118, 58),
		Ground = Color3.fromRGB(128, 108, 82),
		Mud = Color3.fromRGB(104, 90, 72),
		Rock = Color3.fromRGB(118, 114, 106),
		Slate = Color3.fromRGB(104, 102, 96),
		Basalt = Color3.fromRGB(78, 76, 74),
		Cobblestone = Color3.fromRGB(150, 140, 122),
		Sand = Color3.fromRGB(196, 180, 144),
	},
}

-- Кроны деревьев (детали с MaterialKey = "Foliage"): три соседних оттенка вместо одного,
-- выбор по позиции детали — стабильно между запусками. Перекликаются с Grass/LeafyGrass.
Visuals.Foliage = {
	Key = "Foliage",
	Palette = {
		Color3.fromRGB(84, 112, 52),
		Color3.fromRGB(98, 126, 58),
		Color3.fromRGB(110, 128, 62),
		Color3.fromRGB(76, 104, 56),
	},
}

return Visuals
