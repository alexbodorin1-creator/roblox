--!strict

-- Чистые формулы дележа награды с босса. Без Roblox API — тестируется в Lune.
-- Money/XP делятся одним и тем же алгоритмом; предметы — по их ценности,
-- чтобы «в общий котёл» никто не получил весь дорогой лут из-за порядка выдачи.

export type Member = {
	userId: number,
	damage: number?,
}

local PartyRewards = {}

local function normalizeMembers(members: { Member }): { Member }
	local list = {}
	for _, member in members do
		if type(member) == "table" and type(member.userId) == "number" then
			table.insert(list, member)
		end
	end
	return list
end

local function weightsFor(mode: string, members: { Member }): ({ number }, number)
	local weights = {}
	local total = 0

	for index, member in members do
		-- В режиме Damage вес — урон, но минимум 1: участник без урона
		-- всё равно получает небольшую долю общего котла.
		local weight = if mode == "Damage" then math.max(tonumber(member.damage) or 0, 1) else 1
		weights[index] = weight
		total += weight
	end

	return weights, total
end

function PartyRewards.isValidMode(mode: any): boolean
	return mode == "Equal" or mode == "Damage"
end

-- Делит целую сумму на доли. Остаток от деления раздаётся по дробным частям,
-- поэтому сумма долей всегда равна исходной сумме.
function PartyRewards.split(total: number, mode: string, members: { Member }): { [number]: number }
	local list = normalizeMembers(members)
	local amount = math.max(math.floor(tonumber(total) or 0), 0)
	if #list == 0 then
		return {}
	end

	local weights, weightSum = weightsFor(mode, list)
	local shares: { [number]: number } = {}
	local remainders = {}
	local assigned = 0

	for index, member in list do
		local exact = amount * weights[index] / weightSum
		local share = math.floor(exact)
		shares[member.userId] = (shares[member.userId] or 0) + share
		assigned += share
		table.insert(remainders, {
			userId = member.userId,
			fraction = exact - share,
			weight = weights[index],
		})
	end

	table.sort(remainders, function(a, b)
		if a.fraction == b.fraction then
			return a.weight > b.weight
		end
		return a.fraction > b.fraction
	end)

	for index = 1, amount - assigned do
		local remainder = remainders[((index - 1) % #remainders) + 1]
		shares[remainder.userId] = (shares[remainder.userId] or 0) + 1
	end

	return shares
end

-- Делит предметы по ценности. valueOf по умолчанию считает каждый предмет за 1.
-- Дорогие предметы раздаются первыми тому, у кого осталось больше «бюджета» доли.
function PartyRewards.splitItems(
	items: { any },
	mode: string,
	members: { Member },
	valueOf: ((any) -> number)?
): { [number]: { any } }
	local list = normalizeMembers(members)
	if #list == 0 or #items == 0 then
		return {}
	end

	local result: { [number]: { any } } = {}
	for _, member in list do
		result[member.userId] = {}
	end

	local values = {}
	local totalValue = 0
	for index, item in items do
		local value = if valueOf then valueOf(item) else 1
		value = math.max(tonumber(value) or 0, 0)
		values[index] = value
		totalValue += value
	end

	if totalValue <= 0 then
		for index, item in items do
			local member = list[((index - 1) % #list) + 1]
			table.insert(result[member.userId], item)
		end
		return result
	end

	local shares = PartyRewards.split(totalValue, mode, list)
	local remaining: { [number]: number } = {}
	for _, member in list do
		remaining[member.userId] = shares[member.userId] or 0
	end

	local order = {}
	for index = 1, #items do
		table.insert(order, index)
	end
	table.sort(order, function(a, b)
		if values[a] == values[b] then
			return a < b
		end
		return values[a] > values[b]
	end)

	for _, index in order do
		local item = items[index]
		local value = values[index]
		local bestMember = list[1]
		local bestRemaining = -math.huge

		for _, member in list do
			local left = remaining[member.userId] or 0
			if left > bestRemaining then
				bestRemaining = left
				bestMember = member
			end
		end

		table.insert(result[bestMember.userId], item)
		remaining[bestMember.userId] = (remaining[bestMember.userId] or 0) - value
	end

	return result
end

return PartyRewards
