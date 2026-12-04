--!nonstrict

-- Магазин (серверная часть). Клиент вызывает RemoteFunction ShopRequest(action, args):
--   GetState                          → снимок: баланс, оружие, сумка, артефакты
--   Buy            { itemId, qty? }   → покупка (только рядом с ларьком)
--   EquipWeapon    { weaponId }       → взять в руки купленный меч
--   ToggleArtifact { artifactId }     → надеть/снять купленный артефакт
--   UseItem        { itemId }         → выпить зелье / отвар из сумки
-- Цена, эффект и выдача считаются только здесь по Config/Shop; клиенту не доверяем ничего, кроме Id.
-- Ответ: { ok: boolean, code: string, message: string, state: table? }

local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Shop = require(Config:WaitForChild("Shop"))
local Weapons = require(Config:WaitForChild("Weapons"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local PlayerData = require(script.Parent.PlayerData)
local EconomyService = require(script.Parent.EconomyService)
local InventoryService = require(script.Parent.InventoryService)
local SessionService = require(script.Parent.SessionService)
local CombatService = require(script.Parent.CombatService)

local ShopService = {}

local Msg = Shop.Messages

local lastRequestAt: { [Player]: number } = {}
local lastUseAt: { [Player]: number } = {}

local function now(): number
	return os.clock()
end

---------------------------------------------------------------------------
-- Помощники
---------------------------------------------------------------------------

local function rootOf(player: Player): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart")
end

local function humanoidOf(player: Player): Humanoid?
	local character = player.Character
	return character and character:FindFirstChildOfClass("Humanoid")
end

function ShopService.isNearShop(player: Player): boolean
	local root = rootOf(player)
	if not root then
		return false
	end
	for _, anchor in CollectionService:GetTagged(Shop.StallTag) do
		if anchor:IsA("BasePart") and anchor:IsDescendantOf(workspace) then
			if (anchor.Position - root.Position).Magnitude <= Shop.MaxDistance then
				return true
			end
		end
	end
	return false
end

local function ownsWeapon(profile, weaponId: string): boolean
	return table.find(profile.OwnedWeapons, weaponId) ~= nil
end

local function findArtifact(profile, artifactId: string)
	for _, item in profile.Inventory do
		if item.itemId == artifactId then
			return item
		end
	end
	return nil
end

local function buildState(profile)
	local artifacts = {}
	for _, item in profile.Inventory do
		artifacts[item.itemId] = { equipped = item.equipped == true }
	end
	return {
		balance = profile.Gold,
		ownedWeapons = table.clone(profile.OwnedWeapons),
		equippedWeapon = profile.EquippedWeapon,
		stacks = table.clone(profile.Stacks),
		artifacts = artifacts,
	}
end

local function reply(profile, ok: boolean, code: string, message: string)
	return {
		ok = ok,
		code = code,
		message = message,
		state = if profile then buildState(profile) else nil,
	}
end

-- Короткая вспышка частиц на персонаже (видна всем).
local function burst(player: Player, color: Color3)
	local root = rootOf(player)
	if not root then
		return
	end
	local attachment = Instance.new("Attachment")
	attachment.Name = "ShopFx"
	attachment.Parent = root
	local emitter = Instance.new("ParticleEmitter")
	emitter.Rate = 0
	emitter.Lifetime = NumberRange.new(0.5, 0.9)
	emitter.Speed = NumberRange.new(3, 6)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Acceleration = Vector3.new(0, 6, 0)
	emitter.Size = NumberSequence.new(0.35, 0)
	emitter.LightEmission = 1
	emitter.Color = ColorSequence.new(color)
	emitter.Parent = attachment
	emitter:Emit(24)
	Debris:AddItem(attachment, 1.5)
end

---------------------------------------------------------------------------
-- Действия
---------------------------------------------------------------------------

local actions = {}

function actions.GetState(_player, profile)
	return reply(profile, true, "Ok", Msg.Ok)
end

function actions.Buy(player, profile, args)
	local item = Shop.get(args.itemId)
	if not item then
		return reply(profile, false, "Unknown", Msg.Unknown)
	end
	if not ShopService.isNearShop(player) then
		return reply(profile, false, "TooFar", Msg.TooFar)
	end

	local name = Shop.displayName(item)
	local qty = 1
	if Shop.isStackable(item) then
		qty = args.qty
		if type(qty) ~= "number" or qty ~= qty or qty % 1 ~= 0 or qty < 1 or qty > Shop.MaxBulk then
			return reply(profile, false, "BadRequest", Msg.BadRequest)
		end
		local have = profile.Stacks[item.Id] or 0
		local limit = Shop.maxStack(item)
		if have + qty > limit then
			return reply(profile, false, "StackFull", Msg.StackFull:format(limit))
		end
	elseif item.Kind == "Weapon" then
		if not Weapons.exists(item.WeaponId) then
			return reply(profile, false, "Unknown", Msg.Unknown)
		end
		if ownsWeapon(profile, item.WeaponId) then
			return reply(profile, false, "Owned", Msg.Owned)
		end
	elseif item.Kind == "Artifact" then
		if findArtifact(profile, item.ArtifactId) then
			return reply(profile, false, "Owned", Msg.Owned)
		end
	end

	local price = item.Price * qty
	if not EconomyService.trySpend(player, price, "shop:" .. item.Id) then
		return reply(profile, false, "NotEnough", Msg.NotEnough:format(price))
	end

	-- Выдача. Без yield между проверками и списанием — двойная покупка невозможна.
	if Shop.isStackable(item) then
		profile.Stacks[item.Id] = (profile.Stacks[item.Id] or 0) + qty
		local label = if qty > 1 then ("%s ×%d"):format(name, qty) else name
		return reply(profile, true, "Bought", Msg.Bought:format(label))
	elseif item.Kind == "Weapon" then
		table.insert(profile.OwnedWeapons, item.WeaponId)
		CombatService.setWeapon(player, item.WeaponId)
		burst(player, Color3.fromRGB(255, 214, 140))
		return reply(profile, true, "Bought", Msg.BoughtEquipped:format(name))
	elseif item.Kind == "Artifact" then
		if not InventoryService.add(player, item.ArtifactId, true) then
			EconomyService.add(player, price, "shop:refund")
			return reply(profile, false, "Failed", Msg.Failed)
		end
		burst(player, Color3.fromRGB(150, 220, 255))
		return reply(profile, true, "Bought", Msg.Bought:format(name))
	end

	EconomyService.add(player, price, "shop:refund")
	return reply(profile, false, "Failed", Msg.Failed)
end

function actions.EquipWeapon(player, profile, args)
	local weaponId = args.weaponId
	if not Weapons.exists(weaponId) then
		return reply(profile, false, "BadRequest", Msg.BadRequest)
	end
	if not ownsWeapon(profile, weaponId) then
		return reply(profile, false, "NotOwned", Msg.NotOwned)
	end
	if profile.EquippedWeapon ~= weaponId then
		CombatService.setWeapon(player, weaponId)
	end
	return reply(profile, true, "Equipped", Msg.Equipped:format(Weapons.get(weaponId).DisplayName))
end

function actions.ToggleArtifact(player, profile, args)
	local artifactId = args.artifactId
	local item = type(artifactId) == "string" and findArtifact(profile, artifactId)
	if not item then
		return reply(profile, false, "NotOwned", Msg.NotOwned)
	end
	local equip = not item.equipped
	InventoryService.setEquipped(player, item.uid, equip)
	local shopItem = Shop.forArtifact(artifactId)
	local name = if shopItem then Shop.displayName(shopItem) else artifactId
	return reply(profile, true, "Equipped", (if equip then Msg.ArtifactOn else Msg.ArtifactOff):format(name))
end

function actions.UseItem(player, profile, args)
	local item = Shop.get(args.itemId)
	if not item or item.Kind ~= "Consumable" or not item.Effect then
		return reply(profile, false, "BadRequest", Msg.BadRequest)
	end
	if (profile.Stacks[item.Id] or 0) <= 0 then
		return reply(profile, false, "NotOwned", Msg.NotOwned)
	end

	local session = SessionService.get(player)
	local humanoid = humanoidOf(player)
	if not session or not humanoid or humanoid.Health <= 0 then
		return reply(profile, false, "Dead", Msg.Dead)
	end

	local wait = (lastUseAt[player] or -math.huge) + Shop.UseCooldown - now()
	if wait > 0 then
		return reply(profile, false, "Cooldown", Msg.Cooldown:format(wait))
	end

	local effect = item.Effect
	local heals = (effect.Heal or 0) > 0 and humanoid.Health < humanoid.MaxHealth
	local restores = (effect.Stamina or 0) > 0 and session.stamina < session.maxStamina
	if not heals and not restores then
		return reply(profile, false, "NotNeeded", Msg.NotNeeded)
	end

	lastUseAt[player] = now()
	local left = profile.Stacks[item.Id] - 1
	profile.Stacks[item.Id] = if left > 0 then left else nil

	if heals then
		humanoid.Health = math.min(humanoid.Health + effect.Heal, humanoid.MaxHealth)
		burst(player, Color3.fromRGB(120, 235, 140))
	end
	if restores then
		SessionService.restoreStamina(session, effect.Stamina)
		burst(player, Color3.fromRGB(110, 210, 255))
	end
	SessionService.sync(session)

	return reply(profile, true, "Used", Msg.Used:format(Shop.displayName(item)))
end

---------------------------------------------------------------------------
-- Вход
---------------------------------------------------------------------------

local function onInvoke(player: Player, action: any, args: any)
	local profile = PlayerData.get(player)
	if not profile then
		return reply(nil, false, "NoProfile", Msg.NoProfile)
	end

	local t = now()
	if action ~= "GetState" then
		if t - (lastRequestAt[player] or -math.huge) < Shop.RequestInterval then
			return reply(profile, false, "TooFast", Msg.TooFast)
		end
		lastRequestAt[player] = t
	end

	local handler = type(action) == "string" and actions[action]
	if not handler then
		return reply(profile, false, "BadRequest", Msg.BadRequest)
	end
	if args ~= nil and type(args) ~= "table" then
		return reply(profile, false, "BadRequest", Msg.BadRequest)
	end

	local ok, result = pcall(handler, player, profile, args or {})
	if not ok then
		warn("[Магазин] ошибка " .. tostring(action) .. ": " .. tostring(result))
		return reply(profile, false, "Failed", Msg.BadRequest)
	end
	if result and result.ok and action ~= "GetState" then
		PlayerData.saveSoon(player)
	end
	return result
end

-- Подсказка «Торговать» на каждом якоре ларька (создаётся сервером — реплицируется всем).
local function setupAnchor(anchor: Instance)
	if not anchor:IsA("BasePart") or anchor:FindFirstChild(Shop.PromptName) then
		return
	end
	local shopId = anchor:GetAttribute(Shop.ShopIdAttribute) or "TownMerchant"
	local stall = Shop.Stalls[shopId] or Shop.Stalls.TownMerchant

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = Shop.PromptName
	prompt.ActionText = Shop.PromptAction
	prompt.ObjectText = stall.Title
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = Shop.PromptDistance
	prompt.RequiresLineOfSight = false
	prompt:SetAttribute(Shop.ShopIdAttribute, shopId)
	prompt.Parent = anchor
end

-- NPC-торговец: стандартная idle-анимация + голова плавно поворачивается к ближайшему игроку.
local function setupMerchant(model: Instance)
	if not model:IsA("Model") or model:GetAttribute("MerchantReady") then
		return
	end
	model:SetAttribute("MerchantReady", true)
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end
	local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator")
	animator.Parent = humanoid
	local id = model:GetAttribute("IdleAnimation")
	if type(id) == "string" and id ~= "" then
		local ok, err = pcall(function()
			local anim = Instance.new("Animation")
			anim.AnimationId = id
			local track = animator:LoadAnimation(anim)
			track.Looped = true
			track.Priority = Enum.AnimationPriority.Idle
			track:Play(0.3)
		end)
		if not ok then
			warn("[Магазин] idle торговца не запущен: " .. tostring(err))
		end
	end

	local head = model:FindFirstChild("Head")
	local neck = head and head:FindFirstChild("Neck")
	if not neck or not neck:IsA("Motor6D") then
		return
	end
	local baseC0 = neck.C0
	local info = TweenInfo.new(0.45, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
	task.spawn(function()
		while model.Parent do
			local target = baseC0
			local best = Shop.MerchantLookDistance
			for _, player in Players:GetPlayers() do
				local root = rootOf(player)
				local d = root and (root.Position - head.Position).Magnitude
				if d and d < best then
					best = d
					-- угол на игрока в системе торса: только рысканье ±60° и лёгкий наклон
					local torso = neck.Part0 :: BasePart
					local rel = torso.CFrame:PointToObjectSpace(root.Position + Vector3.new(0, 1.5, 0))
					local yaw = math.clamp(math.atan2(-rel.X, -rel.Z), -math.rad(60), math.rad(60))
					local pitch = math.clamp(
						math.atan2(rel.Y - baseC0.Y, Vector2.new(rel.X, rel.Z).Magnitude),
						-0.3,
						0.3
					)
					target = baseC0 * CFrame.Angles(pitch, yaw, 0)
				end
			end
			TweenService:Create(neck, info, { C0 = target }):Play()
			task.wait(0.4)
		end
	end)
end

function ShopService.init()
	Remotes.getFunction(Remotes.FunctionNames.ShopRequest).OnServerInvoke = onInvoke

	for _, anchor in CollectionService:GetTagged(Shop.StallTag) do
		setupAnchor(anchor)
	end
	CollectionService:GetInstanceAddedSignal(Shop.StallTag):Connect(setupAnchor)
	for _, merchant in CollectionService:GetTagged(Shop.MerchantTag) do
		setupMerchant(merchant)
	end
	CollectionService:GetInstanceAddedSignal(Shop.MerchantTag):Connect(setupMerchant)

	Players.PlayerRemoving:Connect(function(player)
		lastRequestAt[player] = nil
		lastUseAt[player] = nil
	end)
end

return ShopService
