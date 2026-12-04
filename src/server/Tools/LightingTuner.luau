--!nonstrict

-- Фонари и оптимизация света/геометрии по Config/Visuals.Lamps (коды_документация.md, раздел 20).
-- Идемпотентно. Вызывается в конце TownBuilder.build(); отдельно из Studio:
--   require(game.ServerScriptService.Server.Tools.LightingTuner:Clone()).apply()
--
--   1. Фонари: Neon-сердцевина (MaterialKey GlowWarm) уменьшается до CoreScale, вокруг — стеклянный
--      плафон (MaterialKey LampGlass) исходного размера. Корпус/крепление остаются тёмным металлом.
--   2. Свет: в ключевых зонах (площадь, перекрёстки, рынок) — Shadows = true и единые Range/Brightness,
--      остальные — без теней, Range/Brightness не выше лимитов. Базовая яркость пишется и в DN_Brightness,
--      чтобы цикл суток (DayNightLighting) масштабировал уже новую.
--   3. Мелкий декор (< SmallDecor.MaxSize) и светящиеся/стеклянные детали: CastShadow = false, CanCollide = false.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local function isEditMode(): boolean
	return RunService:IsStudio() and not RunService:IsRunning()
end

local LightingTuner = {}

local function loadVisuals()
	local m = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("Visuals")
	return require(if isEditMode() then m:Clone() else m)
end

local function path(list)
	local node = workspace
	for _, name in list do
		node = node and node:FindFirstChild(name)
	end
	return node
end

local function inKeyZone(cfg, pos: Vector3): boolean
	for _, z in cfg.KeyZones do
		if z.Rect then
			local r = z.Rect
			if pos.X >= r[1] and pos.X <= r[3] and pos.Z >= r[2] and pos.Z <= r[4] then
				return true
			end
		elseif (Vector2.new(pos.X, pos.Z) - z.Center).Magnitude <= z.Radius then
			return true
		end
	end
	return false
end

-- Плафон вокруг Neon-сердцевины фонаря.
local function detailLamp(cfg, core: BasePart): boolean
	if core:GetAttribute("LampDetailed") then
		return false
	end
	local original = core.Size
	local shell
	if core:IsA("MeshPart") then
		shell = core:Clone()
		for _, c in shell:GetChildren() do
			c:Destroy()
		end
	else
		shell = Instance.new("Part")
		shell.Shape = if core:IsA("Part") then core.Shape else Enum.PartType.Block
	end
	shell.Name = "LampGlass"
	shell.Size = original * cfg.ShellScale
	shell.CFrame = core.CFrame
	shell.Anchored = true
	shell.CanCollide = false
	shell.CanTouch = false
	shell.CanQuery = false
	shell.CastShadow = false
	shell.Material = cfg.Shell.Material
	shell.Color = cfg.Shell.Color
	shell.Transparency = cfg.Shell.Transparency
	shell.Reflectance = cfg.Shell.Reflectance
	shell:SetAttribute("MaterialKey", "LampGlass")
	shell:SetAttribute("DN_Material", nil)
	shell:SetAttribute("DN_Color", nil)
	shell.Parent = core.Parent

	core.Size = original * cfg.CoreScale
	core.Transparency = 0
	core.CastShadow = false
	core.CanCollide = false
	core:SetAttribute("LampDetailed", true)
	return true
end

function LightingTuner.apply(): string
	local visuals = loadVisuals()
	local cfg = visuals.Lamps
	local world = workspace:FindFirstChild("World")
	if not world then
		return "[Свет] нет workspace.World"
	end

	local noShadow = {}
	for _, k in cfg.NoShadowKeys do
		noShadow[k] = true
	end

	local lamps, keyLights, minorLights, decor = 0, 0, 0, 0
	local descendants = world:GetDescendants()
	for i, d in descendants do
		if d:IsA("BasePart") then
			local key = d:GetAttribute("MaterialKey")
			if key == cfg.GlowKey and detailLamp(cfg, d) then
				lamps += 1
			end
			if key and noShadow[key] then
				d.CastShadow = false
				d.CanCollide = false
			end
		elseif d:IsA("PointLight") or d:IsA("SpotLight") or d:IsA("SurfaceLight") then
			local host = d.Parent
			local pos = if host and host:IsA("BasePart")
				then host.Position
				elseif host and host:IsA("Attachment") then host.WorldPosition
				else nil
			if pos then
				local lampModel = d:FindFirstAncestorWhichIsA("Model")
				local tagged = lampModel and lampModel:GetAttribute("LampKey")
				local isKey = if tagged ~= nil then tagged == true else inKeyZone(cfg, pos)
				if isKey then
					d.Shadows = cfg.Key.Shadows
					d.Range = cfg.Key.Range
					d.Brightness = cfg.Key.Brightness
					keyLights += 1
				else
					d.Shadows = cfg.Minor.Shadows
					d.Range = math.min(d.Range, cfg.Minor.MaxRange)
					-- базовая яркость — из DN_Brightness (если цикл суток её уже сохранял), иначе текущая
					local base = d:GetAttribute("DN_Brightness") or d.Brightness
					d.Brightness = math.min(base, cfg.Minor.MaxBrightness)
					minorLights += 1
				end
				d:SetAttribute("DN_Brightness", d.Brightness)
			end
		end
		if i % 2000 == 0 then
			task.wait()
		end
	end

	-- мелкий декор: без теней и коллизий
	for _, p in cfg.SmallDecor.Roots do
		local root = path(p)
		if root then
			for _, d in root:GetDescendants() do
				local model = d:FindFirstAncestorWhichIsA("Model")
				local isCharacter = model ~= nil and model:FindFirstChildOfClass("Humanoid") ~= nil
				if d:IsA("BasePart") and not isCharacter and not d:FindFirstAncestorWhichIsA("Tool") then
					local s = d.Size
					if
						math.max(s.X, s.Y, s.Z) <= cfg.SmallDecor.MaxSize
						and not d:FindFirstAncestor("Blocks")
					then
						if d.CastShadow or d.CanCollide then
							decor += 1
						end
						d.CastShadow = false
						d.CanCollide = false
					end
				end
			end
		end
	end

	if isEditMode() then
		pcall(function()
			game:GetService("ChangeHistoryService"):SetWaypoint("LightingTuner.apply")
		end)
	end
	local text = ("[Свет] плафонов добавлено %d; источников: ключевых (с тенями) %d, второстепенных (без теней, ≤%d стад, ≤%.1f) %d; мелкого декора без теней/коллизий %d"):format(
		lamps,
		keyLights,
		cfg.Minor.MaxRange,
		cfg.Minor.MaxBrightness,
		minorLights,
		decor
	)
	print(text)
	return text
end

return LightingTuner
