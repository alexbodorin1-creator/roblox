--!nonstrict

-- Опыт и уровни. Источник правды — profile.Xp (накопленная сумма, сохраняется в DataStore).
-- Уровень вычисляется из неё, поэтому отдельное поле уровня не хранится и не может разъехаться.
-- Клиенту уходят атрибуты Player.Level / Xp / XpNext и событие ProgressChanged.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Progress = require(Shared:WaitForChild("Config"):WaitForChild("Progression"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local PlayerData = require(script.Parent.PlayerData)
local StatsService = require(script.Parent.StatsService)

local ProgressService = {}

local progressChanged = Remotes.get(Remotes.Names.ProgressChanged)

local function snapshot(profile)
	local level, xpInto = Progress.levelForXp(profile.Xp or 0)
	local xpNext = Progress.xpForNext(level)

	return {
		level = level,
		xp = xpInto,
		xpNext = xpNext,
		maxLevel = level >= Progress.MaxLevel,
		sp = profile.Sp or 0,
		cp = profile.Cp or 0,
	}
end

local function publish(player: Player, state)
	player:SetAttribute(Progress.LevelAttribute, state.level)
	player:SetAttribute(Progress.XpAttribute, state.xp)
	player:SetAttribute(Progress.XpNextAttribute, state.xpNext)
	player:SetAttribute(Progress.SpAttribute, state.sp)
	player:SetAttribute(Progress.CpAttribute, state.cp)

	if player.Parent then
		progressChanged:FireClient(player, state)
	end
end

function ProgressService.get(player: Player)
	local profile = PlayerData.get(player)
	if not profile then
		return nil
	end

	return snapshot(profile)
end

function ProgressService.sync(player: Player)
	local profile = PlayerData.get(player)
	if not profile then
		return
	end

	publish(player, snapshot(profile))
end

-- Начислить опыт. Возвращает снимок с leveledUp/gained или nil, если профиль не готов.
function ProgressService.addXp(player: Player, amount: number)
	local profile = PlayerData.get(player)
	if not profile then
		return nil
	end

	if type(amount) ~= "number" or amount ~= amount or amount <= 0 then
		return nil
	end

	local gained = math.floor(amount)
	local beforeLevel = Progress.levelForXp(profile.Xp or 0)
	profile.Xp = math.min((profile.Xp or 0) + gained, Progress.MaxTotalXp)

	local state = snapshot(profile)
	state.gained = gained
	state.leveledUp = state.level > beforeLevel

	-- За каждый новый уровень — по 1 SP (skill point) и 1 CP (characteristic point).
	local levelsGained = state.level - beforeLevel
	if levelsGained > 0 then
		profile.Sp = (profile.Sp or 0) + levelsGained
		profile.Cp = (profile.Cp or 0) + levelsGained
		state.sp = profile.Sp
		state.cp = profile.Cp
		state.pointsGained = levelsGained
	end

	publish(player, state)

	if state.leveledUp then
		StatsService.recalculate(player)
	end
	PlayerData.saveSoon(player)

	return state
end

function ProgressService.init()
	local function setup(player: Player)
		local profile = PlayerData.waitFor(player, 10)
		if profile then
			ProgressService.sync(player)
		end
	end

	Players.PlayerAdded:Connect(function(player)
		task.spawn(setup, player)
	end)

	for _, player in Players:GetPlayers() do
		task.spawn(setup, player)
	end
end

return ProgressService
