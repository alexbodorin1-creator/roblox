--!nonstrict

-- Каркас PvP: флаг на игроке, безопасные зоны и серверная проверка «можно ли бить».
--  * По умолчанию PvP выключен (Pvp.DefaultEnabled).
--  * Включение срабатывает через Pvp.EnableDelay секунд (атрибут PvPPending до этого).
--  * Переключать нельзя в бою: если игрок наносил/получал урон за Pvp.CombatLockDuration.
--  * Урон игрок → игрок только если у обоих PvP активен и оба вне SafeZone.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Pvp = require(Shared:WaitForChild("Config"):WaitForChild("Pvp"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local Attr = Pvp.Attributes
local Kind = Remotes.CombatEventKind

local PvpService = {}

local states: { [Player]: any } = {}
local attributeZones: { [BasePart]: boolean } = {}

local function now(): number
	return os.clock()
end

---------------------------------------------------------------------------
-- Безопасные зоны
---------------------------------------------------------------------------

local function isZonePart(instance: Instance): boolean
	return instance:IsA("BasePart") and instance:GetAttribute(Pvp.SafeZoneAttribute) == true
end

local function forEachZone(callback: (BasePart) -> boolean?)
	for _, part in CollectionService:GetTagged(Pvp.SafeZoneTag) do
		if part:IsA("BasePart") and part:IsDescendantOf(workspace) and callback(part) then
			return
		end
	end
	for part in attributeZones do
		if part:IsDescendantOf(workspace) and part:GetAttribute(Pvp.SafeZoneAttribute) == true then
			if callback(part) then
				return
			end
		end
	end
	local folder = workspace:FindFirstChild(Pvp.SafeZoneFolderName)
	if folder then
		for _, part in folder:GetDescendants() do
			if part:IsA("BasePart") and callback(part) then
				return
			end
		end
	end
end

-- Точка внутри (повёрнутого) бокса детали.
local function insidePart(part: BasePart, position: Vector3): boolean
	local p = part.CFrame:PointToObjectSpace(position)
	local half = part.Size / 2
	return math.abs(p.X) <= half.X and math.abs(p.Y) <= half.Y and math.abs(p.Z) <= half.Z
end

function PvpService.isPointSafe(position: Vector3): boolean
	local safe = false
	forEachZone(function(part)
		if insidePart(part, position) then
			safe = true
			return true
		end
		return false
	end)
	return safe
end

local function characterPosition(player: Player): Vector3?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return root and root.Position
end

function PvpService.isInSafeZone(player: Player): boolean
	local position = characterPosition(player)
	return position ~= nil and PvpService.isPointSafe(position)
end

---------------------------------------------------------------------------
-- Состояние PvP
---------------------------------------------------------------------------

local function getState(player: Player)
	local state = states[player]
	if not state then
		state = {
			enabled = Pvp.DefaultEnabled,
			activeAt = if Pvp.DefaultEnabled then 0 else math.huge,
			lastCombatAt = -math.huge,
			lastToggleAt = -math.huge,
		}
		states[player] = state
	end
	return state
end

function PvpService.isActive(player: Player): boolean
	local state = states[player]
	return state ~= nil and state.enabled and now() >= state.activeAt
end

-- Отметка «в бою» (урон нанесён или получен — от игрока или моба).
function PvpService.markCombat(player: Player?)
	if player then
		getState(player).lastCombatAt = now()
	end
end

function PvpService.isInCombat(player: Player): boolean
	return now() - getState(player).lastCombatAt < Pvp.CombatLockDuration
end

-- Главная проверка: может ли attacker нанести урон victim.
function PvpService.canDamage(attacker: Player, victim: Player): boolean
	if attacker == victim then
		return false
	end
	if not PvpService.isActive(attacker) or not PvpService.isActive(victim) then
		return false
	end
	return not PvpService.isInSafeZone(attacker) and not PvpService.isInSafeZone(victim)
end

local function publish(player: Player)
	local state = getState(player)
	local active = PvpService.isActive(player)
	player:SetAttribute(Attr.Enabled, active)
	player:SetAttribute(Attr.Pending, state.enabled and not active)
end

-- Запрос переключения. Возвращает (успех, причина отказа).
function PvpService.setEnabled(player: Player, enabled: boolean): (boolean, string?)
	local state = getState(player)
	local t = now()

	if state.enabled == enabled then
		return true, nil
	end
	if t - state.lastToggleAt < Pvp.ToggleCooldown then
		return false, "Cooldown"
	end
	if PvpService.isInCombat(player) then
		return false, "InCombat"
	end

	state.lastToggleAt = t
	state.enabled = enabled
	state.activeAt = if enabled then t + Pvp.EnableDelay else math.huge
	publish(player)
	return true, nil
end

local function onToggle(player: Player, enabled: any)
	if typeof(enabled) ~= "boolean" then
		return
	end
	local ok, reason = PvpService.setEnabled(player, enabled)
	local state = getState(player)
	Remotes.get(Remotes.Names.CombatEvent):FireClient(player, {
		kind = Kind.PvpChanged,
		enabled = state.enabled,
		pending = state.enabled and not PvpService.isActive(player),
		reason = if ok then nil else reason,
		duration = if ok and enabled then Pvp.EnableDelay else nil,
	})
end

function PvpService.init()
	-- Детали с атрибутом SafeZone (в т.ч. добавленные позже).
	for _, d in workspace:GetDescendants() do
		if isZonePart(d) then
			attributeZones[d] = true
		end
	end
	workspace.DescendantAdded:Connect(function(d)
		if isZonePart(d) then
			attributeZones[d] = true
		end
	end)
	workspace.DescendantRemoving:Connect(function(d)
		attributeZones[d] = nil
	end)

	local function onPlayer(player: Player)
		getState(player)
		publish(player)
		player:SetAttribute(Attr.InSafeZone, false)
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		states[player] = nil
	end)

	Remotes.get(Remotes.Names.PvpToggle).OnServerEvent:Connect(onToggle)

	-- Периодически: статус зоны и переход Pending → Enabled для HUD.
	local accumulator = 0
	RunService.Heartbeat:Connect(function(dt)
		accumulator += dt
		if accumulator < Pvp.ZoneCheckInterval then
			return
		end
		accumulator = 0
		for _, player in Players:GetPlayers() do
			local inZone = PvpService.isInSafeZone(player)
			if player:GetAttribute(Attr.InSafeZone) ~= inZone then
				player:SetAttribute(Attr.InSafeZone, inZone)
			end
			local active = PvpService.isActive(player)
			if player:GetAttribute(Attr.Enabled) ~= active then
				publish(player)
			end
		end
	end)
end

return PvpService
