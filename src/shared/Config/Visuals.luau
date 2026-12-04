--!strict

-- Графика: стартовый свет (до запуска цикла суток), пост-эффекты, листва, фонари и оптимизация.
-- Стиль — чистая стилизованная аниме-RPG: цветные холодные тени без черноты, тёплый свет,
-- спокойные пастельные материалы, выраженная воздушная перспектива.
-- Применяют: Util/VisualsApplier (старт сервера и Studio) и Tools/LightingTuner (фонари, тени, коллизии).
-- В игре время суток ведёт Config/DayNight — его пресеты перекрывают цвета Lighting/Atmosphere/CC.

local Visuals = {}

-- Lighting.Technology из скрипта не меняется (только в окне Properties): Lighting → Technology = Future.
Visuals.Technology = "Future"

local rgb = Color3.fromRGB

Visuals.Lighting = {
	ClockTime = 16.3,
	GeographicLatitude = 38,
	Brightness = 2.5,
	ExposureCompensation = 0,
	Ambient = rgb(110, 120, 145), -- тени без черноты: холодно-голубые
	OutdoorAmbient = rgb(135, 145, 170),
	ColorShift_Top = rgb(255, 232, 198), -- тёплое солнце
	ColorShift_Bottom = rgb(120, 138, 176), -- холодный отражённый снизу
	EnvironmentDiffuseScale = 0.75,
	EnvironmentSpecularScale = 0.55,
	GlobalShadows = true,
	ShadowSoftness = 0.2,
	FogStart = 0,
	FogEnd = 100000, -- туман выключен: глубину даёт Atmosphere
}

-- Воздушная перспектива: Offset 0.2 — ближний план чистый, дальние горы уходят в голубую дымку.
Visuals.Atmosphere = {
	Density = 0.3,
	Offset = 0.2,
	Color = rgb(200, 216, 236),
	Decay = rgb(112, 108, 156),
	Glare = 0.35,
	Haze = 1.6,
}

Visuals.ColorCorrection = {
	Enabled = true,
	Brightness = 0,
	Contrast = 0.08,
	Saturation = 0.15, -- сочно, но без кислотности (палитра материалов сама приглушённая)
	TintColor = rgb(255, 250, 244),
}

-- Bloom умеренный: высокий порог — светятся только неон и солнце, белые стены не «горят».
Visuals.Bloom = { Enabled = true, Intensity = 0.3, Size = 24, Threshold = 1.8 }
Visuals.SunRays = { Enabled = true, Intensity = 0.04, Spread = 0.5 }
Visuals.DepthOfField = { Enabled = false } -- мешает читать бой

Visuals.Sky = { SunAngularSize = 14, MoonAngularSize = 11 }

-- Террейна в плейсе больше нет (раздел 19) — цвета ниже действуют, только если его вернуть из бэкапа.
Visuals.Terrain = {
	Decoration = true,
	Colors = {
		Grass = rgb(96, 128, 72),
		LeafyGrass = rgb(92, 122, 66),
		Ground = rgb(150, 124, 92),
		Rock = rgb(124, 124, 132),
		Cobblestone = rgb(206, 188, 154),
	},
}

-- Кроны деревьев (MaterialKey = "Foliage"): соседние оливково-изумрудные оттенки, выбор по позиции.
Visuals.Foliage = {
	Key = "Foliage",
	Palette = {
		rgb(84, 122, 66),
		rgb(96, 134, 72),
		rgb(108, 138, 76),
		rgb(78, 114, 70),
	},
}

-- Фонари и оптимизация света (Tools/LightingTuner; вызывается в конце TownBuilder.build).
Visuals.Lamps = {
	GlowKey = "GlowWarm", -- сердцевина фонаря (Neon)
	CoreScale = 0.72, -- сердцевина уменьшается, вокруг — стеклянный плафон исходного размера
	ShellScale = 1.06,
	Shell = {
		Material = Enum.Material.Glass,
		Color = rgb(255, 224, 176),
		Transparency = 0.55,
		Reflectance = 0.05,
	},
	-- Тени — только у ключевых источников. Фонари хаба (Tools/HubBuilder) помечены атрибутом модели
	-- LampKey (true — площадь/перекрёстки, false — остальные); для прочего света — зоны KeyZones.
	KeyZones = {} :: { any },
	Key = { Shadows = true, Range = 18, Brightness = 1.3 },
	Minor = { Shadows = false, MaxRange = 13, MaxBrightness = 0.9 },
	-- Мелкий декор: без теней и коллизий (меньше работы физике и теням).
	SmallDecor = {
		MaxSize = 1.6,
		Roots = { { "World", "SafeZone" }, { "World", "Environment" }, { "World", "CombatArea" } },
	},
	-- Ключи материалов, которые никогда не отбрасывают тени.
	NoShadowKeys = { "GlowWarm", "GlowForge", "GlowCrystal", "WindowGlass", "Flower", "Paper", "LampGlass" },
}

return Visuals
