--!nonstrict

-- Блочный ландшафт вокруг города по Config/BlockWorld + Config/BlockWorldHeights (раздел 19 документации).
--
-- Studio (режим Edit), Command Bar или MCP — идемпотентно:
--   require(game.ServerScriptService.Server.Tools.BlockWorldBuilder:Clone()).build()
--
-- build():
--   1. Карта высот → уровни: долина — ступени по 1 стад (не ниже FloorLevel), холмы — сглаживание
--      и террасы по TerraceStep. Вид клетки (трава/тропа/камень/скала) — по старому материалу и высоте.
--   2. Жадное слияние одинаковых клеток → блоки (≤ Tile) → Workspace.World.Landscape (пересоздаётся).
--      На террасах блок = каменное тело + «шапка» травы/тропы.
--   3. Объекты вне города (руины, деревья, цветы, маяки, спавны мобов) садятся на новые высоты:
--      исходная высота земли запоминается в атрибуте WorldGround (пока террейн есть), сдвиг — WorldLift.
--   4. Бэкап всего террейна → ServerStorage.MapBackup_BeforeBlockWorld, затем Terrain:Clear().

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local function isEditMode(): boolean
	return RunService:IsStudio() and not RunService:IsRunning()
end

local function cfgModule(name)
	local m = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild(name)
	return require(if isEditMode() then m:Clone() else m)
end

local BlockWorldBuilder = {}

---------------------------------------------------------------------------
-- Сетка уровней
---------------------------------------------------------------------------

local function decode(data)
	local raw, mat = {}, {}
	local n = #data.Rows / 2
	for j = 1, n do
		local hs, ms = data.Rows[2 * j - 1], data.Rows[2 * j]
		for i = 1, #hs do
			raw[i] = raw[i] or {}
			mat[i] = mat[i] or {}
			local idx = string.find(data.Alphabet, string.sub(hs, i, i), 1, true)
			raw[i][j] = (idx or 1) - 1 - data.Offset
			mat[i][j] = string.sub(ms, i, i)
		end
	end
	return raw, mat, #data.Rows[1], n
end

local function makeGrid(cfg, data)
	local raw, mat, nx, nz = decode(data)
	local c = data.Cell
	local ox, oz = data.Origin[1], data.Origin[2]
	local ex = cfg.Exclude
	local excluded = {}
	for i = 1, nx do
		excluded[i] = {}
		local x0, x1 = ox + (i - 1) * c, ox + i * c
		for j = 1, nz do
			local z0, z1 = oz + (j - 1) * c, oz + j * c
			excluded[i][j] = x0 < ex[3] and x1 > ex[1] and z0 < ex[4] and z1 > ex[2]
		end
	end
	local level, kind = {}, {}
	for i = 1, nx do
		level[i], kind[i] = {}, {}
		for j = 1, nz do
			if not excluded[i][j] then
				local h = raw[i][j]
				if h >= cfg.SmoothFrom then
					local s, n = 0, 0
					for a = math.max(1, i - 1), math.min(nx, i + 1) do
						for b = math.max(1, j - 1), math.min(nz, j + 1) do
							if not excluded[a][b] then
								s += raw[a][b]
								n += 1
							end
						end
					end
					h = s / n
				end
				local l
				if h < cfg.FloorLevel + 0.5 then
					l = cfg.FloorLevel
				elseif h < cfg.WalkableMax then
					l = math.floor(h + 0.5)
				else
					l = cfg.WalkableMax
						+ cfg.TerraceStep * math.floor((h - cfg.WalkableMax) / cfg.TerraceStep + 0.5)
				end
				level[i][j] = l
				local m = mat[i][j]
				local k = "Grass"
				if l >= cfg.PeakFrom or (m == "r" and l >= cfg.RockFrom) then
					k = "Rock"
				elseif m == "d" and l < cfg.WalkableMax then
					k = "Path"
				elseif m == "c" and l < cfg.WalkableMax then
					k = "Stone"
				end
				kind[i][j] = k
			end
		end
	end
	return {
		nx = nx,
		nz = nz,
		c = c,
		ox = ox,
		oz = oz,
		level = level,
		kind = kind,
		raw = raw,
		excluded = excluded,
	}
end

local function cellAt(grid, x: number, z: number)
	local i = math.floor((x - grid.ox) / grid.c) + 1
	local j = math.floor((z - grid.oz) / grid.c) + 1
	if i < 1 or i > grid.nx or j < 1 or j > grid.nz or grid.excluded[i][j] then
		return nil
	end
	return i, j
end

local function rectangles(grid)
	local used = {}
	for i = 1, grid.nx do
		used[i] = {}
	end
	local out = {}
	local function same(a, b, k, l)
		return not grid.excluded[a][b] and not used[a][b] and grid.kind[a][b] == k and grid.level[a][b] == l
	end
	for j = 1, grid.nz do
		for i = 1, grid.nx do
			if not grid.excluded[i][j] and not used[i][j] then
				local k, l = grid.kind[i][j], grid.level[i][j]
				local w = 1
				while i + w <= grid.nx and same(i + w, j, k, l) do
					w += 1
				end
				local h = 1
				local grow = true
				while grow and j + h <= grid.nz do
					for a = i, i + w - 1 do
						if not same(a, j + h, k, l) then
							grow = false
							break
						end
					end
					if grow then
						h += 1
					end
				end
				for a = i, i + w - 1 do
					for b = j, j + h - 1 do
						used[a][b] = true
					end
				end
				table.insert(out, { i = i, j = j, w = w, h = h, kind = k, level = l })
			end
		end
	end
	return out
end

local function cuts(a: number, b: number, t: number)
	local out = {}
	local s = a
	while s < b - 1e-6 do
		local e = math.min(b, (math.floor(s / t + 1e-6) + 1) * t)
		table.insert(out, { s, e })
		s = e
	end
	return out
end

---------------------------------------------------------------------------
-- Блоки
---------------------------------------------------------------------------

local function shade(color: Color3, k: number): Color3
	return color:Lerp(Color3.new(0, 0, 0), k)
end

local function buildBlocks(cfg, grid, folder)
	local count = 0
	local chunk = Instance.new("Folder")
	chunk.Name = "Blocks"
	local maxLevel = cfg.WalkableMax + cfg.TerraceStep * 10
	local function part(size, pos, material, color, name, kind, level)
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.CanTouch = false
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Material = material
		p.Color = color
		p.Size = size
		p.Position = pos
		p:SetAttribute("BlockKind", kind)
		p:SetAttribute("Level", level)
		p.Parent = chunk
		count += 1
		if count % 400 == 0 then
			chunk.Parent = folder
			chunk = Instance.new("Folder")
			chunk.Name = "Blocks"
			task.wait()
		end
		return p
	end
	for _, r in rectangles(grid) do
		local style = cfg.Kinds[r.kind]
		local x0, z0 = grid.ox + (r.i - 1) * grid.c, grid.oz + (r.j - 1) * grid.c
		local x1, z1 = x0 + r.w * grid.c, z0 + r.h * grid.c
		local t = math.clamp((r.level - cfg.FloorLevel) / (maxLevel - cfg.FloorLevel), 0, 1)
		local base = style.Low:Lerp(style.High, t)
		for _, sx in cuts(x0, x1, cfg.Tile) do
			for _, sz in cuts(z0, z1, cfg.Tile) do
				-- детерминированный разброс яркости по позиции блока (естественнее строгой шахматки)
				local n = math.abs(math.sin(sx[1] * 12.9898 + sz[1] * 78.233 + r.level * 3.7) * 43758.5453)
					% 1
				local color = shade(base, n * style.Checker)
				local odd = n > 0.5
				local w, d = sx[2] - sx[1], sz[2] - sz[1]
				local cx, cz = (sx[1] + sx[2]) / 2, (sz[1] + sz[2]) / 2
				local terraced = r.level >= cfg.WalkableMax and r.kind ~= "Rock"
				if terraced then
					local capBottom = r.level - cfg.CapThickness
					local bh = capBottom - cfg.Bottom
					local body = cfg.Body
					part(
						Vector3.new(w, bh, d),
						Vector3.new(cx, cfg.Bottom + bh / 2, cz),
						body.Material,
						if odd then shade(body.Color, body.Checker) else body.Color,
						"Body",
						r.kind,
						r.level
					)
					part(
						Vector3.new(w, cfg.CapThickness, d),
						Vector3.new(cx, capBottom + cfg.CapThickness / 2, cz),
						style.Material,
						color,
						r.kind,
						r.kind,
						r.level
					)
				else
					local h = r.level - cfg.Bottom
					part(
						Vector3.new(w, h, d),
						Vector3.new(cx, cfg.Bottom + h / 2, cz),
						style.Material,
						color,
						r.kind,
						r.kind,
						r.level
					)
				end
			end
		end
	end
	chunk.Parent = folder
	return count
end

---------------------------------------------------------------------------
-- Посадка объектов
---------------------------------------------------------------------------

local function path(list)
	local node = workspace
	for _, name in list do
		node = node and node:FindFirstChild(name)
	end
	return node
end

local function bounds(inst)
	if inst:IsA("Model") then
		return inst:GetBoundingBox()
	elseif inst:IsA("BasePart") then
		return inst.CFrame, inst.Size
	end
	return nil
end

-- Листья: модели/детали размером ≤ 40 стад; папки и крупные модели разбираются.
local function collect(inst, out)
	for _, child in inst:GetChildren() do
		if child:IsA("Folder") then
			collect(child, out)
		elseif child:IsA("Model") or child:IsA("BasePart") then
			local _, size = bounds(child)
			if child:IsA("Model") and size and math.max(size.X, size.Z) > 40 and #child:GetChildren() > 1 then
				collect(child, out)
			else
				table.insert(out, child)
			end
		end
	end
end

local function terrainHeight(x: number, z: number): number?
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { workspace.Terrain }
	local hit = workspace:Raycast(Vector3.new(x, 500, z), Vector3.new(0, -1000, 0), params)
	return hit and hit.Position.Y
end

local function resnap(cfg, grid)
	local items = {}
	for _, p in cfg.Resnap do
		local g = path(p)
		if g then
			collect(g, items)
		end
	end
	local moved, total = 0, 0
	for _, item in items do
		local cf = bounds(item)
		if cf then
			local i, j = cellAt(grid, cf.X, cf.Z)
			if i then
				total += 1
				local ground = item:GetAttribute("WorldGround")
				if ground == nil then
					ground = terrainHeight(cf.X, cf.Z) or grid.raw[i][j]
					item:SetAttribute("WorldGround", ground)
				end
				local want = grid.level[i][j] - ground
				local have = item:GetAttribute("WorldLift") or 0
				local d = want - have
				if math.abs(d) > 0.01 then
					if item:IsA("Model") then
						item:PivotTo(item:GetPivot() + Vector3.new(0, d, 0))
					else
						item.CFrame += Vector3.new(0, d, 0)
					end
					moved += 1
				end
				item:SetAttribute("WorldLift", want)
			end
		end
	end
	return moved, total
end

---------------------------------------------------------------------------

local function clearTerrain(data)
	local T = workspace.Terrain
	local note = ""
	if not ServerStorage:FindFirstChild("MapBackup_BeforeBlockWorld") then
		local ox, oz = data.Origin[1], data.Origin[2]
		local size = #data.Rows[1] * data.Cell
		local region = Region3int16.new(
			Vector3int16.new(ox / 4, -24 / 4, oz / 4),
			Vector3int16.new((ox + size) / 4, 72 / 4, (oz + size) / 4)
		)
		local copy = T:CopyRegion(region)
		copy.Name = "MapBackup_BeforeBlockWorld"
		copy:SetAttribute("Corner", Vector3.new(ox, -24, oz))
		copy.Parent = ServerStorage
		note = "бэкап → ServerStorage.MapBackup_BeforeBlockWorld, "
	end
	T:Clear()
	return note .. "террейн удалён полностью"
end

function BlockWorldBuilder.build()
	local cfg = cfgModule("BlockWorld")
	local data = cfgModule("BlockWorldHeights")
	local grid = makeGrid(cfg, data)
	local lines = {}

	-- 1. посадка объектов (пока террейн ещё есть — запоминаем исходную землю)
	local moved, total = resnap(cfg, grid)
	table.insert(
		lines,
		("посажено на блоки: %d из %d объектов вне города"):format(
			moved,
			total
		)
	)

	-- 2. блоки
	local parentPath = table.clone(cfg.FolderPath)
	local name = table.remove(parentPath)
	local parent = path(parentPath)
	local old = parent:FindFirstChild(name)
	if old then
		old:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = parent
	local blocks = buildBlocks(cfg, grid, folder)

	local levels, kinds = {}, {}
	for i = 1, grid.nx do
		for j = 1, grid.nz do
			if not grid.excluded[i][j] then
				levels[grid.level[i][j]] = true
				kinds[grid.kind[i][j]] = (kinds[grid.kind[i][j]] or 0) + 1
			end
		end
	end
	local ll, kl = {}, {}
	for l in levels do
		table.insert(ll, l)
	end
	table.sort(ll)
	for k, n in kinds do
		table.insert(kl, ("%s %d"):format(k, n))
	end
	table.sort(kl)
	table.insert(
		lines,
		("блоков %d; клеток: %s; уровни: %s → %s"):format(
			blocks,
			table.concat(kl, ", "),
			table.concat(ll, " "),
			folder:GetFullName()
		)
	)

	-- 3. террейн
	table.insert(lines, clearTerrain(data))

	if isEditMode() then
		pcall(function()
			game:GetService("ChangeHistoryService"):SetWaypoint("BlockWorldBuilder.build")
		end)
	end
	local text = "[Блочный мир] " .. table.concat(lines, "\n[Блочный мир] ")
	print(text)
	return text
end

return BlockWorldBuilder
