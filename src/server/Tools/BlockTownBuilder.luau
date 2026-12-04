--!nonstrict

-- Генератор блочного стартового города по Config/BlockTown (коды_документация.md, раздел 18).
--
-- Studio (режим Edit), Command Bar или MCP — одна строка, идемпотентно:
--   require(game.ServerScriptService.Server.Tools.BlockTownBuilder:Clone()).build()
-- После неё — расстановка пака моделей на блоки:
--   require(game.ServerScriptService.Server.Tools.TownBuilder:Clone()).build()
--
-- build():
--   1. Бэкап террейна внутри стен → ServerStorage.MapBackup_BeforeBlockTown (один раз), очистка террейна.
--   2. Сетка ячеек → (вид, уровень) по зонам; газон у края с более низкой ячейкой → бордюр.
--   3. Жадное слияние ячеек в прямоугольники, нарезка на плитки (Tile) по глобальной сетке,
--      шахматка двух тонов → Workspace.World.SafeZone.BlockTown (папка пересоздаётся).
--   4. Подъём старых построек на уровень блока под ними (атрибут BlockLift), точка спавна — на площадь.
--   5. Башня на фоне.
--   6. Отчёт: число блоков, что поднято, что стоит на перепаде уровней.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

-- Studio в режиме редактирования (не плейтест). RunService:IsEdit() доступен только плагинам.
local function isEditMode(): boolean
	return RunService:IsStudio() and not RunService:IsRunning()
end
local ServerStorage = game:GetService("ServerStorage")

local BlockTownBuilder = {}

local function loadConfig()
	local m = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("BlockTown")
	return require(if isEditMode() then m:Clone() else m)
end

local function path(list)
	local node = workspace
	for _, name in list do
		node = node and node:FindFirstChild(name)
	end
	return node
end

---------------------------------------------------------------------------
-- Сетка
---------------------------------------------------------------------------

local function makeGrid(cfg)
	local b, c = cfg.Bounds, cfg.Cell
	local nx, nz = math.floor((b[3] - b[1]) / c + 0.5), math.floor((b[4] - b[2]) / c + 0.5)
	local kind, level = {}, {}
	for i = 1, nx do
		kind[i], level[i] = {}, {}
		local x = b[1] + (i - 0.5) * c
		for j = 1, nz do
			local z = b[2] + (j - 0.5) * c
			for _, zn in cfg.Zones do
				if x > zn[1] and x < zn[3] and z > zn[2] and z < zn[4] then
					kind[i][j], level[i][j] = zn[5], zn[6]
				end
			end
		end
	end
	-- бордюры: газон рядом с более низкой ячейкой
	local curb = {}
	for i = 1, nx do
		for j = 1, nz do
			if kind[i][j] == "Lawn" then
				for _, d in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
					local a, bb = i + d[1], j + d[2]
					if a >= 1 and a <= nx and bb >= 1 and bb <= nz and level[a][bb] < level[i][j] then
						table.insert(curb, { i, j })
						break
					end
				end
			end
		end
	end
	for _, p in curb do
		kind[p[1]][p[2]] = "Curb"
	end
	return { nx = nx, nz = nz, kind = kind, level = level, x0 = b[1], z0 = b[2], c = c }
end

local function levelAt(grid, x: number, z: number): number?
	local i = math.floor((x - grid.x0) / grid.c) + 1
	local j = math.floor((z - grid.z0) / grid.c) + 1
	if i < 1 or i > grid.nx or j < 1 or j > grid.nz then
		return nil
	end
	return grid.level[i][j]
end
BlockTownBuilder.levelAt = levelAt

-- Жадное слияние одинаковых ячеек в прямоугольники (в ячейках).
local function rectangles(grid)
	local used = {}
	for i = 1, grid.nx do
		used[i] = {}
	end
	local out = {}
	for j = 1, grid.nz do
		for i = 1, grid.nx do
			if not used[i][j] then
				local k, l = grid.kind[i][j], grid.level[i][j]
				local w = 1
				while
					i + w <= grid.nx
					and not used[i + w][j]
					and grid.kind[i + w][j] == k
					and grid.level[i + w][j] == l
				do
					w += 1
				end
				local h = 1
				local grow = true
				while grow and j + h <= grid.nz do
					for a = i, i + w - 1 do
						if used[a][j + h] or grid.kind[a][j + h] ~= k or grid.level[a][j + h] ~= l then
							grow = false
							break
						end
					end
					if grow then
						h += 1
					end
				end
				for a = i, i + w - 1 do
					for bb = j, j + h - 1 do
						used[a][bb] = true
					end
				end
				table.insert(out, { i = i, j = j, w = w, h = h, kind = k, level = l })
			end
		end
	end
	return out
end

-- Разрезать отрезок [a, b) по глобальной сетке шага t.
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
-- Постройка
---------------------------------------------------------------------------

local function buildBlocks(cfg, grid, folder)
	local count = 0
	local chunk = Instance.new("Folder")
	chunk.Name = "Blocks"
	for _, r in rectangles(grid) do
		local style = cfg.Kinds[r.kind]
		local x0, z0 = grid.x0 + (r.i - 1) * grid.c, grid.z0 + (r.j - 1) * grid.c
		local x1, z1 = x0 + r.w * grid.c, z0 + r.h * grid.c
		for _, sx in cuts(x0, x1, style.Tile) do
			for _, sz in cuts(z0, z1, style.Tile) do
				local p = Instance.new("Part")
				p.Name = r.kind
				p.Anchored = true
				p.CanTouch = false
				p.TopSurface = Enum.SurfaceType.Smooth
				p.BottomSurface = Enum.SurfaceType.Smooth
				p.Material = style.Material
				local tx = math.floor(sx[1] / style.Tile + 1e-6)
				local tz = math.floor(sz[1] / style.Tile + 1e-6)
				p.Color = if (tx + tz) % 2 == 0 then style.Color else style.Checker
				local h = r.level - cfg.Bottom
				p.Size = Vector3.new(sx[2] - sx[1], h, sz[2] - sz[1])
				p.Position = Vector3.new((sx[1] + sx[2]) / 2, cfg.Bottom + h / 2, (sz[1] + sz[2]) / 2)
				p:SetAttribute("BlockKind", r.kind)
				p:SetAttribute("Level", r.level)
				p.Parent = chunk
				count += 1
			end
		end
	end
	chunk.Parent = folder
	return count
end

local function buildTower(cfg, folder)
	local t = cfg.Tower
	if not t then
		return 0
	end
	local model = Instance.new("Model")
	model.Name = "Tower"
	local y = t.Position.Y
	local n = 0
	local function part(size, cf, color, material, name)
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.CanTouch = false
		p.CastShadow = false
		p.Size = size
		p.CFrame = cf
		p.Color = color
		p.Material = material
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Parent = model
		n += 1
		return p
	end
	for k, tier in t.Tiers do
		local w, h = tier[1], tier[2]
		local rot = CFrame.Angles(0, if k % 2 == 0 then math.rad(45) else 0, 0)
		local base = CFrame.new(t.Position.X, y + h / 2, t.Position.Z) * rot
		part(
			Vector3.new(w, h, w),
			base,
			if k % 2 == 0 then t.StoneDark else t.Stone,
			Enum.Material.Slate,
			"Tier" .. k
		)
		-- карниз и светящийся пояс на стыке ярусов
		part(
			Vector3.new(w + 6, 3, w + 6),
			base * CFrame.new(0, h / 2 - 1.5, 0),
			t.StoneDark,
			Enum.Material.Slate,
			"Ledge" .. k
		)
		local glow = part(
			Vector3.new(w + 1, 1.2, w + 1),
			base * CFrame.new(0, h / 2 - 5, 0),
			t.Glow,
			Enum.Material.Neon,
			"Glow" .. k
		)
		glow:SetAttribute("MaterialKey", "GlowCrystal")
		-- узкие «окна»-прорези на четырёх гранях
		for s = 0, 3 do
			local face = rot * CFrame.Angles(0, s * math.pi / 2, 0)
			part(
				Vector3.new(w * 0.12, h * 0.45, 0.6),
				CFrame.new(t.Position.X, y + h * 0.5, t.Position.Z) * face * CFrame.new(0, 0, -w / 2 - 0.1),
				t.Glow,
				Enum.Material.Neon,
				"Slit" .. k .. "_" .. s
			)
		end
		y += h
	end
	local top = t.Tiers[#t.Tiers][1]
	local spire = part(
		Vector3.new(top * 0.35, t.SpireHeight, top * 0.35),
		CFrame.new(t.Position.X, y + t.SpireHeight / 2, t.Position.Z) * CFrame.Angles(0, math.rad(45), 0),
		t.Stone,
		Enum.Material.Slate,
		"Spire"
	)
	local beacon = part(
		Vector3.new(8, 8, 8),
		spire.CFrame * CFrame.new(0, t.SpireHeight / 2 + 4, 0),
		t.Glow,
		Enum.Material.Neon,
		"Beacon"
	)
	local light = Instance.new("PointLight")
	light.Range = 60
	light.Brightness = 3
	light.Color = t.Glow
	light.Parent = beacon
	model.Parent = folder
	return n
end

-- Поднять детей групп на уровень блока под ними.
local function resnap(cfg, grid)
	local moved, straddle = {}, {}
	for _, p in cfg.Resnap do
		local group = path(p)
		if group then
			for _, child in group:GetChildren() do
				local cf, size
				if child:IsA("Model") then
					cf, size = child:GetBoundingBox()
				elseif child:IsA("BasePart") then
					cf, size = child.CFrame, child.Size
				end
				if cf then
					local lvl = levelAt(grid, cf.X, cf.Z)
					if lvl then
						local want = lvl - cfg.BaseLevel
						local have = child:GetAttribute("BlockLift") or 0
						if want ~= have then
							local d = Vector3.new(0, want - have, 0)
							if child:IsA("Model") then
								child:PivotTo(child:GetPivot() + d)
							else
								child.CFrame += d
							end
							child:SetAttribute("BlockLift", want)
							table.insert(moved, ("%s/%s %+d"):format(group.Name, child.Name, want - have))
						end
						-- проверка перепада под следом (крупное — шире 3 стад)
						if size.X > 3 or size.Z > 3 then
							local lo, hi = lvl, lvl
							for _, s in { { -0.4, -0.4 }, { 0.4, -0.4 }, { -0.4, 0.4 }, { 0.4, 0.4 } } do
								local l2 = levelAt(grid, cf.X + s[1] * size.X, cf.Z + s[2] * size.Z)
								if l2 then
									lo, hi = math.min(lo, l2), math.max(hi, l2)
								end
							end
							if hi ~= lo then
								table.insert(
									straddle,
									("%s/%s (уровни %d–%d)"):format(group.Name, child.Name, lo, hi)
								)
							end
						end
					end
				end
			end
		end
	end
	local spawn = path(cfg.SpawnPath)
	if spawn and spawn:IsA("BasePart") then
		local lvl = levelAt(grid, spawn.Position.X, spawn.Position.Z) or cfg.BaseLevel
		spawn.Position = Vector3.new(spawn.Position.X, lvl - spawn.Size.Y / 2 + 0.05, spawn.Position.Z)
	end
	return moved, straddle
end

local function clearTerrain(cfg)
	local b = cfg.Bounds
	local T = workspace.Terrain
	local region = Region3.new(
		Vector3.new(b[1], cfg.ClearTerrain.YFrom, b[2]),
		Vector3.new(b[3], cfg.ClearTerrain.YTo, b[4])
	)
	local note = ""
	if not ServerStorage:FindFirstChild("MapBackup_BeforeBlockTown") then
		local copy = T:CopyRegion(
			Region3int16.new(
				Vector3int16.new(math.floor(b[1] / 4), math.floor(-16 / 4), math.floor(b[2] / 4)),
				Vector3int16.new(
					math.ceil(b[3] / 4),
					math.ceil(cfg.ClearTerrain.YTo / 4),
					math.ceil(b[4] / 4)
				)
			)
		)
		copy.Name = "MapBackup_BeforeBlockTown"
		copy:SetAttribute("Corner", Vector3.new(math.floor(b[1] / 4) * 4, -16, math.floor(b[2] / 4) * 4))
		copy.Parent = ServerStorage
		note = " (бэкап → ServerStorage.MapBackup_BeforeBlockTown)"
	end
	T:FillBlock(region.CFrame, region.Size, Enum.Material.Air)
	return "террейн внутри стен убран" .. note
end

function BlockTownBuilder.build(opts)
	opts = opts or {}
	local cfg = loadConfig()
	local lines = {}
	if opts.terrain ~= false then
		table.insert(lines, clearTerrain(cfg))
	end
	local grid = makeGrid(cfg)

	local parentPath = table.clone(cfg.FolderPath)
	local name = table.remove(parentPath)
	local parent = path(parentPath)
	local old = parent:FindFirstChild(name)
	if old then
		old:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = name
	local blocks = buildBlocks(cfg, grid, folder)
	task.wait()
	local towerParts = buildTower(cfg, folder)
	folder.Parent = parent

	local counts = {}
	for i = 1, grid.nx do
		for j = 1, grid.nz do
			local k = grid.kind[i][j]
			counts[k] = (counts[k] or 0) + 1
		end
	end
	local area = {}
	for k, n in counts do
		table.insert(area, ("%s %d"):format(k, n * grid.c * grid.c))
	end
	table.sort(area)
	table.insert(
		lines,
		("блоков %d (площадь, стад²: %s), башня %d деталей → %s"):format(
			blocks,
			table.concat(area, ", "),
			towerParts,
			folder:GetFullName()
		)
	)

	local moved, straddle = resnap(cfg, grid)
	table.insert(
		lines,
		("поднято на уровни: %d%s"):format(
			#moved,
			if #moved > 0 then " (" .. table.concat(moved, ", ") .. ")" else ""
		)
	)
	if #straddle > 0 then
		table.insert(
			lines,
			"⚠ стоят на перепаде уровней: " .. table.concat(straddle, ", ")
		)
	end

	if isEditMode() then
		pcall(function()
			game:GetService("ChangeHistoryService"):SetWaypoint("BlockTownBuilder.build")
		end)
	end
	local text = "[Блочный город] " .. table.concat(lines, "\n[Блочный город] ")
	print(text)
	return text
end

return BlockTownBuilder
