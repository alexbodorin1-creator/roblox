--!strict

local PartyRewards = require("../src/server/PartyRewards")
local H = require("./helpers")

local function sumShares(shares: { [number]: number }): number
	local total = 0
	for _, value in shares do
		total += value
	end
	return total
end

local function totalItemValue(items: { any }, valueOf: (any) -> number): number
	local total = 0
	for _, item in items do
		total += valueOf(item)
	end
	return total
end

return function(): number
	local count = 0

	local function check(actual: any, expected: any, label: string)
		count += 1
		H.equal(actual, expected, label)
	end

	local three = {
		{ userId = 1 },
		{ userId = 2 },
		{ userId = 3 },
	}
	local equal = PartyRewards.split(100, "Equal", three)
	check(sumShares(equal), 100, "Equal: сумма долей")
	check(equal[1], 34, "Equal: остаток первому")
	check(equal[2], 33, "Equal: вторая доля")
	check(equal[3], 33, "Equal: треться доля")

	local damage = PartyRewards.split(100, "Damage", {
		{ userId = 1, damage = 60 },
		{ userId = 2, damage = 30 },
		{ userId = 3, damage = 10 },
	})
	check(damage[1], 60, "Damage: топ получает больше")
	check(damage[2], 30, "Damage: средняя доля")
	check(damage[3], 10, "Damage: малая доля")
	check(sumShares(damage), 100, "Damage: сумма долей")

	local zeroDamage = PartyRewards.split(100, "Damage", {
		{ userId = 1, damage = 90 },
		{ userId = 2, damage = 0 },
	})
	check(
		zeroDamage[1] > zeroDamage[2],
		true,
		"Damage: нулевой урон получает меньше"
	)
	check(sumShares(zeroDamage), 100, "Damage: нулевой урон, сумма долей")

	check(#PartyRewards.split(100, "Equal", {}) == 0, true, "Пустая партия")

	local items = {
		{ value = 10 },
		{ value = 20 },
		{ value = 30 },
		{ value = 40 },
	}
	local valueOf = function(item)
		return item.value
	end
	local splitItems = PartyRewards.splitItems(items, "Equal", {
		{ userId = 1 },
		{ userId = 2 },
	}, valueOf)
	check(totalItemValue(splitItems[1], valueOf), 50, "Items Equal: первая половина")
	check(totalItemValue(splitItems[2], valueOf), 50, "Items Equal: вторая половина")

	local oneItem = { { value = 100 } }
	local damageItems = PartyRewards.splitItems(oneItem, "Damage", {
		{ userId = 1, damage = 90 },
		{ userId = 2, damage = 10 },
	}, valueOf)
	check(#damageItems[1], 1, "Items Damage: дорогой предмет у топ-урона")
	check(#damageItems[2], 0, "Items Damage: второму пусто")

	local zeroItems = { {}, {}, {} }
	local zeroSplit = PartyRewards.splitItems(zeroItems, "Equal", {
		{ userId = 1 },
		{ userId = 2 },
	}, function()
		return 0
	end)
	check(#zeroSplit[1] + #zeroSplit[2], 3, "Items без цены: все раздали")
	check(#zeroSplit[1], 2, "Items без цены: по кругу первому")

	return count
end
