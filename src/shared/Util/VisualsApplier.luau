--!nonstrict

-- Применяет Config/Visuals: Lighting, пост-эффекты, Sky, цвета рельефа и листвы.
-- Идемпотентно. Сервер вызывает init() при старте; из Studio (Command Bar / MCP):
--   require(game.ReplicatedStorage.Shared.Util.VisualsApplier:Clone()).apply()

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

-- Studio в режиме редактирования (не плейтест). RunService:IsEdit() доступен только плагинам.
local function isEditMode(): boolean
	return RunService:IsStudio() and not RunService:IsRunning()
end

local VisualsApplier = {}

local function loadConfig()
	local module = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("Visuals")
	return require(if isEditMode() then module:Clone() else module)
end

local function set(inst: Instance, values)
	for k, v in values do
		local ok, err = pcall(function()
			inst[k] = v
		end)
		if not ok then
			warn(("[Графика] %s.%s: %s"):format(inst.Name, k, tostring(err)))
		end
	end
end

local function ensure(className: string, name: string): Instance
	local inst = Lighting:FindFirstChildOfClass(className)
	if not inst then
		inst = Instance.new(className)
		inst.Name = name
		inst.Parent = Lighting
	end
	return inst
end

-- Стабильный индекс палитры по позиции детали.
local function pick(part: BasePart, n: number): number
	local p = part.Position
	local h = math.floor(p.X * 7.13 + p.Z * 3.71 + p.Y * 1.97)
	return h % n + 1
end

function VisualsApplier.apply(): string
	local cfg = loadConfig()
	set(Lighting, cfg.Lighting)
	set(ensure("Atmosphere", "Atmosphere"), cfg.Atmosphere)
	set(ensure("ColorCorrectionEffect", "ColorCorrection"), cfg.ColorCorrection)
	set(ensure("BloomEffect", "Bloom"), cfg.Bloom)
	set(ensure("SunRaysEffect", "SunRays"), cfg.SunRays)
	local dof = Lighting:FindFirstChildOfClass("DepthOfFieldEffect")
	if dof then
		set(dof, cfg.DepthOfField)
	end
	local sky = Lighting:FindFirstChildOfClass("Sky")
	if sky then
		set(sky, cfg.Sky)
	end

	local terrain = workspace.Terrain
	if isEditMode() then
		terrain.Decoration = cfg.Terrain.Decoration -- в игре свойство только для чтения (хранится в плейсе)
	end
	for name, color in cfg.Terrain.Colors do
		terrain:SetMaterialColor(Enum.Material[name], color)
	end

	local foliage = 0
	local palette = cfg.Foliage.Palette
	for _, d in workspace:GetDescendants() do
		if d:IsA("BasePart") and d:GetAttribute("MaterialKey") == cfg.Foliage.Key then
			d.Color = palette[pick(d, #palette)]
			foliage += 1
		end
	end

	local technology = "?"
	pcall(function()
		technology = Lighting.Technology.Name
	end)
	local text = ("[Графика] свет %.1f ч / широта %d°, атмосфера, цветокоррекция, рельеф %d материалов, листва %d деталей; Technology: %s (нужно %s)"):format(
		cfg.Lighting.ClockTime,
		cfg.Lighting.GeographicLatitude,
		(function()
			local n = 0
			for _ in cfg.Terrain.Colors do
				n += 1
			end
			return n
		end)(),
		foliage,
		technology,
		cfg.Technology
	)
	return text
end

function VisualsApplier.init()
	local ok, res = pcall(VisualsApplier.apply)
	if not ok then
		warn("[Графика] не применена: " .. tostring(res))
	end
end

return VisualsApplier
