--!strict

local Progression = require("../src/shared/Config/Progression")
local H = require("./helpers")

return function(): number
	local count = 0

	local function check(actual: any, expected: any, label: string)
		count += 1
		H.equal(actual, expected, label)
	end

	check(Progression.MaxLevel, 20, "MaxLevel")
	check(Progression.xpForNext(1), 80, "xpForNext(1)")
	check(Progression.xpForNext(2), 130, "xpForNext(2)")
	check(Progression.xpForNext(20), 0, "xpForNext(20)")

	local level, into = Progression.levelForXp(0)
	check(level, 1, "levelForXp(0) level")
	check(into, 0, "levelForXp(0) into")

	level, into = Progression.levelForXp(79)
	check(level, 1, "levelForXp(79) level")
	check(into, 79, "levelForXp(79) into")

	level, into = Progression.levelForXp(80)
	check(level, 2, "levelForXp(80) level")
	check(into, 0, "levelForXp(80) into")

	level, into = Progression.levelForXp(Progression.MaxTotalXp)
	check(level, Progression.MaxLevel, "levelForXp(MaxTotalXp) level")
	check(into, 0, "levelForXp(MaxTotalXp) into")

	level = Progression.levelForXp(Progression.MaxTotalXp + 1000)
	check(level, Progression.MaxLevel, "levelForXp(over max)")

	check(Progression.MaxTotalXp > 0, true, "MaxTotalXp > 0")

	return count
end
