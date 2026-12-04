--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Remotes = {}

Remotes.FolderName = "Remotes"

-- Сетевые контракты. Направление указано в комментарии.
Remotes.Names = {
	StatsChanged = "StatsChanged", -- S→C: снимок статов (MaxHealth/Defense/WalkSpeed)
	InventoryChanged = "InventoryChanged", -- S→C: список предметов

	-- Боевая система (Этап 1)
	AttackRequest = "AttackRequest", -- C→S: (aim: Vector3) запрос удара ЛКМ
	DashRequest = "DashRequest", -- C→S: (direction: Vector3) запрос рывка
	BlockState = "BlockState", -- C→S: (isBlocking: boolean) поднять/опустить блок
	SprintState = "SprintState", -- C→S: (isHeld: boolean) LeftShift зажат/отпущен
	PvpToggle = "PvpToggle", -- C→S: (enabled: boolean) включить/выключить PvP
	MoneyChanged = "MoneyChanged", -- S→C: (balance: number, delta: number) баланс Col
	ProgressChanged = "ProgressChanged", -- S→C: (state) уровень и опыт игрока
	LootDropped = "LootDropped", -- S→C: (payload) добыча за убийство моба
	CombatEvent = "CombatEvent", -- S→C: (event: Types.CombatEvent) события боя
	CombatStats = "CombatStats", -- S→C: (stats: Types.CombatStats) HP/Stamina/состояние

	-- Партия
	PartyChanged = "PartyChanged", -- S→C: (state) состав, лидер, бонусы, режим дележа
	PartyInvite = "PartyInvite", -- S→C: (payload) {inviterName, partySize} или {clear = true}
	PartyNotice = "PartyNotice", -- S→C: (payload) {ok, text} короткое уведомление
}

-- RemoteFunction (запрос → ответ).
Remotes.FunctionNames = {
	ShopRequest = "ShopRequest", -- C→S: (action: string, args: table?) → { ok, code, message, state }
	PartyRequest = "PartyRequest", -- C→S: (action: string, args: table?) → { ok, message? }
}

-- Реплицируемые атрибуты боевого состояния на модели персонажа (сервер пишет, все клиенты читают).
Remotes.CharacterAttributes = {
	Blocking = "Blocking",
	Sprinting = "Sprinting",
	Stunned = "Stunned",
	AIState = "AIState", -- у мобов: Idle/Chase/Telegraph/Recover/Staggered/Return/Dead
}

-- Типы событий в CombatEvent.kind.
Remotes.CombatEventKind = {
	Swing = "Swing", -- кто-то замахнулся (для VFX у всех клиентов)
	AttackRejected = "AttackRejected", -- сервер отклонил удар (рассинхрон комбо/стамины)
	Hit = "Hit", -- ваш удар попал по цели
	DashAccepted = "DashAccepted",
	DashPerformed = "DashPerformed", -- кто-то сделал рывок (всем, для анимации)
	ParryPerformed = "ParryPerformed", -- кто-то успешно парировал (всем, для анимации)
	DashRejected = "DashRejected",
	Damaged = "Damaged", -- вы получили урон
	Blocked = "Blocked", -- удар принят на блок
	Parried = "Parried", -- успешное парирование
	AttackParried = "AttackParried", -- ваш удар парировал другой игрок (вы оглушены)
	GuardBroken = "GuardBroken", -- блок пробит, оглушение
	Dodged = "Dodged", -- удар прошёл сквозь i-frames рывка
	TargetStaggered = "TargetStaggered", -- цель оглушена (парирование/стойка)
	TargetDied = "TargetDied",
	TargetContributors = "TargetContributors", -- топ урона по цели (остальным участникам боя)
	PvpChanged = "PvpChanged", -- ответ на переключатель: enabled/pending или reason отказа
}

-- Создать все ремоуты заранее (вызывать на сервере при старте),
-- чтобы клиентский WaitForChild не завис.
function Remotes.createAll()
	for _, name in Remotes.Names do
		Remotes.get(name)
	end
	for _, name in Remotes.FunctionNames do
		Remotes.getFunction(name)
	end
end

local function getFolder(): Folder
	if RunService:IsServer() then
		local existing = ReplicatedStorage:FindFirstChild(Remotes.FolderName)
		if existing and existing:IsA("Folder") then
			return existing
		end

		local folder = Instance.new("Folder")
		folder.Name = Remotes.FolderName
		folder.Parent = ReplicatedStorage
		return folder
	end

	return ReplicatedStorage:WaitForChild(Remotes.FolderName) :: Folder
end

function Remotes.get(name: string): RemoteEvent
	local folder = getFolder()

	if RunService:IsServer() then
		local existing = folder:FindFirstChild(name)
		if existing and existing:IsA("RemoteEvent") then
			return existing
		end

		local remote = Instance.new("RemoteEvent")
		remote.Name = name
		remote.Parent = folder
		return remote
	end

	return folder:WaitForChild(name) :: RemoteEvent
end

function Remotes.getFunction(name: string): RemoteFunction
	local folder = getFolder()

	if RunService:IsServer() then
		local existing = folder:FindFirstChild(name)
		if existing and existing:IsA("RemoteFunction") then
			return existing
		end

		local remote = Instance.new("RemoteFunction")
		remote.Name = name
		remote.Parent = folder
		return remote
	end

	return folder:WaitForChild(name) :: RemoteFunction
end

return Remotes
