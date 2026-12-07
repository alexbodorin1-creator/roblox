--!nonstrict

-- Общий для сервера (меч, видимый всем) и клиента (локальная заглушка,
-- если серверный меч не появился).

-- Строит визуальную модель одноручного меча и приваривает её к правой руке.
-- Меч чисто косметический: хитбокс считается конусом в CombatService.
-- Клиенты находят его по имени "Sword", сустав — "SwordGrip", след — "SwordTrail".
--
-- Два варианта внешнего вида:
--   * look.ModelAssetId > 0 — 3D-модель из Blender (MeshPart Blade/Guard/Grip/Pommel).
--     Сервер грузит ассет через InsertService и кладёт шаблон в
--     ReplicatedStorage.WeaponModels.<assetId>; клиент берёт шаблон оттуда.
--   * иначе (или если модель не загрузилась) — меч из двух Part.
-- В обоих случаях корень — невидимая/видимая Part "Sword" с одной и той же сваркой,
-- поэтому анимации (AnimationController) и след работают одинаково.

local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local SwordBuilder = {}

local FLICKER_TAG = "SwordGlowFlicker"

SwordBuilder.SwordName = "Sword"
SwordBuilder.FlickerTag = FLICKER_TAG -- тег мерцающих деталей Glow
SwordBuilder.ModelFolderName = "WeaponModels"

-- Кисть находится в точке (0, 0, GRIP_Z) системы корня меча; клинок направлен по −Z.
local GRIP_Z = 1.9
-- Glow — необязательная деталь со светящимися узорами (филигрань, руны): Material = Neon, цвет look.GlowColor.
-- Glow2 — вторая неоновая деталь другого цвета (look.Glow2Color), например молнии поверх узоров Glow.
local MESH_PARTS = { "Blade", "Guard", "Grip", "Pommel", "Glow", "Glow2" }
local DEFAULT_GLOW2 = Color3.fromRGB(170, 90, 255)
local DEFAULT_GLOW = Color3.fromRGB(255, 200, 60)

-- Масштаб 3D-модели оружия (look.Scale, по умолчанию 1).
local function scaleOf(look: any?): number
	local s = look and look.Scale
	return if type(s) == "number" and s > 0 then s else 1
end

local bladeSpan, applyTrailVfx, tipGlint, baseLightning, bladeFire, lightningEmitter, guardTip, guardArc, sparkEmitter -- определены ниже, используются в equip

local templates: { [number]: Model | false } = {} -- false — загрузка не удалась
local loading: { [number]: boolean } = {}
local warnedNoFolder = false

local function findHand(character: Model): BasePart?
	return character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm")
end

local function setCosmetic(part: BasePart)
	part.Anchored = false
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Massless = true
	part.CastShadow = true
end

-- Самая длинная ось детали в мировых координатах.
local function longAxis(part: BasePart): Vector3
	local s = part.Size
	if s.X >= s.Y and s.X >= s.Z then
		return part.CFrame.RightVector
	elseif s.Y >= s.Z then
		return part.CFrame.UpVector
	end
	return part.CFrame.LookVector
end

-- Ассет → шаблон, у которого детали лежат в системе «хвата»:
-- начало координат — центр Grip, клинок по −Z, гарда поперёк по X.
-- Ориентация вычисляется по самим деталям, поэтому не зависит от осей FBX-импорта.
local LOAD_ATTEMPTS = 3 -- LoadAsset на живом сервере иногда падает (троттлинг при 10+ загрузках разом)

local function buildTemplate(assetId: number): Model?
	local ok, container
	for attempt = 1, LOAD_ATTEMPTS do
		ok, container = pcall(InsertService.LoadAsset, InsertService, assetId)
		if ok and container then
			break
		end
		if attempt < LOAD_ATTEMPTS then
			task.wait(attempt * 2)
		end
	end
	if not ok or not container then
		warn(
			("[SwordBuilder] не удалось загрузить модель %d: %s"):format(
				assetId,
				tostring(container)
			)
		)
		return nil
	end

	-- Сначала точное совпадение имени, затем — «содержит» (импорт может добавить префикс/суффикс).
	-- Иначе "Glow2" попал бы в "Glow".
	local found: { [string]: MeshPart } = {}
	local used: { [Instance]: boolean } = {}
	local meshes = {}
	for _, d in container:GetDescendants() do
		if d:IsA("MeshPart") then
			table.insert(meshes, d)
		end
	end
	for _, exact in { true, false } do
		for _, key in MESH_PARTS do
			if not found[key] then
				for _, d in meshes do
					if
						not used[d]
						and (if exact then d.Name == key else string.find(d.Name, key, 1, true) ~= nil)
					then
						found[key] = d
						used[d] = true
						break
					end
				end
			end
		end
	end
	if not (found.Blade and found.Grip and found.Guard) then
		warn(("[SwordBuilder] в модели %d нет деталей Blade/Grip/Guard"):format(assetId))
		container:Destroy()
		return nil
	end

	local gripPos = found.Grip.Position
	local z = -(found.Blade.Position - gripPos).Unit
	local guardAxis = longAxis(found.Guard)
	local x = (guardAxis - z * guardAxis:Dot(z)).Unit
	local y = z:Cross(x)
	local frame = CFrame.fromMatrix(gripPos, x, y, z)

	local template = Instance.new("Model")
	template.Name = tostring(assetId)
	for _, key in MESH_PARTS do
		local src = found[key]
		if src then
			local part = src:Clone()
			part.Name = key
			for _, child in part:GetChildren() do
				if not child:IsA("SurfaceAppearance") then
					child:Destroy()
				end
			end
			setCosmetic(part)
			part.CFrame = frame:ToObjectSpace(src.CFrame)
			part.Parent = template
		end
	end
	container:Destroy()
	return template
end

-- Для studio_scripts/bake_weapon_models.luau: собрать шаблон в Studio и сохранить его в плейсе.
SwordBuilder.buildTemplate = buildTemplate

local function modelFolder(create: boolean): Folder?
	local folder = ReplicatedStorage:FindFirstChild(SwordBuilder.ModelFolderName)
	if not folder and create then
		folder = Instance.new("Folder")
		folder.Name = SwordBuilder.ModelFolderName
		folder.Parent = ReplicatedStorage
	end
	return folder
end

-- Шаблон модели. На сервере при первом обращении грузит ассет (yield), на клиенте
-- только ищет готовый шаблон в ReplicatedStorage.
function SwordBuilder.getTemplate(assetId: number): Model?
	local cached = templates[assetId]
	if cached ~= nil then
		return cached or nil
	end

	-- Готовый шаблон, сохранённый в плейсе (studio_scripts/bake_weapon_models.luau), — главный путь:
	-- не зависит от прав InsertService и сети, одинаков у сервера и всех клиентов.
	local folder = modelFolder(false)
	local baked = folder and folder:FindFirstChild(tostring(assetId))
	if baked and baked:IsA("Model") then
		if RunService:IsServer() then
			templates[assetId] = baked
		end
		return baked
	end
	if not RunService:IsServer() then
		return nil
	end

	if not folder and not warnedNoFolder then
		warnedNoFolder = true
		warn(
			"[SwordBuilder] в плейсе нет ReplicatedStorage."
				.. SwordBuilder.ModelFolderName
				.. ": открыта старая копия плейса (или rojo build). Откройте актуальную версию из Roblox"
				.. " либо запустите studio_scripts/bake_weapon_models.luau и сохраните плейс."
		)
	end
	if loading[assetId] then
		while loading[assetId] do
			task.wait()
		end
		return templates[assetId] or nil
	end
	loading[assetId] = true
	local template = buildTemplate(assetId)
	if template then
		template.Parent = modelFolder(true)
	end
	templates[assetId] = template or false
	loading[assetId] = nil
	return template
end

-- Длина оружия от кисти до самой дальней точки (острие клинка, конец серпа) в стадах.
-- 3D-модель — по запечённому шаблону (детали в системе хвата, начало координат = кисть),
-- иначе — меч из Part (корень 3.6 по Z, кисть на GRIP_Z от его центра). nil — шаблона ещё нет.
function SwordBuilder.reach(look: any?): number?
	local id = look and look.ModelAssetId
	if type(id) ~= "number" or id <= 0 then
		return GRIP_Z + 1.8
	end
	local template = SwordBuilder.getTemplate(id)
	if not template then
		return nil
	end
	local best = 0
	local scale = scaleOf(look)
	for _, part in template:GetChildren() do
		if part:IsA("BasePart") then
			local h = part.Size / 2
			for _, sx in { -1, 1 } do
				for _, sy in { -1, 1 } do
					for _, sz in { -1, 1 } do
						best = math.max(
							best,
							part.CFrame:PointToWorldSpace(Vector3.new(h.X * sx, h.Y * sy, h.Z * sz)).Magnitude
						)
					end
				end
			end
		end
	end
	return best * scale
end

-- Заранее загрузить модели (сервер, при старте), чтобы первое экипирование не ждало сеть.
function SwordBuilder.preload(looks: { any })
	for _, look in looks do
		local id = look and look.ModelAssetId
		if type(id) == "number" and id > 0 then
			task.spawn(SwordBuilder.getTemplate, id)
		end
	end
end

local function attachMesh(blade: BasePart, template: Model, look: any)
	local gripFrame = CFrame.new(0, 0, GRIP_Z)
	local scale = scaleOf(look)
	for _, src in template:GetChildren() do
		if src:IsA("BasePart") then
			local part = src:Clone()
			if part.Name == "Glow" or part.Name == "Glow2" then
				-- светящиеся узоры: неон своего цвета, текстура-палитра не нужна
				local second = part.Name == "Glow2"
				part.Material = Enum.Material.Neon
				part.Color = if second
					then (look.Glow2Color or DEFAULT_GLOW2)
					else (look.GlowColor or DEFAULT_GLOW)
				part.CastShadow = false
				(part :: MeshPart).TextureID = ""
				local vfx = look.Vfx
				if vfx and (if second then vfx.Glow2Flicker else vfx.GlowFlicker) then
					part:AddTag(FLICKER_TAG) -- мерцание — VFXController (клиент)
				end
			elseif look.UsePalette then
				-- Цвета уже в текстуре-палитре (WeaponPalette.png): не перекрашивать.
				part.Material = Enum.Material.SmoothPlastic
				part.Color = Color3.new(1, 1, 1)
				if look.PaletteTexture and look.PaletteTexture ~= "" then
					(part :: MeshPart).TextureID = look.PaletteTexture
				end
			elseif part.Name == "Blade" then
				part.Material = look.BladeMaterial or Enum.Material.Metal
				part.Color = look.BladeColor
			elseif part.Name == "Grip" then
				part.Material = Enum.Material.Leather
				part.Color = look.GripColor or Color3.fromRGB(46, 34, 28)
			else
				part.Material = Enum.Material.Metal
				part.Color = look.GuardColor
			end
			local local_ = src.CFrame
			if scale ~= 1 then
				-- Масштаб вокруг кисти (начало координат шаблона): размер и смещение детали.
				part.Size = src.Size * scale
				local_ = CFrame.new(local_.Position * scale) * local_.Rotation
			end
			part.CFrame = blade.CFrame * gripFrame * local_
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = blade
			weld.Part1 = part
			weld.Parent = part
			part.Parent = blade
		end
	end
end

-- Углы bbox детали в системе корня меча (root). Меч сразу ставится в руку, поэтому мировые
-- координаты деталей ≠ координаты корня — всё считаем относительно root.
local function cornersIn(root: BasePart, part: BasePart): { Vector3 }
	local h = part.Size / 2
	local out = {}
	for _, sx in { -1, 1 } do
		for _, sy in { -1, 1 } do
			for _, sz in { -1, 1 } do
				table.insert(
					out,
					root.CFrame:PointToObjectSpace(
						part.CFrame:PointToWorldSpace(Vector3.new(h.X * sx, h.Y * sy, h.Z * sz))
					)
				)
			end
		end
	end
	return out
end

-- Концы клинка в системе корня меча (клинок по −Z): основание у гарды и острие.
function bladeSpan(root: BasePart, part: BasePart): (number, number)
	local minZ, maxZ = math.huge, -math.huge
	for _, p in cornersIn(root, part) do
		minZ, maxZ = math.min(minZ, p.Z), math.max(maxZ, p.Z)
	end
	return maxZ, minZ + 0.05
end

-- Параметры следа из Look.Vfx: короче жизнь, сужение к хвосту, мягкое затухание, умеренное свечение.
function applyTrailVfx(trail: Trail, vfx)
	if vfx.TrailLifetime then
		trail.Lifetime = vfx.TrailLifetime
	end
	if vfx.TrailTaper then
		trail.WidthScale = NumberSequence.new(1, vfx.TrailTaper)
	end
	local t0 = vfx.TrailTransparency or 0.2
	trail.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, t0),
		NumberSequenceKeypoint.new(0.6, t0 + (1 - t0) * 0.6),
		NumberSequenceKeypoint.new(1, 1),
	})
	if vfx.TrailLightEmission then
		trail.LightEmission = vfx.TrailLightEmission
	end
end

-- Блик на острие: эмиттер без постоянного потока (Rate = 0), выпускается вручную (AnimationController) в начале удара.
function tipGlint(attachment: Attachment, cfg)
	local e = Instance.new("ParticleEmitter")
	e.Name = "TipGlint"
	e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	e.Color = ColorSequence.new(cfg.Color)
	e.LightEmission = 0.7
	e.Brightness = 2
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0) })
	e.Transparency = NumberSequence.new(0, 1)
	e.Lifetime = NumberRange.new(0.12, 0.2)
	e.Speed = NumberRange.new(0.5, 1.5)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Rotation = NumberRange.new(0, 360)
	e.RotSpeed = NumberRange.new(-180, 180)
	e.Rate = 0
	e.LockedToPart = true
	e:SetAttribute("Burst", cfg.Count)
	e.Parent = attachment
end

-- Мелкие жёлтые молнии у основания клинка: короткоживущие вытянутые искры, ориентированные по скорости,
-- с «мерцающим» размером (резкий разряд, а не облако). Атрибуты: Mode, Rate, Burst — читает setBaseLightning.
function baseLightning(blade: BasePart, z: number, cfg)
	local att = Instance.new("Attachment")
	att.Name = "BaseLightningAtt"
	att.Position = Vector3.new(0, 0, z - 0.12) -- чуть выше гарды, на клинке
	att.Parent = blade
	local e = lightningEmitter(cfg)
	e.Name = "BaseLightning"
	e.Enabled = cfg.Mode == "Always"
	e:SetAttribute("Mode", cfg.Mode)
	e.Parent = att
end

-- Острие серпа косы (деталь Guard) в системе корня меча: дальний от оси угол bbox по поперечной оси,
-- со стороны, куда смещена сама деталь, и ниже по клинку (серп загибается к рукояти).
function guardTip(root: BasePart, part: BasePart): Vector3
	local center = root.CFrame:PointToObjectSpace(part.Position)
	local sideSign = if center.X >= 0 then 1 else -1
	local best, bestScore = center, -math.huge
	for _, p in cornersIn(root, part) do
		local score = p.X * sideSign + p.Z * 0.35
		if score > bestScore then
			best, bestScore = p, score
		end
	end
	return Vector3.new(best.X, 0, best.Z)
end

-- Точки вдоль серпа косы (корневая система меча): квадратичная кривая от верха древка (0, 0, headZ)
-- через вершину дуги серпа (верх bbox детали Guard) к острию (guardTip). Внутренние точки, без концов.
function guardArc(root: BasePart, part: BasePart, headZ: number, n: number): { Vector3 }
	local tip = guardTip(root, part)
	local minZ = math.huge
	for _, p in cornersIn(root, part) do
		minZ = math.min(minZ, p.Z)
	end
	local head = Vector3.new(0, 0, headZ)
	local apex = Vector3.new(tip.X * 0.45, 0, minZ + 0.25) -- чуть ниже обуха — на неоновом лезвии
	local ctrl = apex * 2 - (head + tip) * 0.5
	local out = {}
	for i = 1, n do
		local t = 0.15 + 0.8 * (i - 1) / math.max(n - 1, 1)
		local u = 1 - t
		table.insert(out, head * (u * u) + ctrl * (2 * u * t) + tip * (t * t))
	end
	return out
end

-- Мелкие искры (точки, без вытягивания), гаснут быстро; для GuardLightning.Sparks.
function sparkEmitter(cfg): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	e.Color = ColorSequence.new(Color3.new(1, 1, 1), cfg.Color)
	e.LightEmission = 0.8
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.12), NumberSequenceKeypoint.new(1, 0) })
	e.Transparency = NumberSequence.new(0.1, 1)
	e.Lifetime = NumberRange.new(0.15, 0.3)
	e.Speed = NumberRange.new(2, 5)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Acceleration = Vector3.new(0, -12, 0)
	e.Drag = 3
	e.Rate = (cfg.Rate or 6) * 0.6
	e:SetAttribute("Burst", cfg.Burst or 4)
	return e
end

-- Эмиттер «мини-молний» (штрихи-разряды): общий для BaseLightning, BladeLightning и GuardLightning.
-- cfg.Core — цвет ядра вспышки (по умолчанию тёплый белый).
function lightningEmitter(cfg): ParticleEmitter
	local c = cfg.Color
	local e = Instance.new("ParticleEmitter")
	e.Texture = cfg.Texture or "rbxasset://textures/particles/sparkles_main.dds"
	e.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, cfg.Core or Color3.new(1, 1, 0.85)), -- белёсое ядро вспышки
		ColorSequenceKeypoint.new(0.25, c),
		ColorSequenceKeypoint.new(1, c),
	})
	e.LightEmission = 0.85
	e.Brightness = 3
	e.Orientation = Enum.ParticleOrientation.VelocityParallel
	e.Squash = NumberSequence.new(-2.2) -- сильно вытянуты вдоль полёта → «штрих» молнии
	-- мерцание: вспышка → провал → вторая вспышка → гаснет
	e.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.28),
		NumberSequenceKeypoint.new(0.3, 0.08),
		NumberSequenceKeypoint.new(0.55, 0.24),
		NumberSequenceKeypoint.new(1, 0),
	})
	e.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.7, 0.2),
		NumberSequenceKeypoint.new(1, 1),
	})
	e.Lifetime = NumberRange.new(0.08, 0.18)
	e.Speed = NumberRange.new(3, 7)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Rotation = NumberRange.new(0, 360)
	e.Drag = 6
	e.LockedToPart = true -- разряды держатся у клинка, не отстают при взмахе
	e.ZOffset = 0.3
	e.Rate = cfg.Rate
	e:SetAttribute("Burst", cfg.Burst)
	return e
end

-- Пламя вдоль клинка: несколько эмиттеров от основания к острию (у острия огонь мельче).
-- Частицы не привязаны к клинку (LockedToPart = false) — при взмахе остаётся огненный шлейф.
function bladeFire(blade: BasePart, baseZ: number, tipZ: number, cfg)
	local n = math.max(cfg.Points, 1)
	for i = 1, n do
		local k = (i - 0.5) / n
		local att = Instance.new("Attachment")
		att.Name = "BladeFireAtt"
		att.Position = Vector3.new(0, 0, baseZ + (tipZ - baseZ) * k)
		att.Parent = blade
		local size = cfg.Size * (1 - 0.45 * k)
		local e = Instance.new("ParticleEmitter")
		e.Name = "BladeFire"
		e.Texture = "rbxasset://textures/particles/fire_main.dds"
		e.Color = ColorSequence.new(cfg.Color, cfg.ColorTip)
		e.LightEmission = 0.7
		e.LightInfluence = 0.2
		e.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, size * 0.5),
			NumberSequenceKeypoint.new(0.3, size),
			NumberSequenceKeypoint.new(1, 0),
		})
		e.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.35),
			NumberSequenceKeypoint.new(0.6, 0.55),
			NumberSequenceKeypoint.new(1, 1),
		})
		e.Lifetime = NumberRange.new(0.25, 0.45)
		e.Speed = NumberRange.new(0.3, 1.2)
		e.SpreadAngle = Vector2.new(60, 60)
		e.Acceleration = Vector3.new(0, 4, 0) -- огонь тянется вверх
		e.Rotation = NumberRange.new(0, 360)
		e.RotSpeed = NumberRange.new(-90, 90)
		e.Rate = cfg.Rate
		e.LockedToPart = false
		e:SetAttribute("Burst", cfg.Burst)
		e.Parent = att
	end
end

-- Включить/выключить молнии у основания меча персонажа (по состоянию: рывок, ульта, бафф и т.п.).
-- burst = true — дополнительно выбросить пачку разрядов сразу.
function SwordBuilder.setBaseLightning(character: Model, on: boolean, burst: boolean?)
	local sword = character:FindFirstChild("Sword")
	local att = sword and sword:FindFirstChild("BaseLightningAtt")
	local e = att and att:FindFirstChild("BaseLightning")
	if not (e and e:IsA("ParticleEmitter")) then
		return
	end
	e.Enabled = on
	if on and burst then
		e:Emit(e:GetAttribute("Burst") or 6)
	end
end

-- look (необязательно): { BladeColor, GuardColor, BladeMaterial, ModelAssetId, GripColor, UsePalette, PaletteTexture, GlowColor, Vfx } из Config/Weapons.
-- Свой хват оружия (look.Grip, Config/Weapons): поворот вокруг точки хвата и сдвиг, в осях кисти.
-- Rotation — градусы (X — наклон вверх/вниз, Y — разворот влево/вправо, Z — вращение вокруг клинка), порядок YXZ.
function SwordBuilder.gripFrame(look: any?): CFrame
	local g = look and look.Grip
	if not g then
		return CFrame.identity
	end
	local cf = if g.Offset then CFrame.new(g.Offset) else CFrame.identity
	local r = g.Rotation
	if r then
		cf *= CFrame.fromEulerAnglesYXZ(math.rad(r.X), math.rad(r.Y), math.rad(r.Z))
	end
	return cf
end

local TWO_HAND_IK = "TwoHandIK"

-- Двуручный хват: левая кисть тянется к точке на рукояти (штатный IKControl Roblox, работает
-- поверх любых анимаций у всех клиентов). Скрипты суставы не трогают.
local function setTwoHanded(character: Model, blade: BasePart?, look: any?)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local old = humanoid and humanoid:FindFirstChild(TWO_HAND_IK)
	if old then
		old:Destroy()
	end
	if not (humanoid and blade and look and look.TwoHanded) then
		return
	end
	local upperArm = character:FindFirstChild("LeftUpperArm")
	local leftHand = character:FindFirstChild("LeftHand")
	if not (upperArm and leftHand) then
		return -- R6/блочный риг: двуручного хвата нет
	end
	-- Точка на рукояти ближе к навершию (+Z в системе хвата), с учётом масштаба модели.
	local att = Instance.new("Attachment")
	att.Name = "LeftGripAtt"
	att.Position = Vector3.new(0, 0, GRIP_Z + (look.LeftHandZ or 0.5) * scaleOf(look))
	att.Parent = blade
	local ik = Instance.new("IKControl")
	ik.Name = TWO_HAND_IK
	ik.Type = Enum.IKControlType.Position
	ik.ChainRoot = upperArm
	ik.EndEffector = leftHand
	ik.Target = att
	ik.Weight = 1
	ik.SmoothTime = 0 -- без сглаживания: иначе на быстрых махах кисть отстаёт от рукояти
	ik.Parent = humanoid
end

function SwordBuilder.equip(character: Model, trailColor: Color3, look: any?): BasePart?
	local existing = character:FindFirstChild(SwordBuilder.SwordName)
	if existing then
		existing:Destroy()
	end
	setTwoHanded(character, nil, nil)

	local hand = findHand(character)
	if not hand then
		return nil
	end

	local modelId = look and look.ModelAssetId
	local template = if type(modelId) == "number" and modelId > 0
		then SwordBuilder.getTemplate(modelId)
		else nil
	-- getTemplate мог уступить поток: меч могли успеть надеть повторно.
	existing = character:FindFirstChild(SwordBuilder.SwordName)
	if existing then
		existing:Destroy()
	end
	if not character.Parent then
		return nil
	end

	local blade = Instance.new("Part")
	blade.Name = SwordBuilder.SwordName
	blade.Size = Vector3.new(0.18, 0.35, 3.6)
	blade.Material = (look and look.BladeMaterial) or Enum.Material.Metal
	blade.Color = (look and look.BladeColor) or Color3.fromRGB(205, 210, 220)
	setCosmetic(blade)

	-- Клинок вытянут вперёд от кисти; R6-рука длиннее, поэтому смещение ниже.
	-- C0 = pivot (кисть) * поворот анимации * gripBlade (свой хват оружия + вынос корня на GRIP_Z).
	-- Свой хват (look.Grip) вращает оружие вокруг точки хвата, анимации кисти остаются в осях руки.
	local pivot = if hand.Name == "RightHand" then CFrame.new(0, -0.15, 0) else CFrame.new(0, -1, 0)
	local gripBlade = SwordBuilder.gripFrame(look) * CFrame.new(0, 0, -GRIP_Z)
	local gripOffset = pivot * gripBlade
	-- Сразу ставим меч в руку, а не в (0, 0, 0): при StreamingEnabled сервер решает, кому
	-- реплицировать детали, по их позиции — меч в начале координат не доходил до других игроков.
	blade.CFrame = hand.CFrame * gripOffset

	if template then
		-- Корень остаётся носителем сварки и следа, видна только меш-модель.
		blade.Transparency = 1
		blade.CastShadow = false
		attachMesh(blade, template, look)
	else
		local guard = Instance.new("Part")
		guard.Name = "Guard"
		guard.Size = Vector3.new(0.9, 0.2, 0.2)
		guard.Material = Enum.Material.Metal
		guard.Color = (look and look.GuardColor) or Color3.fromRGB(60, 60, 70)
		setCosmetic(guard)

		local guardWeld = Instance.new("WeldConstraint")
		guard.CFrame = blade.CFrame * CFrame.new(0, 0, 1.6)
		guardWeld.Part0 = blade
		guardWeld.Part1 = guard
		guardWeld.Parent = blade
		guard.Parent = blade
	end

	local grip = Instance.new("Weld")
	grip.Name = "SwordGrip"
	grip.Part0 = hand
	grip.Part1 = blade
	grip.C0 = gripOffset
	grip:SetAttribute("BaseC0", gripOffset)
	grip:SetAttribute("GripPivot", pivot)
	grip:SetAttribute("GripBlade", gripBlade)
	grip.Parent = blade

	-- След клинка между основанием и остриём; включается клиентом во время удара.
	-- У 3D-модели концы берутся из габаритов детали Blade (клинки разной длины), иначе — меч из Part.
	local baseZ, tipZ = 1.2, -1.8
	local meshBlade = template and blade:FindFirstChild("Blade")
	if meshBlade and meshBlade:IsA("BasePart") then
		baseZ, tipZ = bladeSpan(blade, meshBlade)
	end
	local vfx = look and look.Vfx
	-- точки следа: по умолчанию вдоль клинка; у косы (TrailFromGuard) — от верха древка до острия серпа (Guard)
	local trailBase, trailTip = Vector3.new(0, 0, baseZ), Vector3.new(0, 0, tipZ)
	local meshGuard = template and blade:FindFirstChild("Guard")
	local fromGuard = vfx and vfx.TrailFromGuard and meshGuard and meshGuard:IsA("BasePart")
	if fromGuard then
		trailBase, trailTip = Vector3.new(0, 0, tipZ), guardTip(blade, meshGuard :: BasePart)
	end
	-- коса: молнии и искры вдоль серпа (дуга через верх древка, вершину серпа и острие)
	if vfx and vfx.GuardLightning and fromGuard then
		local cfg = vfx.GuardLightning
		local points = guardArc(blade, meshGuard :: BasePart, tipZ, cfg.Points or 5)
		-- точки на оси древка: смещения от верха древка (− к голове: ядро пластины, + к рукояти: литая броня)
		for _, off in cfg.AxisPoints or {} do
			table.insert(points, Vector3.new(0, 0, tipZ + off))
		end
		for _, pos in points do
			local att = Instance.new("Attachment")
			att.Name = "GuardLightningAtt"
			att.Position = pos
			att.Parent = blade
			local bolt = lightningEmitter(cfg)
			bolt.Name = "GuardLightning"
			bolt.Parent = att
			if cfg.Sparks then
				local spark = sparkEmitter(cfg)
				spark.Name = "GuardSparks"
				spark.Parent = att
			end
		end
	end
	if vfx and vfx.BladeLightning then
		local cfg = vfx.BladeLightning
		local n = math.max(cfg.Points or 4, 1)
		for i = 1, n do
			local att = Instance.new("Attachment")
			att.Name = "BladeLightningAtt"
			att.Position = Vector3.new(0, 0, baseZ + (tipZ - baseZ) * (i - 0.5) / n)
			att.Parent = blade
			local e = lightningEmitter(cfg)
			e.Name = "BladeLightning"
			e.Enabled = true
			e.Parent = att
		end
	end
	if vfx and vfx.BaseLightning then
		baseLightning(blade, baseZ, vfx.BaseLightning)
	end
	if vfx and vfx.BladeFire then
		bladeFire(blade, baseZ, tipZ, vfx.BladeFire)
	end
	if vfx and vfx.TrailCoverage then
		trailBase = trailTip + (trailBase - trailTip) * vfx.TrailCoverage
	end
	local a0 = Instance.new("Attachment")
	a0.Name = "TrailBase"
	a0.Position = trailBase
	a0.Parent = blade
	local a1 = Instance.new("Attachment")
	a1.Name = "TrailTip"
	a1.Position = trailTip
	a1.Parent = blade

	local trail = Instance.new("Trail")
	trail.Name = "SwordTrail"
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = 0.15
	trail.LightEmission = 1
	trail.FaceCamera = false
	trail.Color = ColorSequence.new(trailColor)
	trail.Transparency = NumberSequence.new(0.2, 1)
	trail.Enabled = false
	if vfx then
		applyTrailVfx(trail, vfx)
		if vfx.TipGlint then
			tipGlint(a1, vfx.TipGlint)
		end
	end
	trail.Parent = blade

	blade.Parent = character
	if template then
		setTwoHanded(character, blade, look)
	end
	return blade
end

return SwordBuilder
