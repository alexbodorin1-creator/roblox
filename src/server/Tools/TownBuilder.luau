--!nonstrict

-- Автосборка стартового города из пака моделей Blender (см. коды_документация.md, раздел 16).
--
-- Студия (режим Edit), Command Bar или MCP execute_luau — одна строка:
--   require(game.ServerScriptService.Server.Tools.TownBuilder:Clone()).build({ terrain = true })
-- (:Clone() — чтобы подхватить свежий код и конфиги после синка Rojo, без кэша require.)
--
-- Что делает build(opts):
--   1. opts.terrain — выравнивает рельеф и мостит улицы по Config/TownPack.Terrain (идемпотентно).
--   2. Шаблоны моделей: грузит Model-ассет Config/TownPackAsset.AssetId (InsertService), режет
--      MeshPart'ы по именам "<Модель>__<MaterialKey>", сам находит поворот и масштаб импорта
--      (по порядку моделей в паке и габаритам из Config/TownPackModels), ставит точку опоры
--      в центр основания, красит через MaterialApplier, добавляет свет/огонь.
--      AssetId = 0 или ассет не загрузился → макеты-коробки нужного размера.
--   3. Пересоздаёт папку Config/TownPack.FolderPath и ставит модели по Config/TownPack.Placements:
--      высота — рейкаст в Terrain, поворот — Facing.
--   4. Возвращает отчёт: что поставлено, пересечения с улицами и старыми постройками.
--
-- ensure() — для сервера: пересобирает модели (без рельефа), только если в плейсе нет папки
-- или она собрана из другого ассета/раскладки.

local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

-- Studio в режиме редактирования (не плейтест). RunService:IsEdit() доступен только плагинам.
local function isEditMode(): boolean
	return RunService:IsStudio() and not RunService:IsRunning()
end

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ConfigFolder = Shared:WaitForChild("Config")
local MaterialApplier = require(Shared:WaitForChild("Util"):WaitForChild("MaterialApplier"))

-- Конфиги грузим заново (клон модуля), чтобы в Studio подхватывать правки Rojo без перезапуска.
local function freshRequire(name: string)
	local module = ConfigFolder:WaitForChild(name)
	if isEditMode() then
		return require(module:Clone())
	end
	return require(module)
end

local TownBuilder = {}

---------------------------------------------------------------------------
-- Геометрия
---------------------------------------------------------------------------

local function partCorners(cf: CFrame, size: Vector3)
	local h = size / 2
	local out = {}
	for _, sx in { -1, 1 } do
		for _, sy in { -1, 1 } do
			for _, sz in { -1, 1 } do
				table.insert(out, cf:PointToWorldSpace(Vector3.new(h.X * sx, h.Y * sy, h.Z * sz)))
			end
		end
	end
	return out
end

-- Мировой AABB набора { cf, size }.
local function aabb(items): (Vector3, Vector3)
	local lo = Vector3.new(math.huge, math.huge, math.huge)
	local hi = -lo
	for _, it in items do
		for _, p in partCorners(it.cf, it.size) do
			lo = lo:Min(p)
			hi = hi:Max(p)
		end
	end
	return lo, hi
end

---------------------------------------------------------------------------
-- Шаблоны
---------------------------------------------------------------------------

local function newTemplate(name: string): Model
	local m = Instance.new("Model")
	m.Name = name
	return m
end

local function addLights(template: Model, modelName: string, cfg)
	local spec = cfg.Lights[modelName]
	if not spec then
		return
	end
	for _, part in template:GetDescendants() do
		if part:IsA("BasePart") and part:GetAttribute("MaterialKey") == spec.Mesh then
			if spec.Light then
				local light = Instance.new("PointLight")
				light.Range = spec.Light.Range
				light.Brightness = spec.Light.Brightness
				light.Color = spec.Light.Color
				light.Shadows = false
				light.Parent = part
			end
			if spec.Fire then
				local fire = Instance.new("Fire")
				fire.Size = spec.Fire.Size
				fire.Heat = spec.Fire.Heat
				fire.Color = spec.Fire.Color
				fire.SecondaryColor = spec.Fire.SecondaryColor
				fire.Parent = part
			end
			break
		end
	end
end

local function finishPart(part: BasePart, key: string, cfg)
	part.Anchored = true
	part.CanTouch = false
	part.CanCollide = not cfg.NoCollide[key]
	part:SetAttribute("MaterialKey", key)
	MaterialApplier.applyPart(part, key)
end

-- Шаблоны из загруженной модели импорта. Возвращает модель → Model (опора в начале координат) или nil, ошибка.
local function templatesFromModel(loaded: Instance, manifest, cfg)
	-- 1. Разбор мешей по именам "<Модель>__<Ключ>".
	local groups = {}
	for _, d in loaded:GetDescendants() do
		if d:IsA("BasePart") then
			local model, key = string.match(d.Name, "^(%w+)__(%a+)")
			if model and manifest[model] then
				groups[model] = groups[model] or {}
				table.insert(groups[model], { part = d, key = key, cf = d.CFrame, size = d.Size })
			end
		end
	end
	if not groups.House1 or not groups.MarketStall then
		loaded:Destroy()
		return nil, "в ассете нет мешей House1__*/MarketStall__* — не тот файл?"
	end

	-- 2. Поворот импорта: модели в паке шли вдоль +X Blender, а в нормализованной рамке
	--    шаблона +X Blender = −X Roblox (лицо в −Z). Ищем рыскание, переводящее ряд House1→MarketStall в −X.
	local function center(model)
		local lo, hi = aabb(groups[model])
		return (lo + hi) / 2, lo, hi
	end
	local c1 = center("House1")
	local c2 = center("MarketStall")
	local row = Vector3.new(c2.X - c1.X, 0, c2.Z - c1.Z)
	local yaw = math.atan2(row.Z, row.X) -- угол ряда от +X
	-- повернуть ряд на −X: rot = π − yaw (вокруг Y, против часовой при взгляде сверху = Angles(0, θ, 0) поворачивает +X к −Z)
	local fix = CFrame.Angles(0, yaw - math.pi, 0)
	for _, items in groups do
		for _, it in items do
			it.cf = fix * it.cf
		end
	end

	-- 3. Масштаб: по высоте House1 относительно манифеста.
	local lo1, hi1 = aabb(groups.House1)
	local scale = manifest.House1.Size.Y / math.max(hi1.Y - lo1.Y, 1e-3)

	-- 4. Шаблоны: точка опоры = центр основания (из манифеста Center).
	local templates = {}
	local report = {}
	for model, items in groups do
		local lo, hi = aabb(items)
		local boxCenter = (lo + hi) / 2
		local pivot = boxCenter - manifest[model].Center / scale
		local template = newTemplate(model)
		for _, it in items do
			local part = it.part
			part.Parent = nil
			local rel = (it.cf - pivot) -- позиция относительно опоры, поворот сохраняется
			part.Size = it.size * scale
			part.CFrame = (rel - rel.Position) + rel.Position * scale
			part.Name = it.key
			finishPart(part, it.key, cfg)
			part.Parent = template
		end
		template.WorldPivot = CFrame.identity
		addLights(template, model, cfg)
		templates[model] = template
		local tlo, thi = aabb((function()
			local list = {}
			for _, p in template:GetChildren() do
				table.insert(list, { cf = p.CFrame, size = p.Size })
			end
			return list
		end)())
		table.insert(
			report,
			("%s: %d мешей, %.1f×%.1f×%.1f"):format(
				model,
				#items,
				thi.X - tlo.X,
				thi.Y - tlo.Y,
				thi.Z - tlo.Z
			)
		)
	end
	loaded:Destroy()
	table.sort(report)
	return templates,
		("импорт: поворот %.0f°, масштаб ×%.3f\n  "):format(
			math.deg(yaw - math.pi),
			scale
		) .. table.concat(report, "\n  ")
end
TownBuilder._templatesFromModel = templatesFromModel -- для проверки на синтетическом импорте

-- Модель пака, импортированная через Studio (File/Home → Import 3D → town_pack.fbx).
-- Ищем в ServerStorage.TownPackSource; если её только что импортировали в Workspace —
-- переносим туда (в мире она не нужна, это лишь источник мешей).
local function hasPackMeshes(m: Instance): boolean
	return m:FindFirstChild("House1__Plaster", true) ~= nil
		and m:FindFirstChild("MarketStall__ClothRust", true) ~= nil
end
local function findImportedSource(): Instance?
	local ServerStorage = game:GetService("ServerStorage")
	local stored = ServerStorage:FindFirstChild("TownPackSource")
	if stored and hasPackMeshes(stored) then
		return stored
	end
	for _, child in workspace:GetChildren() do
		if child:IsA("Model") and hasPackMeshes(child) then
			if stored then
				stored:Destroy()
			end
			child.Name = "TownPackSource"
			child.Parent = ServerStorage
			return child
		end
	end
	return nil
end

local function templatesFromAsset(assetId: number, manifest, cfg)
	local ok, loaded = pcall(function()
		return InsertService:LoadAsset(assetId)
	end)
	if not ok or not loaded then
		return nil, "ассет " .. assetId .. " не загрузился: " .. tostring(loaded)
	end
	return templatesFromModel(loaded, manifest, cfg)
end

-- Макеты: полупрозрачная коробка по габариту манифеста.
local PROXY_COLORS = {
	House1 = Color3.fromRGB(196, 120, 96),
	House2 = Color3.fromRGB(110, 130, 170),
	MarketStall = Color3.fromRGB(176, 120, 90),
}
local function proxyTemplates(manifest)
	local templates = {}
	for model, info in manifest do
		local template = newTemplate(model)
		local part = Instance.new("Part")
		part.Name = "Proxy"
		part.Anchored = true
		part.CanTouch = false
		part.Size = info.Size
		part.CFrame = CFrame.new(info.Center)
		part.Material = Enum.Material.SmoothPlastic
		part.Color = PROXY_COLORS[model] or Color3.fromRGB(150, 140, 120)
		part.Transparency = 0.35
		part.Parent = template
		template.WorldPivot = CFrame.identity
		template:SetAttribute("Proxy", true)
		templates[model] = template
	end
	return templates
end

-- Дерево — клон существующего дерева города, опора в центре основания.
local function treeTemplate()
	local world = workspace:FindFirstChild("World")
	local src = world and world:FindFirstChild("SafeZone") and world.SafeZone:FindFirstChild("Decor")
	src = src and src:FindFirstChild("Tree")
	if not src then
		return nil
	end
	local t = src:Clone()
	local cf, size = t:GetBoundingBox()
	t.WorldPivot = CFrame.new(cf.X, cf.Y - size.Y / 2, cf.Z)
	return t
end

---------------------------------------------------------------------------
-- Рельеф
---------------------------------------------------------------------------

local function terrain(cfg)
	local T = workspace.Terrain
	local M = Enum.Material
	local g = cfg.Terrain.GroundY
	for _, r in cfg.Terrain.Flatten do
		local cx, cz = (r[1] + r[3]) / 2, (r[2] + r[4]) / 2
		local sx, sz = r[3] - r[1], r[4] - r[2]
		-- Полная ячейка ниже g−2 и пустая выше: сглаживание даёт поверхность ровно на g (как у площади).
		T:FillBlock(CFrame.new(cx, g - 2 + 62, cz), Vector3.new(sx, 124, sz), M.Air)
		T:FillBlock(CFrame.new(cx, g - 2 - 8, cz), Vector3.new(sx, 16, sz), M.Grass)
		task.wait()
	end
	local function paint(r, target, y1)
		local region = Region3.new(Vector3.new(r[1], g - 10, r[2]), Vector3.new(r[3], y1, r[4]))
		for _, src in { M.Grass, M.LeafyGrass, M.Ground, M.Mud, M.Rock, M.Slate } do
			if src ~= target then
				T:ReplaceMaterial(region, 4, src, target)
			end
		end
	end
	for _, r in cfg.Terrain.Streets do
		paint(r, M.Cobblestone, g + 2)
	end
	for _, r in cfg.Terrain.Paths do
		paint(r, M.Ground, g + 22)
	end
	return ("рельеф: выровнено %d зон, улиц %d, троп %d"):format(
		#cfg.Terrain.Flatten,
		#cfg.Terrain.Streets,
		#cfg.Terrain.Paths
	)
end

---------------------------------------------------------------------------
-- Расстановка
---------------------------------------------------------------------------

local function resolveFolder(path)
	local parent = workspace
	for i = 1, #path - 1 do
		local child = parent:FindFirstChild(path[i])
		if not child then
			child = Instance.new("Folder")
			child.Name = path[i]
			child.Parent = parent
		end
		parent = child
	end
	local old = parent:FindFirstChild(path[#path])
	if old then
		old:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = path[#path]
	return folder, parent
end

local function groundAt(x: number, z: number, fallback: number): number
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	local filter = { workspace.Terrain }
	local block = workspace:FindFirstChild("World") and workspace.World:FindFirstChild("SafeZone")
	block = block and block:FindFirstChild("BlockTown")
	if block and block:FindFirstChild("Blocks") then
		table.insert(filter, block.Blocks) -- блочный город (Config/BlockTown): ставим на блоки
	end
	local hub = workspace:FindFirstChild("World") and workspace.World:FindFirstChild("SafeZone")
	hub = hub and hub:FindFirstChild("Hub")
	if hub and hub:FindFirstChild("Floor") then
		table.insert(filter, hub.Floor) -- круглый хаб (Config/Hub)
	end
	params.FilterDescendantsInstances = filter
	local hit = workspace:Raycast(Vector3.new(x, 400, z), Vector3.new(0, -800, 0), params)
	return if hit then hit.Position.Y else fallback
end

-- Прямоугольник следа модели на земле (x0, z0, x1, z1) с учётом поворота на 90°.
local function footprint(info, p)
	local size = info.Size
	local c = info.Center
	local f = math.rad(p.Facing or 0)
	local cf = CFrame.new(p.X, 0, p.Z) * CFrame.Angles(0, f, 0)
	local lo, hi = aabb({ { cf = cf * CFrame.new(c.X, 0, c.Z), size = Vector3.new(size.X, 1, size.Z) } })
	return { lo.X, lo.Z, hi.X, hi.Z }
end

local function overlap(a, b): number
	local w = math.min(a[3], b[3]) - math.max(a[1], b[1])
	local d = math.min(a[4], b[4]) - math.max(a[2], b[2])
	return if w > 0 and d > 0 then math.min(w, d) else 0
end

local function layoutVersion(cfg): string
	local parts = {}
	for _, p in cfg.Placements do
		table.insert(parts, ("%s%.1f,%.1f,%.0f"):format(p.Model, p.X, p.Z, p.Facing or 0))
	end
	local s = table.concat(parts, ";")
	local h = 0
	for i = 1, #s do
		h = (h * 31 + string.byte(s, i)) % 2147483647
	end
	return tostring(h)
end

local BIG = { House1 = true, House2 = true, MarketStall = true }

function TownBuilder.build(opts)
	opts = opts or {}
	local cfg = freshRequire("TownPack")
	local manifest = freshRequire("TownPackModels")
	local asset = freshRequire("TownPackAsset")
	local lines = {}

	if opts.terrain then
		if workspace:FindFirstChild("BlockTown", true) then
			table.insert(
				lines,
				"рельеф не трогаю: город блочный (Config/BlockTown)"
			)
		else
			table.insert(lines, terrain(cfg))
		end
	end

	local templates, info
	if (asset.AssetId or 0) > 0 and not opts.proxies then
		templates, info = templatesFromAsset(asset.AssetId, manifest, cfg)
	end
	-- Без ассета: модель, импортированная вручную через Studio (Import 3D) → ServerStorage.TownPackSource.
	if not templates and not opts.proxies then
		local source = findImportedSource()
		if source then
			templates, info = templatesFromModel(source:Clone(), manifest, cfg)
			if templates then
				info = "источник: " .. source:GetFullName() .. "; " .. info
			end
		end
	end
	local usingProxies = templates == nil
	if usingProxies then
		table.insert(
			lines,
			info and ("⚠ " .. info .. " — ставлю макеты")
				or "ассета нет (AssetId = 0) — ставлю макеты"
		)
		templates = proxyTemplates(manifest)
	else
		table.insert(lines, info)
	end
	templates.Tree = treeTemplate()

	local folder, parent = resolveFolder(cfg.FolderPath)
	local placed, missing, counts = 0, {}, {}
	local floatWarn = {}
	for i, p in cfg.Placements do
		local template = templates[p.Model]
		if not template then
			missing[p.Model] = true
			continue
		end
		local y = groundAt(p.X, p.Z, cfg.Terrain.GroundY)
		local m = template:Clone()
		m.Name = p.Name or (p.Model .. "_" .. i)
		m:SetAttribute("TownModel", p.Model)
		m:PivotTo(CFrame.new(p.X, y - cfg.Sink, p.Z) * CFrame.Angles(0, math.rad(p.Facing or 0), 0))
		m.Parent = folder
		placed += 1
		counts[p.Model] = (counts[p.Model] or 0) + 1
		-- проверка опоры: земля под углами следа не ниже/выше центра больше чем на 1.5
		local mi = manifest[p.Model]
		if mi and BIG[p.Model] then
			local fp = footprint(mi, p)
			local spread = 0
			for _, corner in { { fp[1], fp[2] }, { fp[3], fp[2] }, { fp[1], fp[4] }, { fp[3], fp[4] } } do
				spread = math.max(spread, math.abs(groundAt(corner[1], corner[2], y) - y))
			end
			if spread > 1.5 then
				table.insert(
					floatWarn,
					("%s: перепад земли под моделью %.1f"):format(m.Name, spread)
				)
			end
		end
		if i % 15 == 0 then
			task.wait()
		end
	end
	folder:SetAttribute("AssetId", if usingProxies then 0 else asset.AssetId)
	folder:SetAttribute("LayoutVersion", layoutVersion(cfg))
	folder:SetAttribute("Proxies", usingProxies)
	folder.Parent = parent

	local countText = {}
	for model, n in counts do
		table.insert(countText, model .. "×" .. n)
	end
	table.sort(countText)
	table.insert(
		lines,
		("поставлено %d: %s → %s"):format(
			placed,
			table.concat(countText, ", "),
			folder:GetFullName()
		)
	)
	if next(missing) then
		local list = {}
		for k in missing do
			table.insert(list, k)
		end
		table.insert(lines, "⚠ нет шаблонов: " .. table.concat(list, ", "))
	end

	-- Проходы: крупные модели не должны залезать на улицы больше чем на 3.5 стада
	-- и пересекаться со старыми постройками/друг с другом.
	local blockers = {}
	for _, p in cfg.Placements do
		local mi = manifest[p.Model]
		if mi and BIG[p.Model] then
			local fp = footprint(mi, p)
			for si, r in cfg.Terrain.Streets do
				local o = overlap(fp, r)
				if o > 3.5 then
					table.insert(
						blockers,
						("%s залезает на улицу #%d на %.1f"):format(p.Name or p.Model, si, o)
					)
				end
			end
			for _, q in cfg.Placements do
				if q ~= p and BIG[q.Model] and manifest[q.Model] then
					local o = overlap(fp, footprint(manifest[q.Model], q))
					if o > 0.5 and (p.Name or "") < (q.Name or "") then
						table.insert(
							blockers,
							("%s пересекается с %s на %.1f"):format(
								p.Name or p.Model,
								q.Name or q.Model,
								o
							)
						)
					end
				end
			end
		end
	end
	local old = parent:FindFirstChild("Houses")
	local npcs = parent:FindFirstChild("NPCs")
	for _, group in { old, npcs } do
		if group then
			for _, child in group:GetChildren() do
				if child:IsA("Model") then
					local cf, size = child:GetBoundingBox()
					local ob = { cf.X - size.X / 2, cf.Z - size.Z / 2, cf.X + size.X / 2, cf.Z + size.Z / 2 }
					for _, p in cfg.Placements do
						local mi = manifest[p.Model]
						if mi and overlap(footprint(mi, p), ob) > 0.5 then
							table.insert(
								blockers,
								("%s задевает %s"):format(p.Name or p.Model, child.Name)
							)
						end
					end
				end
			end
		end
	end
	if #blockers > 0 then
		table.insert(
			lines,
			"⚠ проходы/пересечения:\n  " .. table.concat(blockers, "\n  ")
		)
	else
		table.insert(
			lines,
			"проходы свободны: крупные модели не перекрывают улицы и старые постройки"
		)
	end
	for _, w in floatWarn do
		table.insert(lines, "⚠ " .. w)
	end

	if isEditMode() then
		pcall(function()
			game:GetService("ChangeHistoryService"):SetWaypoint("TownBuilder.build")
		end)
	end
	for _, t in templates do
		t:Destroy()
	end
	-- Фонари (плафоны), тени только у ключевых источников, мелкий декор без коллизий (Config/Visuals.Lamps).
	local okTune, tune = pcall(function()
		local tools = script.Parent or game:GetService("ServerScriptService").Server.Tools
		local tuner = tools:FindFirstChild("LightingTuner")
			or game:GetService("ServerScriptService").Server.Tools.LightingTuner
		return require(if isEditMode() then tuner:Clone() else tuner).apply()
	end)
	table.insert(lines, if okTune then tune else "⚠ LightingTuner: " .. tostring(tune))
	local text = "[Город] " .. table.concat(lines, "\n[Город] ")
	print(text)
	return text
end

-- Сервер: пересобрать модели, если в плейсе нет запечённой папки или она устарела.
function TownBuilder.ensure()
	local cfg = freshRequire("TownPack")
	local asset = freshRequire("TownPackAsset")
	local node = workspace
	for _, name in cfg.FolderPath do
		node = node and node:FindFirstChild(name)
	end
	local want = asset.AssetId or 0
	if node and node:GetAttribute("Proxies") and findImportedSource() then
		return TownBuilder.build({ terrain = false }) -- макеты → меши из импорта
	end
	if
		node
		and node:GetAttribute("AssetId") == want
		and node:GetAttribute("LayoutVersion") == layoutVersion(cfg)
	then
		return "актуально"
	end
	if node and want == 0 then
		return "ассета нет — оставляю то, что запечено в плейсе"
	end
	return TownBuilder.build({ terrain = false })
end

return TownBuilder
