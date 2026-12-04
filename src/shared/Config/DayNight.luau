--!strict

-- 24-часовой цикл суток (коды_документация.md, раздел 18).
-- Считается на каждом клиенте по серверному времени (workspace:GetServerTimeNow) — у всех игроков
-- одно и то же время, без сетевого трафика. Логика — src/shared/Util/DayNightLighting.luau,
-- запуск — src/client/DayNightController.luau.
--
-- Переопределение на лету (сервер/админ/Studio) — атрибуты Lighting:
--   DayNightFreezeHour = 21     — остановить время на 21:00 (удалить атрибут — снова идёт);
--   DayNightMinutesPerDay = 6   — скорость (минут реального времени на сутки).

local DayNight = {}

DayNight.Enabled = true
DayNight.MinutesPerDay = 24 -- 1 игровой час = 1 реальная минута
DayNight.StartHour = 9 -- сдвиг: какое время в «нулевой» момент серверных часов
DayNight.UpdateHz = 30 -- как часто обновлять Lighting
DayNight.LightsHz = 4 -- как часто обновлять фонари/окна

-- Ключевые кадры (час → пресет), между ними — плавная интерполяция по кругу суток.
-- Lights: 0 — фонари и окна выключены, 1 — горят полностью.
export type Preset = {
	Brightness: number,
	Exposure: number,
	Ambient: Color3,
	Outdoor: Color3,
	Top: Color3,
	Bottom: Color3,
	AtmColor: Color3,
	AtmDecay: Color3,
	AtmDensity: number,
	AtmOffset: number,
	AtmHaze: number,
	AtmGlare: number,
	Tint: Color3,
	Contrast: number,
	Saturation: number,
	Bloom: number,
	Lights: number,
}

local rgb = Color3.fromRGB

-- Стиль: чистая стилизованная аниме-RPG — цветные холодные тени без черноты, тёплый свет,
-- выраженная воздушная перспектива (Offset ~0.2: город чистый, дальние горы уходят в дымку).

local DAY: Preset = {
	Brightness = 2.5,
	Exposure = 0,
	Ambient = rgb(110, 120, 145), -- закрытые места: голубоватая тень
	Outdoor = rgb(135, 145, 170), -- тени на улице: холодно-синие, не чёрные
	Top = rgb(255, 232, 198), -- тёплое солнце
	Bottom = rgb(120, 138, 176), -- холодный отражённый свет снизу
	AtmColor = rgb(200, 216, 236), -- мягкая голубая дымка
	AtmDecay = rgb(112, 108, 156), -- приглушённый сине-фиолетовый задний план
	AtmDensity = 0.3,
	AtmOffset = 0.2,
	AtmHaze = 1.6,
	AtmGlare = 0.35,
	Tint = rgb(255, 250, 244),
	Contrast = 0.08,
	Saturation = 0.15,
	Bloom = 0.3,
	Lights = 0,
}

local NIGHT: Preset = {
	Brightness = 0.9, -- луна: мягкая, чтобы тёплые окна и фонари читались на фоне
	Exposure = 0.25,
	Ambient = rgb(58, 60, 104),
	Outdoor = rgb(78, 82, 132),
	Top = rgb(140, 150, 226),
	Bottom = rgb(44, 36, 90),
	AtmColor = rgb(78, 78, 140),
	AtmDecay = rgb(56, 46, 118),
	AtmDensity = 0.32,
	AtmOffset = 0.2,
	AtmHaze = 1.6,
	AtmGlare = 0,
	Tint = rgb(222, 216, 255),
	Contrast = 0.14, -- ночью контраст выразительнее
	Saturation = 0.1,
	Bloom = 0.5,
	Lights = 1,
}

local function with(base: Preset, changes): Preset
	local t = table.clone(base)
	for k, v in changes do
		(t :: any)[k] = v
	end
	return t
end

DayNight.Keyframes = {
	{ Hour = 0, Preset = NIGHT },
	{ Hour = 4.8, Preset = NIGHT },
	{ -- рассвет: розово-персиковый
		Hour = 6.3,
		Preset = with(DAY, {
			Brightness = 1.8,
			Exposure = 0.12,
			Ambient = rgb(108, 108, 140),
			Outdoor = rgb(140, 126, 160),
			Top = rgb(255, 176, 140),
			Bottom = rgb(96, 90, 140),
			AtmColor = rgb(236, 190, 182),
			AtmDecay = rgb(140, 112, 164),
			AtmDensity = 0.31,
			AtmHaze = 1.9,
			AtmGlare = 0.55,
			Tint = rgb(255, 238, 230),
			Bloom = 0.38,
			Lights = 0.5,
		}),
	},
	{ Hour = 8.5, Preset = DAY },
	{ Hour = 15, Preset = DAY },
	{ -- золотой час: длинные тени, тёплое свечение
		Hour = 17.2,
		Preset = with(DAY, {
			Brightness = 2.35,
			Exposure = 0.04,
			Ambient = rgb(112, 116, 146),
			Outdoor = rgb(140, 138, 166),
			Top = rgb(255, 212, 160),
			Bottom = rgb(112, 120, 168),
			AtmColor = rgb(236, 210, 186),
			AtmDecay = rgb(126, 108, 160),
			AtmHaze = 1.8,
			AtmGlare = 0.55,
			Tint = rgb(255, 244, 230),
			Bloom = 0.32,
		}),
	},
	{ -- закат: оранжево-малиновый
		Hour = 18.6,
		Preset = with(DAY, {
			Brightness = 1.9,
			Exposure = 0.1,
			Ambient = rgb(104, 96, 132),
			Outdoor = rgb(138, 116, 150),
			Top = rgb(255, 150, 100),
			Bottom = rgb(100, 82, 144),
			AtmColor = rgb(240, 168, 140),
			AtmDecay = rgb(122, 86, 150),
			AtmDensity = 0.31,
			AtmHaze = 2.1,
			AtmGlare = 0.75,
			Tint = rgb(255, 230, 216),
			Contrast = 0.1,
			Bloom = 0.42,
			Lights = 0.6,
		}),
	},
	{ -- сумерки: сине-фиолетовые
		Hour = 19.7,
		Preset = with(NIGHT, {
			Brightness = 1.2,
			Exposure = 0.22,
			Ambient = rgb(70, 62, 112),
			Outdoor = rgb(98, 88, 152),
			Top = rgb(172, 136, 224),
			Bottom = rgb(66, 46, 106),
			AtmColor = rgb(112, 96, 170),
			AtmDecay = rgb(84, 60, 140),
			AtmHaze = 1.8,
			Tint = rgb(224, 210, 255),
			Bloom = 0.5,
			Lights = 1,
		}),
	},
	{ Hour = 21, Preset = NIGHT },
}

-- Что светится ночью. Ключи — атрибут MaterialKey деталей.
DayNight.Glow = {
	-- фонари, лампы: PointLight/SpotLight внутри включаются, неон разгорается
	-- сердцевина фонаря: днём стекло, с сумерек (Lights ≥ Threshold) — тёплый Neon
	Lamps = {
		Keys = { "GlowWarm", "LampCore" },
		DayColor = rgb(118, 92, 66),
		NightColor = rgb(214, 104, 42),
		LightScale = { 0, 1.4 },
		NightMaterial = Enum.Material.Neon,
		Threshold = 0.3,
	},
	-- стеклянный плафон: ночью мягкий тёплый ореол вокруг сердцевины (полупрозрачный Neon)
	Shells = {
		Keys = { "LampGlass" },
		NightColor = rgb(236, 150, 78),
		NightMaterial = Enum.Material.Neon,
		NightTransparency = 0.6,
		Threshold = 0.3,
	},
	-- окна домов: днём стекло, ночью тёплый свет изнутри
	Windows = {
		Keys = { "WindowGlass" },
		NightColor = rgb(206, 100, 44),
		NightMaterial = Enum.Material.Neon,
		Threshold = 0.35,
	},
	-- жаровни и кузня горят всегда, ночью их свет сильнее
	Fires = { Keys = { "GlowForge" }, LightScale = { 0.6, 1.3 } },
}

return DayNight
