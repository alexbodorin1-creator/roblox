--!nonstrict

-- Партия до 4 игроков.
--  * приглашение ближайшего игрока (сервер сам проверяет дистанцию и занятость);
--  * лидер выбирает режим дележа награды с босса: поровну или по урону;
--  * бонус к деньгам/опыту обычных мобов растёт с каждым участником сверх лидера;
--  * награда за обычных мобов не делится — каждый получает своё, как раньше.

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Party = require(Config:WaitForChild("Party"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local PartyRewards = require(script.Parent.PartyRewards)

local PartyService = {}

local changedEvent = Remotes.get(Remotes.Names.PartyChanged)
local inviteEvent = Remotes.get(Remotes.Names.PartyInvite)
local noticeEvent = Remotes.get(Remotes.Names.PartyNotice)
local requestFunction = Remotes.getFunction(Remotes.FunctionNames.PartyRequest)

local partiesById: { [string]: any } = {}
local memberParty: { [Player]: any } = {}
local invites: { [Player]: any } = {}
local lastInviteAt: { [Player]: number } = {}
local lastRequestAt: { [Player]: number } = {}

local function now(): number
	return os.clock()
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart")
end

local function sendNotice(player: Player, text: string, ok: boolean?)
	if player.Parent then
		noticeEvent:FireClient(player, { ok = ok ~= false, text = text })
	end
end

local function memberRows(party)
	local rows = {}
	for _, member in party.members do
		local character = member.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		table.insert(rows, {
			userId = member.UserId,
			name = member.DisplayName,
			lookupName = member.Name,
			health = if humanoid then humanoid.Health else nil,
			maxHealth = if humanoid then humanoid.MaxHealth else nil,
		})
	end
	return rows
end

local function bonusMultipliers(party): (number, number)
	local extra = if party then math.max(#party.members - 1, 0) else 0
	return 1 + Party.MoneyBonusPerMember * extra, 1 + Party.XpBonusPerMember * extra
end

local function stateFor(player: Player)
	local party = memberParty[player]
	if not party then
		return {
			inParty = false,
			size = 0,
			members = {},
			moneyBonus = 1,
			xpBonus = 1,
			bonusMembers = 0,
		}
	end

	local moneyBonus, xpBonus = bonusMultipliers(party)
	return {
		inParty = true,
		leaderUserId = party.leader.UserId,
		size = #party.members,
		members = memberRows(party),
		bossSplitMode = party.bossSplitMode,
		moneyBonus = moneyBonus,
		xpBonus = xpBonus,
		bonusMembers = math.max(#party.members - 1, 0),
	}
end

local function sendState(player: Player)
	if player.Parent then
		changedEvent:FireClient(player, stateFor(player))
	end
end

local function broadcast(party)
	for _, member in party.members do
		sendState(member)
	end
end

local function destroyParty(party)
	partiesById[party.id] = nil

	for _, member in party.members do
		if memberParty[member] == party then
			memberParty[member] = nil
		end
		sendState(member)
	end

	for target, invite in invites do
		if invite.party == party then
			invites[target] = nil
			if target.Parent then
				inviteEvent:FireClient(target, { clear = true })
			end
		end
	end

	party.members = {}
end

local function createParty(leader: Player)
	local party = {
		id = HttpService:GenerateGUID(false),
		leader = leader,
		members = { leader },
		bossSplitMode = Party.DefaultBossSplit,
	}

	partiesById[party.id] = party
	memberParty[leader] = party
	return party
end

local function removeMember(party, target: Player)
	local index = table.find(party.members, target)
	if not index then
		return false
	end

	table.remove(party.members, index)
	if memberParty[target] == party then
		memberParty[target] = nil
	end

	if #party.members == 0 then
		destroyParty(party)
	else
		if party.leader == target then
			party.leader = party.members[1]
		end
		broadcast(party)
	end

	sendState(target)
	return true
end

local function findNearestInviteTarget(player: Player): Player?
	local root = rootOf(player)
	if not root then
		return nil
	end

	local best: Player? = nil
	local bestDistance = Party.InviteDistance

	for _, other in Players:GetPlayers() do
		local otherParty = memberParty[other]
		-- Свободен или сидит в соло-партии: такую партию распустим при принятии.
		if other ~= player and (otherParty == nil or #otherParty.members <= 1) then
			local otherRoot = rootOf(other)
			if otherRoot then
				local distance = (otherRoot.Position - root.Position).Magnitude
				if distance <= bestDistance then
					best = other
					bestDistance = distance
				end
			end
		end
	end

	return best
end

local function inviteNearest(player: Player)
	local currentParty = memberParty[player]
	if currentParty and #currentParty.members >= Party.MaxSize then
		sendNotice(player, "Партия уже заполнена (4 игрока).", false)
		return false, "Партия заполнена"
	end

	if now() - (lastInviteAt[player] or -math.huge) < Party.InviteCooldown then
		sendNotice(
			player,
			"Подождите пару секунд перед следующим приглашением.",
			false
		)
		return false, "Слишком часто"
	end

	local target = findNearestInviteTarget(player)
	if not target then
		sendNotice(
			player,
			"Рядом нет свободного игрока для приглашения.",
			false
		)
		return false, "Нет цели"
	end

	local party = currentParty
	if not party then
		party = createParty(player)
	end

	if #party.members >= Party.MaxSize then
		sendNotice(player, "Партия уже заполнена (4 игрока).", false)
		return false, "Партия заполнена"
	end

	lastInviteAt[player] = now()
	invites[target] = {
		party = party,
		inviter = player,
		expiresAt = os.time() + Party.InviteLifetime,
	}

	if target.Parent then
		inviteEvent:FireClient(target, {
			inviterName = player.DisplayName,
			partySize = #party.members,
			expiresAt = os.time() + Party.InviteLifetime,
		})
	end
	sendNotice(player, ("Приглашение отправлено: %s"):format(target.DisplayName), true)

	return true, nil
end

local function acceptInvite(player: Player)
	local invite = invites[player]
	invites[player] = nil
	if player.Parent then
		inviteEvent:FireClient(player, { clear = true })
	end

	if not invite then
		sendNotice(player, "Приглашение уже неактуально.", false)
		return false, "Нет приглашения"
	end
	if os.time() > invite.expiresAt or partiesById[invite.party.id] ~= invite.party then
		sendNotice(player, "Приглашение истекло.", false)
		return false, "Истекло"
	end
	local oldParty = memberParty[player]
	if oldParty then
		-- Соло-партию из одного распускаем: она нужна была только для приглашения.
		if #oldParty.members > 1 then
			sendNotice(player, "Вы уже состоите в партии.", false)
			return false, "Уже в партии"
		end
		removeMember(oldParty, player)
	end

	local party = invite.party
	if #party.members >= Party.MaxSize then
		sendNotice(player, "Партия уже заполнена.", false)
		return false, "Партия заполнена"
	end

	table.insert(party.members, player)
	memberParty[player] = party
	broadcast(party)
	sendState(player)
	sendNotice(player, "Вы вступили в партию.", true)
	if party.leader ~= player then
		sendNotice(party.leader, ("%s вступил в партию."):format(player.DisplayName), true)
	end

	return true, nil
end

local function declineInvite(player: Player)
	invites[player] = nil
	if player.Parent then
		inviteEvent:FireClient(player, { clear = true })
	end
	sendNotice(player, "Приглашение отклонено.", true)
	return true, nil
end

local function leaveParty(player: Player)
	local party = memberParty[player]
	if not party then
		sendNotice(player, "Вы не в партии.", false)
		return false, "Не в партии"
	end

	invites[player] = nil
	removeMember(party, player)
	sendNotice(player, "Вы вышли из партии.", true)
	return true, nil
end

local function kickMember(player: Player, args)
	local party = memberParty[player]
	if not party or party.leader ~= player then
		sendNotice(player, "Исключать может только лидер.", false)
		return false, "Не лидер"
	end

	local userId = args and args.userId
	if type(userId) ~= "number" then
		return false, "BadRequest"
	end

	for _, member in party.members do
		if member.UserId == userId then
			if member == player then
				return false, "Нельзя исключить себя"
			end

			removeMember(party, member)
			sendNotice(member, "Вас исключили из партии.", false)
			sendNotice(player, ("Игрок %s исключён."):format(member.DisplayName), true)
			return true, nil
		end
	end

	return false, "Игрок не найден"
end

local function setBossSplit(player: Player, args)
	local party = memberParty[player]
	if not party or party.leader ~= player then
		sendNotice(player, "Режим дележа меняет только лидер.", false)
		return false, "Не лидер"
	end

	local mode = args and args.mode
	if not PartyRewards.isValidMode(mode) then
		return false, "BadRequest"
	end

	party.bossSplitMode = mode
	broadcast(party)
	sendNotice(player, ("Дележ с босса: %s"):format(Party.BossSplitNames[mode] or mode), true)
	return true, nil
end

local function inviteInfo(player: Player)
	local invite = invites[player]
	if not invite then
		return nil
	end
	if os.time() > invite.expiresAt or partiesById[invite.party.id] ~= invite.party then
		invites[player] = nil
		return nil
	end
	return {
		inviterName = invite.inviter.DisplayName,
		partySize = #invite.party.members,
		expiresAt = invite.expiresAt,
	}
end

local function onInvoke(player: Player, action: any, args: any)
	if type(action) ~= "string" then
		return { ok = false, message = "BadRequest" }
	end

	if action == "GetState" then
		return { ok = true, state = stateFor(player), invite = inviteInfo(player) }
	end

	if args ~= nil and type(args) ~= "table" then
		return { ok = false, message = "BadRequest" }
	end

	local requestTime = now()
	if requestTime - (lastRequestAt[player] or -math.huge) < 0.15 then
		return { ok = false, message = "Слишком часто" }
	end
	lastRequestAt[player] = requestTime

	local handlers = {
		InviteNearest = function()
			return inviteNearest(player)
		end,
		Accept = function()
			return acceptInvite(player)
		end,
		Decline = function()
			return declineInvite(player)
		end,
		Leave = function()
			return leaveParty(player)
		end,
		Kick = function()
			return kickMember(player, args or {})
		end,
		SetBossSplit = function()
			return setBossSplit(player, args or {})
		end,
	}

	local handler = handlers[action]
	if not handler then
		return { ok = false, message = "BadRequest" }
	end

	local success, ok, message = pcall(handler)
	if not success then
		warn("[Партия] ошибка " .. action .. ": " .. tostring(ok))
		return { ok = false, message = "Ошибка партии" }
	end

	return { ok = ok == true, message = message, state = stateFor(player) }
end

function PartyService.getParty(player: Player)
	return memberParty[player]
end

-- Множители награды за обычного моба: (деньги, опыт). Вне партии — 1, 1.
function PartyService.getKillMultipliers(player: Player): (number, number)
	local party = memberParty[player]
	if not party or #party.members < 2 then
		return 1, 1
	end
	return bonusMultipliers(party)
end

function PartyService.getBossSplitMode(player: Player): string?
	local party = memberParty[player]
	return party and party.bossSplitMode or nil
end

-- Готовый дележ награды с босса для будущего BossService.
-- totalMoney/totalXp — общий котёл; items — выпавшие предметы.
-- Возвращает доли по userId: { money, xp, items } или nil, если игрок не в партии.
function PartyService.splitBossReward(
	player: Player,
	totalMoney: number,
	totalXp: number,
	items: { any },
	contributions: { [number]: number },
	valueOf: ((any) -> number)?
)
	local party = memberParty[player]
	if not party then
		return nil
	end

	contributions = contributions or {}
	items = items or {}

	local members = {}
	for _, member in party.members do
		table.insert(members, {
			userId = member.UserId,
			damage = contributions[member.UserId] or 0,
		})
	end

	local moneyBonus, xpBonus = bonusMultipliers(party)
	local money = PartyRewards.split(totalMoney * moneyBonus, party.bossSplitMode, members)
	local xp = PartyRewards.split(totalXp * xpBonus, party.bossSplitMode, members)
	local sharedItems = PartyRewards.splitItems(items, party.bossSplitMode, members, valueOf)

	return {
		money = money,
		xp = xp,
		items = sharedItems,
		mode = party.bossSplitMode,
	}
end

function PartyService.init()
	requestFunction.OnServerInvoke = onInvoke

	Players.PlayerRemoving:Connect(function(player)
		local party = memberParty[player]
		if party then
			removeMember(party, player)
		end

		invites[player] = nil
		lastInviteAt[player] = nil
		lastRequestAt[player] = nil
	end)
end

return PartyService
