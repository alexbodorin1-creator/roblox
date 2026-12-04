--!nonstrict

-- Применение времени суток из Config/DayNight: Lighting + Atmosphere + ColorCorrection + Bloom,
-- фонари/окна/жаровни (по MaterialKey). Работает на клиенте (DayNightController) и в Studio:
--   require(game.ReplicatedStorage.Shared.Util.DayNightLighting:Clone()).preview(21)   -- посмотреть 21:00
--   require(game.ReplicatedStorage.Shared.Util.DayNightLighting:Clone()).preview(16.3) -- вернуть день

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

-- Studio в режиме редактирования (не плейтест). RunService:IsEdit() доступен только плагинам.
local function isEditMode(): boolean
	return RunService:IsStudio() and not RunService:IsRunning()
end

local DayNightLighting = {}

local function loadConfig()
	local m = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("DayNight")
	return require(if isEditMode() then m:Clone() else m)
end

local function lerp(a, b, t)
	if typeof(a) == "Color3" then
		return a:Lerp(b, t)
	end
	return a + (b - a) * t
end

-- Пресет для часа: интерполяция между соседними ключевыми кадрами по кругу суток (smoothstep).
function DayNightLighting.sample(cfg, hour: number)
	local keys = cfg.Keyframes
	local n = #keys
	local prev, nxt = keys[n], keys[1]
	for i = 1, n do
		if keys[i].Hour > hour then
			nxt = keys[i]
			prev = keys[(i - 2) % n + 1]
			break
		end
		prev = keys[i]
		nxt = keys[i % n + 1]
	end
	local span = (nxt.Hour - prev.Hour) % 24
	local t = if span > 0 then ((hour - prev.Hour) % 24) / span else 0
	t = t * t * (3 - 2 * t)
	local out = {}
	for k, v in prev.Preset do
		out[k] = lerp(v, nxt.Preset[k], t)
	end
	return out
end

-- Кэш эффектов Lighting (создаются VisualsApplier на сервере; если их нет — создаём локально).
local function effect(className: string, name: string)
	local e = Lighting:FindFirstChildOfClass(className)
	if not e then
		e = Instance.new(className)
		e.Name = name
		e.Parent = Lighting
	end
	return e
end

function DayNightLighting.applyLighting(p, hour: number)
	Lighting.ClockTime = hour
	Lighting.Brightness = p.Brightness
	Lighting.ExposureCompensation = p.Exposure
	Lighting.Ambient = p.Ambient
	Lighting.OutdoorAmbient = p.Outdoor
	Lighting.ColorShift_Top = p.Top
	Lighting.ColorShift_Bottom = p.Bottom
	local atm = effect("Atmosphere", "Atmosphere")
	atm.Color = p.AtmColor
	atm.Decay = p.AtmDecay
	atm.Density = p.AtmDensity
	atm.Offset = p.AtmOffset or atm.Offset
	atm.Haze = p.AtmHaze
	atm.Glare = p.AtmGlare
	local cc = effect("ColorCorrectionEffect", "ColorCorrection")
	cc.TintColor = p.Tint
	cc.Contrast = p.Contrast
	cc.Saturation = p.Saturation
	effect("BloomEffect", "Bloom").Intensity = p.Bloom
end

---------------------------------------------------------------------------
-- Светящиеся детали
---------------------------------------------------------------------------

-- Собирает детали по группам Glow. Исходные значения запоминаются в атрибутах (DN_*),
-- чтобы повторные вызовы/рестарт не «накапливали» изменения.
function DayNightLighting.collect(cfg, root: Instance)
	local byKey = {}
	for group, spec in cfg.Glow do
		for _, k in spec.Keys do
			byKey[k] = group
		end
	end
	local sets = { Lamps = {}, Windows = {}, Fires = {}, Shells = {} }
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") then
			local group = byKey[d:GetAttribute("MaterialKey")]
			if group then
				DayNightLighting.register(sets, group, d)
			end
		end
	end
	return sets, byKey
end

function DayNightLighting.register(sets, group: string, part: BasePart)
	if part:GetAttribute("DN_Material") == nil then
		part:SetAttribute("DN_Material", part.Material.Name)
		part:SetAttribute("DN_Color", part.Color)
		part:SetAttribute("DN_Transparency", part.Transparency)
	end
	local lights = {}
	for _, l in part:GetDescendants() do
		if l:IsA("Light") then
			if l:GetAttribute("DN_Brightness") == nil then
				l:SetAttribute("DN_Brightness", l.Brightness)
			end
			table.insert(lights, l)
		end
	end
	table.insert(sets[group], { part = part, lights = lights })
end

function DayNightLighting.applyGlow(cfg, sets, f: number)
	local g = cfg.Glow
	-- фонари
	local lamp = g.Lamps
	local ls = lerp(lamp.LightScale[1], lamp.LightScale[2], f)
	local lampColor = lamp.DayColor:Lerp(lamp.NightColor, f)
	local lampLit = lamp.NightMaterial ~= nil and f >= (lamp.Threshold or 0.3)
	for _, e in sets.Lamps do
		local p = e.part
		p.Color = lampColor
		if lamp.NightMaterial then
			p.Material = if lampLit then lamp.NightMaterial else Enum.Material[p:GetAttribute("DN_Material")]
			p.Transparency = if lampLit then 0 else (p:GetAttribute("DN_Transparency") or p.Transparency)
		end
		for _, l in e.lights do
			l.Brightness = l:GetAttribute("DN_Brightness") * ls
			l.Enabled = ls > 0.02
		end
	end
	-- плафоны фонарей: ореол ночью
	local shell = g.Shells
	if shell and sets.Shells then
		local lit = f >= shell.Threshold
		local k = math.clamp((f - shell.Threshold) / (1 - shell.Threshold), 0, 1)
		for _, e in sets.Shells do
			local p = e.part
			local baseColor = p:GetAttribute("DN_Color") :: Color3
			local baseT = p:GetAttribute("DN_Transparency") or p.Transparency
			if lit then
				p.Material = shell.NightMaterial
				p.Color = baseColor:Lerp(shell.NightColor, k)
				p.Transparency = baseT + (shell.NightTransparency - baseT) * k
			else
				p.Material = Enum.Material[p:GetAttribute("DN_Material")]
				p.Color = baseColor
				p.Transparency = baseT
			end
		end
	end
	-- окна
	local win = g.Windows
	local lit = f >= win.Threshold
	for _, e in sets.Windows do
		local p = e.part
		if lit then
			p.Material = win.NightMaterial
			p.Color = (p:GetAttribute("DN_Color") :: Color3):Lerp(
				win.NightColor,
				math.clamp((f - win.Threshold) / (1 - win.Threshold) + 0.3, 0, 1)
			)
			p.Transparency = 0
		else
			p.Material = Enum.Material[p:GetAttribute("DN_Material")]
			p.Color = p:GetAttribute("DN_Color")
			p.Transparency = p:GetAttribute("DN_Transparency") or p.Transparency
		end
	end
	-- огонь
	local fs = lerp(g.Fires.LightScale[1], g.Fires.LightScale[2], f)
	for _, e in sets.Fires do
		for _, l in e.lights do
			l.Brightness = l:GetAttribute("DN_Brightness") * fs
		end
	end
end

-- Studio: показать конкретный час (свет + фонари/окна). Не сохраняйте плейс ночью, если не нужно:
-- в игре время всё равно ведёт клиент.
function DayNightLighting.preview(hour: number)
	local cfg = loadConfig()
	local p = DayNightLighting.sample(cfg, hour % 24)
	DayNightLighting.applyLighting(p, hour % 24)
	local world = workspace:FindFirstChild("World")
	if world then
		local sets = DayNightLighting.collect(cfg, world)
		DayNightLighting.applyGlow(cfg, sets, p.Lights)
		return ("%.1f ч: фонарей %d, окон %d, огней %d, свет %.2f"):format(
			hour,
			#sets.Lamps,
			#sets.Windows,
			#sets.Fires,
			p.Lights
		)
	end
	return ("%.1f ч"):format(hour)
end

-- Текущий час по серверным часам (одинаково у всех клиентов).
function DayNightLighting.currentHour(cfg): number
	local freeze = Lighting:GetAttribute("DayNightFreezeHour")
	if typeof(freeze) == "number" then
		return freeze % 24
	end
	local minutes = Lighting:GetAttribute("DayNightMinutesPerDay")
	if typeof(minutes) ~= "number" or minutes <= 0 then
		minutes = cfg.MinutesPerDay
	end
	local secondsPerHour = minutes * 60 / 24
	return (cfg.StartHour + workspace:GetServerTimeNow() / secondsPerHour) % 24
end

DayNightLighting.loadConfig = loadConfig

return DayNightLighting
