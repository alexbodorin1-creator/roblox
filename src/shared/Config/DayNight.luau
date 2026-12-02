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
	AtmHaze: number,
	AtmGlare: number,
	Tint: Color3,
	Contrast: number,
	Saturation: number,
	Bloom: number,
	Lights: number,
}

local rgb = Color3.fromRGB

local NIGHT: Preset = {
	Brightness = 0.9, -- луна: мягкая, чтобы тёплые фонари читались на фоне
	Exposure = 0.25,
	Ambient = rgb(44, 38, 82),
	Outdoor = rgb(66, 58, 118),
	Top = rgb(132, 140, 220),
	Bottom = rgb(40, 28, 76),
	AtmColor = rgb(70, 64, 124),
	AtmDecay = rgb(50, 38, 104),
	AtmDensity = 0.34,
	AtmHaze = 1.6,
	AtmGlare = 0,
	Tint = rgb(222, 214, 255),
	Contrast = 0.16,
	Saturation = -0.04,
	Bloom = 0.55,
	Lights = 1,
}

local DAY: Preset = {
	Brightness = 2.6,
	Exposure = 0,
	Ambient = rgb(74, 76, 88),
	Outdoor = rgb(128, 130, 142),
	Top = rgb(255, 240, 214),
	Bottom = rgb(74, 80, 96),
	AtmColor = rgb(200, 206, 216),
	AtmDecay = rgb(122, 138, 160),
	AtmDensity = 0.26,
	AtmHaze = 1.0,
	AtmGlare = 0.2,
	Tint = rgb(255, 252, 246),
	Contrast = 0.1,
	Saturation = -0.04,
	Bloom = 0.25,
	Lights = 0,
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
			Exposure = 0.15,
			Outdoor = rgb(124, 108, 142),
			Top = rgb(255, 172, 136),
			Bottom = rgb(80, 64, 110),
			AtmColor = rgb(222, 174, 166),
			AtmDecay = rgb(146, 116, 160),
			AtmDensity = 0.3,
			AtmHaze = 1.8,
			AtmGlare = 0.5,
			Tint = rgb(255, 236, 228),
			Bloom = 0.4,
			Lights = 0.5,
		}),
	},
	{ Hour = 8.5, Preset = DAY },
	{ Hour = 15, Preset = DAY },
	{ -- золотой час: длинные тени, тёплый свет
		Hour = 17.2,
		Preset = with(DAY, {
			Brightness = 2.4,
			Exposure = 0.05,
			Outdoor = rgb(122, 120, 140),
			Top = rgb(255, 210, 160),
			Bottom = rgb(80, 74, 104),
			AtmColor = rgb(214, 196, 178),
			AtmDecay = rgb(130, 120, 156),
			AtmDensity = 0.28,
			AtmHaze = 1.4,
			AtmGlare = 0.4,
			Tint = rgb(255, 244, 230),
			Lights = 0,
		}),
	},
	{ -- закат: оранжево-малиновое небо
		Hour = 18.6,
		Preset = with(DAY, {
			Brightness = 1.9,
			Exposure = 0.12,
			Ambient = rgb(70, 60, 90),
			Outdoor = rgb(120, 96, 126),
			Top = rgb(255, 146, 96),
			Bottom = rgb(84, 56, 104),
			AtmColor = rgb(226, 156, 136),
			AtmDecay = rgb(128, 84, 146),
			AtmDensity = 0.31,
			AtmHaze = 2.0,
			AtmGlare = 0.7,
			Tint = rgb(255, 226, 214),
			Contrast = 0.12,
			Bloom = 0.45,
			Lights = 0.6,
		}),
	},
	{ -- сумерки: сине-фиолетовые
		Hour = 19.7,
		Preset = with(NIGHT, {
			Brightness = 1.2,
			Exposure = 0.25,
			Ambient = rgb(62, 52, 100),
			Outdoor = rgb(96, 84, 150),
			Top = rgb(168, 130, 220),
			Bottom = rgb(60, 40, 96),
			AtmColor = rgb(108, 92, 164),
			AtmDecay = rgb(82, 58, 136),
			AtmHaze = 1.8,
			Tint = rgb(220, 206, 255),
			Bloom = 0.55,
			Lights = 1,
		}),
	},
	{ Hour = 21, Preset = NIGHT },
}

-- Что светится ночью. Ключи — атрибут MaterialKey деталей.
DayNight.Glow = {
	-- фонари, лампы: PointLight/SpotLight внутри включаются, неон разгорается
	Lamps = { Keys = { "GlowWarm" }, DayColor = rgb(118, 92, 66), NightColor = rgb(214, 104, 42), LightScale = { 0, 1.8 } },
	-- окна домов: днём стекло, ночью тёплый свет изнутри
	Windows = { Keys = { "WindowGlass" }, NightColor = rgb(206, 100, 44), NightMaterial = Enum.Material.Neon, Threshold = 0.35 },
	-- жаровни и кузня горят всегда, ночью их свет сильнее
	Fires = { Keys = { "GlowForge" }, LightScale = { 0.6, 1.3 } },
}

return DayNight
