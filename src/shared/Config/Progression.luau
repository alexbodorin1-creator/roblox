--!strict

-- Опыт и уровни. Опыт хранится в профиле одной накопленной суммой (PlayerData: Xp),
-- уровень всегда вычисляется из неё — рассинхрона между полями нет.

local Progression = {}

Progression.MaxLevel = 20
Progression.HealthPerLevel = 5 -- +HP к максимуму за каждый уровень после первого

Progression.BaseXpForLevel = 80 -- сколько XP нужно с 1-го уровня на 2-й
Progression.XpGrowthPerLevel = 50 -- насколько растёт требование с каждым уровнем

Progression.LevelAttribute = "Level"
Progression.XpAttribute = "Xp"
Progression.XpNextAttribute = "XpNext"
Progression.SpAttribute = "Sp"
Progression.CpAttribute = "Cp"

function Progression.xpForNext(level: number): number
	if level >= Progression.MaxLevel then
		return 0
	end

	return Progression.BaseXpForLevel + Progression.XpGrowthPerLevel * (level - 1)
end

-- Возвращает уровень и сколько XP уже накоплено внутри этого уровня.
function Progression.levelForXp(totalXp: number): (number, number)
	local level = 1
	local remaining = math.max(math.floor(totalXp or 0), 0)

	while level < Progression.MaxLevel do
		local need = Progression.xpForNext(level)
		if remaining < need then
			break
		end
		remaining -= need
		level += 1
	end

	return level, remaining
end

local total = 0
for level = 1, Progression.MaxLevel - 1 do
	total += Progression.xpForNext(level)
end
Progression.MaxTotalXp = total

return Progression
