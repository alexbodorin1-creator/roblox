--!nonstrict

-- Валюта игрока (Col). Источник правды — profile.Gold (сохраняется в DataStore через PlayerData).
-- Любое изменение баланса — только через этот сервис: он клампит значение,
-- обновляет атрибут Player.Money и шлёт клиенту MoneyChanged(баланс, дельта).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Economy = require(Shared:WaitForChild("Config"):WaitForChild("Economy"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local PlayerData = require(script.Parent.PlayerData)

local EconomyService = {}

local function remote(): RemoteEvent
	return Remotes.get(Remotes.Names.MoneyChanged)
end

local function publish(player: Player, balance: number, delta: number)
	player:SetAttribute(Economy.Attribute, balance)
	if player.Parent then
		remote():FireClient(player, balance, delta)
	end
end

function EconomyService.get(player: Player): number
	local profile = PlayerData.get(player)
	return profile and profile.Gold or 0
end

-- Начислить (amount > 0) или списать (amount < 0) без проверки достаточности.
-- Возвращает новый баланс или nil, если профиль не загружен.
function EconomyService.add(player: Player, amount: number, _reason: string?): number?
	local profile = PlayerData.get(player)
	if not profile or type(amount) ~= "number" or amount ~= amount then
		return nil
	end
	amount = math.floor(amount)
	local before = profile.Gold
	profile.Gold = math.clamp(before + amount, 0, Economy.MaxMoney)
	publish(player, profile.Gold, profile.Gold - before)
	PlayerData.saveSoon(player)
	return profile.Gold
end

-- Списать, только если хватает. Возвращает успех.
function EconomyService.trySpend(player: Player, amount: number, reason: string?): boolean
	if type(amount) ~= "number" or amount < 0 or EconomyService.get(player) < amount then
		return false
	end
	return EconomyService.add(player, -amount, reason) ~= nil
end

-- Отправить текущий баланс без изменения (вход в игру, респавн).
function EconomyService.sync(player: Player)
	local profile = PlayerData.get(player)
	if profile then
		publish(player, profile.Gold, 0)
	end
end

function EconomyService.init()
	local function onPlayer(player: Player)
		if PlayerData.waitFor(player, 15) then
			EconomyService.sync(player)
		end
	end
	Players.PlayerAdded:Connect(function(player)
		task.spawn(onPlayer, player)
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayer, player)
	end
end

return EconomyService
