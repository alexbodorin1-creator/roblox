--!strict

local Loot = require("../src/shared/Config/Loot")
local H = require("./helpers")

return function(): number
	local count = 0

	local function check(actual: any, expected: any, label: string)
		count += 1
		H.equal(actual, expected, label)
	end

	check(Loot.getTable("TrainingDummy") ~= nil, true, "таблица TrainingDummy")
	check(Loot.getTable("NoSuchEnemy"), nil, "неизвестный моб")
	check(Loot.SalvageShare > 0 and Loot.SalvageShare <= 1, true, "SalvageShare в 0..1")

	for enemyId, lootTable in Loot.Tables do
		count += 1
		H.truthy(type(enemyId) == "string", "ключ таблицы — строка")

		if lootTable.Xp then
			check(lootTable.Xp.Min >= 0, true, ("%s: Min XP >= 0"):format(enemyId))
			check(lootTable.Xp.Max >= lootTable.Xp.Min, true, ("%s: Max XP >= Min"):format(enemyId))
		end

		for _, drop in lootTable.Drops or {} do
			count += 1
			H.truthy(
				type(drop.ItemId) == "string" and drop.ItemId ~= "",
				("лут: ItemId у %s"):format(enemyId)
			)
			check(
				type(drop.Chance) == "number" and drop.Chance >= 0 and drop.Chance <= 1,
				true,
				("%s: Chance в 0..1"):format(drop.ItemId)
			)

			if drop.Min and drop.Max then
				check(drop.Max >= drop.Min, true, ("%s: Max >= Min"):format(drop.ItemId))
			end
		end
	end

	return count
end
