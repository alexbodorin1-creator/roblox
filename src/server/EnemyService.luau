--!nonstrict

-- Серверные мобы: спавн группы, AI-автомат состояний, получение урона, стойка, респавн, награда.
-- Цикл: Idle ⇄ Patrol → Chase → Telegraph (красная подсветка) → Attack → Recover → Chase …
--       Staggered (после парирования/сбития стойки), Return (поводок), Dead → Respawn.
-- Цель: сначала тот, кто больше всех бил моба за AggroMemory (агро-таблица),
--       иначе текущая цель, иначе ближайший игрок в AggroRange (не в безопасной зоне).
-- Каждый моб — независимая запись; один тик AI обходит всех, ошибка одного не роняет остальных.
-- Удар моба по игроку разрешается через CombatService.resolveIncomingHit
-- (подключается через setHitResolver, чтобы не было циклического require).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Enemies = require(Shared:WaitForChild("Config"):WaitForChild("Enemies"))
local Pvp = require(Shared:WaitForChild("Config"):WaitForChild("Pvp"))
local Hitbox = require(Shared:WaitForChild("Util"):WaitForChild("Hitbox"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local SwordBuilder = require(Shared:WaitForChild("Util"):WaitForChild("SwordBuilder"))

local SessionService = require(script.Parent.SessionService)
local PvpService = require(script.Parent.PvpService)
local EconomyService = require(script.Parent.EconomyService)
local LootService = require(script.Parent.LootService)
local PartyService = require(script.Parent.PartyService)

local AI_TICK = 0.1
local ATTACK_RANGE_TOLERANCE = 1
local RETURN_ARRIVE_DISTANCE = 3
local PATROL_ARRIVE_DISTANCE = 2.5
local PATROL_TIMEOUT = 6
local MOVE_REPATH_INTERVAL = 0.2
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
	local offsets =
		{ CFrame.new(0, 1.6, 0), CFrame.new(1.5, 0, 0), CFrame.new(-1.5, 0, 0), CFrame.new(0, -2, 0) }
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
		warn(
			"[Башня] не удалось создать R15-риг моба, используем блочный: "
				.. tostring(model)
		)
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
-- Регистрация, смерть, награда, респавн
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

-- Награда каждому, кто внёс урон (кооперативно: не делится, а выдаётся всем).
local function rewardContributors(enemy)
	local reward = enemy.config.MoneyReward

	for player, entry in enemy.threat do
		if player.Parent and entry.damage > 0 then
			if reward > 0 then
				local moneyMultiplier = PartyService.getKillMultipliers(player)
				local amount = math.floor(reward * moneyMultiplier + 0.5)
				EconomyService.add(player, amount, "kill:" .. enemy.config.Id)
			end

			-- Каждый участник роллит добычу сам; ошибка лута не должна ломать респавн моба.
			local ok, err = pcall(LootService.grantKill, player, enemy.config.Id)
			if not ok then
				warn(("[Башня] лут %s (%s): %s"):format(player.Name, enemy.config.Id, tostring(err)))
			end
		end
	end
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
	rewardContributors(enemy)
	enemy.model:SetAttribute(Remotes.CharacterAttributes.AIState, "Dead")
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
		initialMaxHealth = config.MaxHealth,
		stateUntil = now() + math.random() * config.PatrolWaitMax,
		target = nil,
		nextRetargetAt = 0,
		nextMoveAt = 0,
		nextAttackAt = now() + math.random(), -- рассинхрон атак группы
		poise = 0,
		staggeredUntil = 0,
		threat = {}, -- [Player] = { damage, lastAt } — агро-таблица
		-- Свой угол окружения цели, чтобы группа не толпилась в одной точке.
		slotAngle = math.random() * math.pi * 2,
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
	if not config.Unarmed then
		SwordBuilder.equip(model, ENEMY_TRAIL_COLOR)
	end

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

	local platform = workspace:FindFirstChild("TrainingPlatform")
	if not platform then
		platform = Instance.new("Part")
		platform.Name = "TrainingPlatform"
		platform.Anchored = true
		platform.Size = Vector3.new(90, 1, 90)
		platform.Position = Vector3.new(position.X, 0, position.Z)
		platform.Color = Color3.fromRGB(90, 95, 105)
		platform.Material = Enum.Material.Slate
		platform.Parent = workspace
	end
	return CFrame.new(position.X, 4, position.Z)
end

local function autoSpawn()
	local spawnLocation = workspace:FindFirstChildWhichIsA("SpawnLocation", true)
	local base = if spawnLocation then spawnLocation.Position else Vector3.zero

	-- Точки спавна, расставленные в Studio (Workspace.World.Spawns.Enemies).
	local spawnPoints: Instance? = workspace
	for _, name in Enemies.SpawnPointsPath do
		spawnPoints = spawnPoints and spawnPoints:FindFirstChild(name)
	end

	for _, entry in Enemies.AutoSpawn do
		local config = Enemies.get(entry.Id)
		if not config then
			warn("[Башня] неизвестный моб в AutoSpawn: " .. tostring(entry.Id))
			continue
		end
		local name = entry.Name or config.Id

		-- Модель, уже расставленная в Studio, используется как есть.
		local existing = workspace:FindFirstChild(name)
		if
			existing
			and existing:IsA("Model")
			and existing:FindFirstChildOfClass("Humanoid")
			and not CollectionService:HasTag(existing, Enemies.Tag)
		then
			existing.Archivable = true
			local template = existing:Clone()
			template.Parent = templateFolder
			register(existing, config, existing:GetPivot(), template)
			continue
		end

		local model = buildRig(config)
		model.Name = name
		local template = model:Clone()
		template.Parent = templateFolder

		-- Лицом к точке спавна игроков.
		local point = spawnPoints and entry.Spawn and spawnPoints:FindFirstChild(entry.Spawn)
		local position = if point and point:IsA("BasePart") then point.Position else base + entry.Offset
		local cf = groundCFrame(position)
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

-- Найти запись врага по модели (для скиллов/хитбоксов по Instance).
function EnemyService.fromModel(model: Instance)
	for _, enemy in enemies do
		if enemy.model == model then
			return enemy
		end
	end
	return nil
end

-- Топ игроков по урону: процент считается от изначального HP моба,
-- поэтому кооп-дамаг по одному мобу не «раздувает» каждую строку.
function EnemyService.getTopContributors(enemy, limit: number?)
	local rows = {}

	for player, entry in enemy.threat do
		if player.Parent and entry.damage > 0 then
			table.insert(rows, { player = player, damage = entry.damage })
		end
	end

	table.sort(rows, function(a, b)
		if a.damage == b.damage then
			return a.player.UserId < b.player.UserId
		end
		return a.damage > b.damage
	end)

	local initialMaxHealth = math.max(enemy.initialMaxHealth or enemy.humanoid.MaxHealth, 1)
	local result = {}

	for index = 1, math.min(#rows, limit or 5) do
		local row = rows[index]
		table.insert(result, {
			userId = row.player.UserId,
			name = row.player.DisplayName,
			damage = row.damage,
			percent = math.clamp(row.damage / initialMaxHealth * 100, 0, 100),
		})
	end

	return result
end

-- Каждому, кто уже бил моба (кроме ударившего), сразу обновляем таблицу:
-- атакующий получает её же внутри события Hit.
local function notifyContributors(enemy, skip: Player?)
	if not combatEvent then
		return
	end

	local contributors = EnemyService.getTopContributors(enemy, 5)

	for player in enemy.threat do
		if player ~= skip and player.Parent then
			combatEvent:FireClient(player, {
				kind = Remotes.CombatEventKind.TargetContributors,
				target = enemy.model,
				contributors = contributors,
			})
		end
	end
end

local function stagger(enemy, duration: number)
	enemy.state = "Staggered"
	enemy.staggeredUntil = now() + duration
	enemy.poise = 0
	enemy.humanoid:MoveTo(enemy.root.Position)
	setHighlight(enemy, STAGGER_COLOR)
end

local function addThreat(enemy, player: Player, amount: number)
	local entry = enemy.threat[player]
	if not entry then
		entry = { damage = 0, lastAt = 0 }
		enemy.threat[player] = entry
	end
	entry.damage += amount
	entry.lastAt = now()
end

-- Нанести урон мобу. Безопасно вызывать для нескольких мобов в одном ударе:
-- у каждого своя запись, общих мутаций нет. Возвращает итог для клиента атакующего.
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

	-- Агро: ударивший попадает в таблицу угроз и сразу становится кандидатом в цели.
	if source then
		addThreat(enemy, source, damage)
		enemy.nextRetargetAt = 0
		if enemy.state == "Idle" or enemy.state == "Patrol" or enemy.state == "Return" then
			enemy.state = "Chase"
		end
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
	if not died then
		notifyContributors(enemy, source)
	end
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

-- Оглушить моба извне (парирование его удара).
function EnemyService.stagger(enemy)
	if EnemyService.isAlive(enemy) then
		stagger(enemy, enemy.config.StaggerDuration)
	end
end

---------------------------------------------------------------------------
-- Выбор цели
---------------------------------------------------------------------------

-- Корень живого игрока, которого можно атаковать (не в безопасной зоне).
local function validTargetRoot(player: Player?): BasePart?
	if not player or not player.Parent then
		return nil
	end
	local session = SessionService.get(player)
	if not SessionService.isAlive(session) then
		return nil
	end
	if Pvp.MobsIgnoreSafeZone and PvpService.isInSafeZone(player) then
		return nil
	end
	return session.root
end

-- Приоритет: 1) больше всех нанёс урона за AggroMemory (и не убежал слишком далеко);
-- 2) текущая цель, если всё ещё рядом; 3) ближайший игрок в AggroRange.
local function selectTarget(enemy, t: number): Player?
	local config = enemy.config
	local origin = enemy.root.Position
	local chaseLimit = math.max(config.AggroRange * 1.5, config.LeashRange)

	local best, bestDamage, bestTime = nil, 0, 0
	for player, entry in enemy.threat do
		local root = validTargetRoot(player)
		if t - entry.lastAt > config.AggroMemory or not root then
			-- Забываем ушедших/умерших/давно не бивших (урон остаётся для награды — только в die).
			if not player.Parent then
				enemy.threat[player] = nil
			end
		elseif (root.Position - origin).Magnitude <= chaseLimit then
			if entry.damage > bestDamage or (entry.damage == bestDamage and entry.lastAt > bestTime) then
				best, bestDamage, bestTime = player, entry.damage, entry.lastAt
			end
		end
	end
	if best then
		return best
	end

	local currentRoot = validTargetRoot(enemy.target)
	if currentRoot and (currentRoot.Position - origin).Magnitude <= config.AggroRange * 1.5 then
		return enemy.target
	end

	local nearest, nearestDistance = nil, config.AggroRange
	for player in SessionService.getAll() do
		local root = validTargetRoot(player)
		if root then
			local d = (root.Position - origin).Magnitude
			if d <= nearestDistance then
				nearest, nearestDistance = player, d
			end
		end
	end
	return nearest
end

---------------------------------------------------------------------------
-- Поведение
---------------------------------------------------------------------------

local function face(enemy, position: Vector3)
	local root = enemy.root
	local flat = Vector3.new(position.X, root.Position.Y, position.Z)
	if (flat - root.Position).Magnitude > 0.1 then
		root.CFrame = CFrame.lookAt(root.Position, flat)
	end
end

local function moveTo(enemy, position: Vector3, t: number)
	if t >= enemy.nextMoveAt then
		enemy.nextMoveAt = t + MOVE_REPATH_INTERVAL
		enemy.humanoid:MoveTo(position)
	end
end

local function stop(enemy)
	enemy.humanoid:MoveTo(enemy.root.Position)
	enemy.nextMoveAt = 0
end

local function startTelegraph(enemy, targetPosition: Vector3)
	enemy.state = "Telegraph"
	enemy.stateUntil = now() + enemy.config.TelegraphTime
	stop(enemy)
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

	-- Мульти-хит: каждый игрок в конусе получает удар ровно один раз.
	for player, session in SessionService.getAll() do
		if hitResolver and validTargetRoot(player) then
			local inside = Hitbox.inCone(
				origin,
				forward,
				session.root.Position,
				config.AttackRange + ATTACK_RANGE_TOLERANCE,
				config.AttackAngle
			)
			if inside then
				local result, _, reflected = hitResolver(player, {
					damage = config.AttackDamage,
					attacker = enemy.model,
					origin = origin,
				})
				if result == "Parried" then
					parried = true
					if reflected and reflected > 0 then
						-- Perfect block: блокирующий возвращает врагу долю урона своего оружия.
						EnemyService.takeDamage(enemy, reflected, 0, player)
					end
				end
			end
		end
	end

	if EnemyService.isAlive(enemy) then
		if parried then
			stagger(enemy, config.StaggerDuration)
		else
			enemy.state = "Recover"
			enemy.stateUntil = now() + config.RecoverTime
		end
	end
end

local function startPatrolWait(enemy, t: number)
	local config = enemy.config
	enemy.state = "Idle"
	enemy.stateUntil = t
		+ config.PatrolWaitMin
		+ math.random() * (config.PatrolWaitMax - config.PatrolWaitMin)
end

local function think(enemy, dt: number)
	local config = enemy.config
	local t = now()
	local root = enemy.root

	-- Стойка восстанавливается со временем.
	if enemy.state ~= "Staggered" and enemy.poise > 0 then
		enemy.poise = math.max(enemy.poise - config.PoiseRegenPerSecond * dt, 0)
	end

	local state = enemy.state

	-- Состояния с таймером: цель не пересматриваем, пока действие не закончится.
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

	-- Поводок: ушёл далеко от дома — бросаем всё и возвращаемся.
	if state ~= "Return" and not config.Stationary and distanceFromSpawn > config.LeashRange then
		enemy.target = nil
		table.clear(enemy.threat)
		enemy.state = "Return"
		return
	end

	if state == "Return" then
		moveTo(enemy, enemy.spawnCFrame.Position, t)
		if distanceFromSpawn <= RETURN_ARRIVE_DISTANCE then
			enemy.poise = 0
			enemy.humanoid.Health = enemy.humanoid.MaxHealth
			startPatrolWait(enemy, t)
		end
		return
	end

	-- Пересмотр цели (агро-таблица → текущая → ближайший).
	if t >= enemy.nextRetargetAt then
		enemy.nextRetargetAt = t + config.RetargetInterval
		enemy.target = selectTarget(enemy, t)
	end
	local targetRoot = validTargetRoot(enemy.target)

	if not targetRoot then
		enemy.target = nil
		if state == "Chase" then
			if config.Stationary or distanceFromSpawn <= RETURN_ARRIVE_DISTANCE then
				startPatrolWait(enemy, t)
			else
				enemy.state = "Return"
			end
			return
		end

		-- Idle ↔ Patrol вокруг точки спавна.
		if
			state == "Idle"
			and t >= enemy.stateUntil
			and config.PatrolRadius > 0
			and not config.Stationary
		then
			local angle = math.random() * math.pi * 2
			local radius = config.PatrolRadius * (0.4 + math.random() * 0.6)
			enemy.patrolPoint = enemy.spawnCFrame.Position
				+ Vector3.new(math.cos(angle), 0, math.sin(angle)) * radius
			enemy.state = "Patrol"
			enemy.stateUntil = t + PATROL_TIMEOUT
			enemy.nextMoveAt = 0
		elseif state == "Patrol" then
			moveTo(enemy, enemy.patrolPoint, t)
			local flat = Vector3.new(enemy.patrolPoint.X, root.Position.Y, enemy.patrolPoint.Z)
			if (flat - root.Position).Magnitude <= PATROL_ARRIVE_DISTANCE or t >= enemy.stateUntil then
				startPatrolWait(enemy, t)
			end
		end
		return
	end

	-- Chase → Telegraph.
	enemy.state = "Chase"
	local targetPosition = targetRoot.Position
	local distance = (targetPosition - root.Position).Magnitude

	if distance <= config.AttackRange * 0.85 and t >= enemy.nextAttackAt then
		startTelegraph(enemy, targetPosition)
	elseif not config.Stationary and distance > config.AttackRange * 0.6 then
		-- Каждый моб подходит к своей точке вокруг цели — группа окружает, а не слипается.
		local slot = Vector3.new(math.cos(enemy.slotAngle), 0, math.sin(enemy.slotAngle))
			* (config.AttackRange * 0.45)
		moveTo(enemy, targetPosition + slot, t)
	else
		stop(enemy)
		face(enemy, targetPosition)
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
				-- Ошибка одного моба не должна останавливать AI остальных.
				local ok, err = pcall(think, enemy, step)
				if not ok then
					warn(("[Башня] AI %s: %s"):format(enemy.model.Name, tostring(err)))
				end
			end
			-- Состояние AI видно клиентам (замах телеграфа, оглушение в анимациях).
			if enemy.model:GetAttribute(Remotes.CharacterAttributes.AIState) ~= enemy.state then
				enemy.model:SetAttribute(Remotes.CharacterAttributes.AIState, enemy.state)
			end
		end
	end)
end

return EnemyService
