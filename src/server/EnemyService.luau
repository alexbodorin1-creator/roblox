--!nonstrict

-- Серверные мобы: спавн, AI-автомат состояний, получение урона, стойка, респавн.
-- Состояния: Idle → Chase → Telegraph (красная подсветка) → Attack → Recover → Chase …
--            Staggered (после парирования/сбития стойки), Return (поводок), Dead.
-- Удар моба по игроку разрешается через CombatService.resolveIncomingHit
-- (подключается через setHitResolver, чтобы не было циклического require).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Enemies = require(Shared:WaitForChild("Config"):WaitForChild("Enemies"))
local Hitbox = require(Shared:WaitForChild("Util"):WaitForChild("Hitbox"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local SwordBuilder = require(Shared:WaitForChild("Util"):WaitForChild("SwordBuilder"))

local SessionService = require(script.Parent.SessionService)

local AI_TICK = 0.1
local ATTACK_RANGE_TOLERANCE = 1
local RETURN_ARRIVE_DISTANCE = 3
local TELEGRAPH_COLOR = Color3.fromRGB(255, 40, 40)
local STAGGER_COLOR = Color3.fromRGB(255, 220, 80)
local ENEMY_TRAIL_COLOR = Color3.fromRGB(255, 80, 80)

local EnemyService = {}

local enemies = {} -- массив записей врагов
local hitResolver: ((Player, any) -> string)? = nil
local combatEvent: RemoteEvent
local templateFolder: Folder

local function now(): number
	return os.clock()
end

---------------------------------------------------------------------------
-- Построение модели
---------------------------------------------------------------------------

-- Запасной блочный риг, если CreateHumanoidModelFromDescription недоступен.
local function buildFallbackRig(config): Model
	local model = Instance.new("Model")

	local function part(name: string, size: Vector3, offset: CFrame?, transparent: boolean?): BasePart
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.Color = config.BodyColor
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Transparency = if transparent then 1 else 0
		p.Parent = model
		if offset then
			p.CanCollide = false
			p.Massless = true
		end
		return p
	end

	local root = part("HumanoidRootPart", Vector3.new(2, 2, 1))
	root.CFrame = CFrame.new()
	local pieces = {
		part("Head", Vector3.new(1.2, 1.2, 1.2), CFrame.new(0, 1.6, 0)),
		part("Right Arm", Vector3.new(1, 2, 1), CFrame.new(1.5, 0, 0)),
		part("Left Arm", Vector3.new(1, 2, 1), CFrame.new(-1.5, 0, 0)),
		part("Legs", Vector3.new(2, 2, 1), CFrame.new(0, -2, 0)),
	}
	local offsets = { CFrame.new(0, 1.6, 0), CFrame.new(1.5, 0, 0), CFrame.new(-1.5, 0, 0), CFrame.new(0, -2, 0) }
	for i, p in pieces do
		p.CFrame = root.CFrame * offsets[i]
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = root
		weld.Part1 = p
		weld.Parent = p
	end

	local humanoid = Instance.new("Humanoid")
	humanoid.HipHeight = 3
	humanoid.Parent = model
	model.PrimaryPart = root
	return model
end

local function buildRig(config): Model
	local ok, model = pcall(function()
		local desc = Instance.new("HumanoidDescription")
		desc.HeadColor = config.BodyColor
		desc.TorsoColor = config.BodyColor
		desc.LeftArmColor = config.BodyColor
		desc.RightArmColor = config.BodyColor
		desc.LeftLegColor = config.BodyColor
		desc.RightLegColor = config.BodyColor
		return Players:CreateHumanoidModelFromDescription(desc, Enum.HumanoidRigType.R15)
	end)
	if not ok or not model then
		warn("[Башня] не удалось создать R15-риг моба, используем блочный: " .. tostring(model))
		model = buildFallbackRig(config)
	end
	model.Name = config.Id
	return model
end

---------------------------------------------------------------------------
-- Оформление: полоска HP над головой, подсветка телеграфа, меч
---------------------------------------------------------------------------

local function buildBillboard(enemy)
	local head = enemy.model:FindFirstChild("Head") or enemy.root
	local gui = Instance.new("BillboardGui")
	gui.Name = "EnemyBar"
	gui.Size = UDim2.fromOffset(140, 30)
	gui.StudsOffset = Vector3.new(0, 2.2, 0)
	gui.AlwaysOnTop = true
	gui.MaxDistance = 80
	gui.Adornee = head

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.new(1, 0, 0, 16)
	label.Font = Enum.Font.GothamBold
	label.TextSize = 13
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.5
	label.Text = enemy.config.DisplayName
	label.Parent = gui

	local back = Instance.new("Frame")
	back.Position = UDim2.fromOffset(0, 18)
	back.Size = UDim2.new(1, 0, 0, 6)
	back.BackgroundColor3 = Color3.fromRGB(20, 20, 25)
	back.BackgroundTransparency = 0.3
	back.BorderSizePixel = 0
	back.Parent = gui

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = Color3.fromRGB(230, 60, 60)
	fill.BorderSizePixel = 0
	fill.Parent = back

	gui.Parent = head
	enemy.barFill = fill
	enemy.billboard = gui
end

local function updateBar(enemy)
	if enemy.barFill then
		local ratio = math.clamp(enemy.humanoid.Health / enemy.humanoid.MaxHealth, 0, 1)
		enemy.barFill.Size = UDim2.fromScale(ratio, 1)
	end
end

local function setHighlight(enemy, color: Color3?)
	local h = enemy.highlight
	if not h then
		return
	end
	if color then
		h.FillColor = color
		h.OutlineColor = color
		h.Enabled = true
	else
		h.Enabled = false
	end
end

---------------------------------------------------------------------------
-- Регистрация и респавн
---------------------------------------------------------------------------

local register

local function respawn(enemy)
	local index = table.find(enemies, enemy)
	if index then
		table.remove(enemies, index)
	end
	if enemy.model then
		enemy.model:Destroy()
	end

	local model = enemy.template:Clone()
	model:PivotTo(enemy.spawnCFrame)
	model.Parent = workspace
	register(model, enemy.config, enemy.spawnCFrame, enemy.template)
end

local function die(enemy)
	if enemy.state == "Dead" then
		return
	end
	enemy.state = "Dead"
	setHighlight(enemy, nil)
	if enemy.billboard then
		enemy.billboard.Enabled = false
	end
	enemy.humanoid.Health = 0
	task.delay(enemy.config.RespawnTime, respawn, enemy)
end

function register(model: Model, config, spawnCFrame: CFrame, template: Model)
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local root = model:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root then
		warn(("[Башня] у моба %s нет Humanoid/HumanoidRootPart"):format(model.Name))
		return nil
	end

	humanoid.MaxHealth = config.MaxHealth
	humanoid.Health = config.MaxHealth
	humanoid.WalkSpeed = if config.Stationary then 0 else config.WalkSpeed
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	model:SetAttribute("EnemyId", config.Id)
	CollectionService:AddTag(model, Enemies.Tag)

	local enemy = {
		config = config,
		model = model,
		humanoid = humanoid,
		root = root,
		spawnCFrame = spawnCFrame,
		template = template,
		state = "Idle",
		stateUntil = 0,
		target = nil,
		nextAttackAt = 0,
		poise = 0,
		staggeredUntil = 0,
	}

	local highlight = Instance.new("Highlight")
	highlight.Name = "Telegraph"
	highlight.FillTransparency = 0.45
	highlight.OutlineTransparency = 0
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	highlight.Enabled = false
	highlight.Parent = model
	enemy.highlight = highlight

	buildBillboard(enemy)
	SwordBuilder.equip(model, ENEMY_TRAIL_COLOR)

	humanoid.HealthChanged:Connect(function()
		updateBar(enemy)
	end)
	humanoid.Died:Connect(function()
		die(enemy)
	end)

	-- Физикой моба управляет сервер (иначе ближайший игрок получит владение и сможет его двигать).
	pcall(function()
		root:SetNetworkOwner(nil)
	end)

	table.insert(enemies, enemy)
	return enemy
end

-- Позиция на земле под точкой (или создаём площадку, если земли нет).
local function groundCFrame(position: Vector3): CFrame
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = CollectionService:GetTagged(Enemies.Tag)

	local result = workspace:Raycast(position + Vector3.new(0, 50, 0), Vector3.new(0, -200, 0), params)
	if result then
		return CFrame.new(result.Position + Vector3.new(0, 3.5, 0))
	end

	local platform = Instance.new("Part")
	platform.Name = "TrainingPlatform"
	platform.Anchored = true
	platform.Size = Vector3.new(60, 1, 60)
	platform.Position = Vector3.new(position.X, 0, position.Z)
	platform.Color = Color3.fromRGB(90, 95, 105)
	platform.Material = Enum.Material.Slate
	platform.Parent = workspace
	return CFrame.new(position.X, 4, position.Z)
end

local function autoSpawn()
	local spawnLocation = workspace:FindFirstChildWhichIsA("SpawnLocation", true)
	local base = if spawnLocation then spawnLocation.Position else Vector3.zero

	for _, entry in Enemies.AutoSpawn do
		local config = Enemies.get(entry.Id)
		if not config then
			warn("[Башня] неизвестный моб в AutoSpawn: " .. tostring(entry.Id))
			continue
		end

		-- Модель, уже расставленная в Studio, используется как есть.
		local existing = workspace:FindFirstChild(config.Id)
		if existing and existing:IsA("Model") and existing:FindFirstChildOfClass("Humanoid") then
			existing.Archivable = true
			local template = existing:Clone()
			template.Parent = templateFolder
			register(existing, config, existing:GetPivot(), template)
			continue
		end

		local model = buildRig(config)
		local template = model:Clone()
		template.Parent = templateFolder

		-- Лицом к точке спавна игроков.
		local cf = groundCFrame(base + entry.Offset)
		local facing = Vector3.new(base.X, cf.Y, base.Z)
		if (facing - cf.Position).Magnitude > 0.1 then
			cf = CFrame.lookAt(cf.Position, facing)
		end

		model:PivotTo(cf)
		model.Parent = workspace
		register(model, config, cf, template)
	end
end

---------------------------------------------------------------------------
-- Боевое API (используется CombatService)
---------------------------------------------------------------------------

function EnemyService.setHitResolver(resolver: (Player, any) -> string)
	hitResolver = resolver
end

function EnemyService.getAll()
	return enemies
end

function EnemyService.isAlive(enemy): boolean
	return enemy.state ~= "Dead" and enemy.humanoid.Health > 0 and enemy.model.Parent ~= nil
end

local function stagger(enemy, duration: number)
	enemy.state = "Staggered"
	enemy.staggeredUntil = now() + duration
	enemy.poise = 0
	enemy.humanoid:MoveTo(enemy.root.Position)
	setHighlight(enemy, STAGGER_COLOR)
end

-- Нанести урон мобу. Возвращает итог для клиента атакующего.
function EnemyService.takeDamage(enemy, damage: number, poiseDamage: number, source: Player?)
	if not EnemyService.isAlive(enemy) then
		return nil
	end
	local config = enemy.config

	if enemy.state == "Staggered" then
		damage *= config.StaggerDamageMultiplier
	end
	damage = math.floor(damage + 0.5)

	local humanoid = enemy.humanoid
	humanoid.Health = math.max(humanoid.Health - damage, 0)

	-- Агр на ударившего.
	if source and (enemy.state == "Idle" or enemy.state == "Return") then
		enemy.target = source
		enemy.state = "Chase"
	end

	local staggered = false
	if enemy.state ~= "Staggered" then
		enemy.poise += poiseDamage
		if enemy.poise >= config.MaxPoise then
			stagger(enemy, config.StaggerDuration)
			staggered = true
		end
	end

	local died = humanoid.Health <= 0
	if died then
		die(enemy)
	end

	return {
		damage = damage,
		health = humanoid.Health,
		maxHealth = humanoid.MaxHealth,
		staggered = staggered,
		staggerDuration = config.StaggerDuration,
		died = died,
	}
end

---------------------------------------------------------------------------
-- AI
---------------------------------------------------------------------------

local function targetRoot(player: Player?): BasePart?
	if not player then
		return nil
	end
	local session = SessionService.get(player)
	if not SessionService.isAlive(session) then
		return nil
	end
	return session.root
end

local function findTarget(enemy): Player?
	local origin = enemy.root.Position
	local best, bestDistance = nil, enemy.config.AggroRange
	for player, session in SessionService.getAll() do
		if SessionService.isAlive(session) then
			local d = (session.root.Position - origin).Magnitude
			if d <= bestDistance then
				best, bestDistance = player, d
			end
		end
	end
	return best
end

local function face(enemy, position: Vector3)
	local root = enemy.root
	local flat = Vector3.new(position.X, root.Position.Y, position.Z)
	if (flat - root.Position).Magnitude > 0.1 then
		root.CFrame = CFrame.lookAt(root.Position, flat)
	end
end

local function startTelegraph(enemy, targetPosition: Vector3)
	enemy.state = "Telegraph"
	enemy.stateUntil = now() + enemy.config.TelegraphTime
	enemy.humanoid:MoveTo(enemy.root.Position)
	face(enemy, targetPosition)
	setHighlight(enemy, TELEGRAPH_COLOR)
end

local function performAttack(enemy)
	local config = enemy.config
	setHighlight(enemy, nil)
	enemy.nextAttackAt = now() + config.AttackCooldown

	combatEvent:FireAllClients({ kind = Remotes.CombatEventKind.Swing, character = enemy.model, combo = 3 })

	local origin = enemy.root.Position
	local forward = enemy.root.CFrame.LookVector
	local parried = false

	for player, session in SessionService.getAll() do
		if SessionService.isAlive(session) and hitResolver then
			local inside = Hitbox.inCone(
				origin,
				forward,
				session.root.Position,
				config.AttackRange + ATTACK_RANGE_TOLERANCE,
				config.AttackAngle
			)
			if inside then
				local result = hitResolver(player, { damage = config.AttackDamage, attacker = enemy.model, origin = origin })
				if result == "Parried" then
					parried = true
				end
			end
		end
	end

	if parried then
		stagger(enemy, config.StaggerDuration)
	else
		enemy.state = "Recover"
		enemy.stateUntil = now() + config.RecoverTime
	end
end

local function think(enemy, dt: number)
	local config = enemy.config
	local t = now()
	local root = enemy.root
	local humanoid = enemy.humanoid

	-- Стойка восстанавливается со временем.
	if enemy.state ~= "Staggered" and enemy.poise > 0 then
		enemy.poise = math.max(enemy.poise - config.PoiseRegenPerSecond * dt, 0)
	end

	local state = enemy.state

	if state == "Staggered" then
		if t >= enemy.staggeredUntil then
			setHighlight(enemy, nil)
			enemy.state = "Chase"
		end
		return
	elseif state == "Telegraph" then
		if t >= enemy.stateUntil then
			performAttack(enemy)
		end
		return
	elseif state == "Recover" then
		if t >= enemy.stateUntil then
			enemy.state = "Chase"
		end
		return
	end

	local distanceFromSpawn = (root.Position - enemy.spawnCFrame.Position).Magnitude

	if state == "Return" then
		humanoid:MoveTo(enemy.spawnCFrame.Position)
		if distanceFromSpawn <= RETURN_ARRIVE_DISTANCE then
			enemy.state = "Idle"
			enemy.poise = 0
			humanoid.Health = humanoid.MaxHealth
		end
		return
	end

	-- Idle / Chase: выбор и проверка цели.
	local tRoot = targetRoot(enemy.target)
	if tRoot and (tRoot.Position - root.Position).Magnitude > config.AggroRange * 1.5 then
		tRoot = nil
	end
	if not tRoot then
		enemy.target = findTarget(enemy)
		tRoot = targetRoot(enemy.target)
	end

	if not config.Stationary and distanceFromSpawn > config.LeashRange then
		enemy.target = nil
		enemy.state = "Return"
		return
	end

	if not tRoot then
		enemy.state = if config.Stationary or distanceFromSpawn <= RETURN_ARRIVE_DISTANCE then "Idle" else "Return"
		return
	end

	enemy.state = "Chase"
	local distance = (tRoot.Position - root.Position).Magnitude

	if distance <= config.AttackRange * 0.85 and t >= enemy.nextAttackAt then
		startTelegraph(enemy, tRoot.Position)
	elseif not config.Stationary and distance > config.AttackRange * 0.6 then
		humanoid:MoveTo(tRoot.Position)
	else
		humanoid:MoveTo(root.Position)
		face(enemy, tRoot.Position)
	end
end

function EnemyService.init()
	combatEvent = Remotes.get(Remotes.Names.CombatEvent)

	templateFolder = Instance.new("Folder")
	templateFolder.Name = "EnemyTemplates"
	templateFolder.Parent = ServerStorage

	autoSpawn()

	local accumulator = 0
	RunService.Heartbeat:Connect(function(dt)
		accumulator += dt
		if accumulator < AI_TICK then
			return
		end
		local step = accumulator
		accumulator = 0
		for _, enemy in table.clone(enemies) do
			if enemy.state ~= "Dead" and enemy.model.Parent then
				think(enemy, step)
			end
			-- Состояние AI видно клиентам (замах телеграфа, оглушение в анимациях).
			if enemy.model:GetAttribute(Remotes.CharacterAttributes.AIState) ~= enemy.state then
				enemy.model:SetAttribute(Remotes.CharacterAttributes.AIState, enemy.state)
			end
		end
	end)
end

return EnemyService
