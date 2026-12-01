--!strict

local Game = require(script.Parent.Game)

local Stats = {}

Stats.Order = { "MaxHealth", "Defense", "WalkSpeed" }

Stats.Base = {
	MaxHealth = Game.BaseMaxHealth,
	Defense = Game.BaseDefense,
	WalkSpeed = Game.BaseWalkSpeed,
}

local bounds: { [string]: { Min: number, Max: number } } = {
	MaxHealth = { Min = 1, Max = math.huge },
	Defense = { Min = 0, Max = math.huge },
	WalkSpeed = Game.WalkSpeedBounds,
}

function Stats.isStat(statName: string): boolean
	return Stats.Base[statName] ~= nil
end

function Stats.compute(modifiers: { { [string]: number } }): { [string]: number }
	local result = table.clone(Stats.Base)

	for _, itemModifiers in modifiers do
		for statName, value in itemModifiers do
			if Stats.isStat(statName) then
				result[statName] += value
			end
		end
	end

	for statName, limit in bounds do
		result[statName] = math.clamp(result[statName], limit.Min, limit.Max)
	end

	return result
end

return Stats
