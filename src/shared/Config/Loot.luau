--!strict

-- Таблицы добычи с мобов. Ключ — Id моба из Config/Enemies.
-- Xp — диапазон опыта за убийство (рандомайзер), Drops — независимые роллы.
-- ItemId — Id товара из Config/Shop: материалы и зелья падают в Stacks,
-- артефакты — в Inventory, оружие — в OwnedWeapons. Дубликат превращается в Col.

export type Drop = {
	ItemId: string,
	Chance: number, -- 0..1, вероятность на один ролл
	Min: number?, -- количество для стака, по умолчанию 1
	Max: number?,
}

export type Table = {
	Xp: { Min: number, Max: number }?,
	Drops: { Drop }?,
}

local Loot = {}

Loot.SalvageShare = 0.5 -- доля цены из Shop, которая возвращается за дубликат артефакта/оружия

-- Шансы на одного участника за одно убийство, ориентир по редкости:
--   Common ≤ 3%, Uncommon ~1–1.5%, Rare ~0.2–0.5%, Epic ≤ 0.1% (мега редкое).
-- Основная награда за убийство — Col и опыт; предметы идут редкой добавкой.

Loot.Tables = {
	TrainingDummy = {
		Xp = { Min = 45, Max = 75 },
		Drops = {
			{ ItemId = "mat_whetstone", Chance = 0.03, Min = 1, Max = 2 },
			{ ItemId = "potion_small", Chance = 0.03 },
			{ ItemId = "tonic_stamina", Chance = 0.02 },
			{ ItemId = "mat_crystal_shard", Chance = 0.012 },
			{ ItemId = "gear_iron_heart", Chance = 0.008 },
			{ ItemId = "gear_titan_heart", Chance = 0.002 },
		},
	},
	KoboldScout = {
		Xp = { Min = 25, Max = 45 },
		Drops = {
			{ ItemId = "mat_whetstone", Chance = 0.03 },
			{ ItemId = "potion_small", Chance = 0.03 },
			{ ItemId = "tonic_stamina", Chance = 0.02 },
			{ ItemId = "mat_crystal_shard", Chance = 0.012 },
			{ ItemId = "potion_large", Chance = 0.012 },
			{ ItemId = "gear_swift_anklet", Chance = 0.01 },
			{ ItemId = "gear_guardian_plate", Chance = 0.008 },
			{ ItemId = "weapon_steel", Chance = 0.005 },
			{ ItemId = "gear_titan_heart", Chance = 0.002 },
			{ ItemId = "weapon_dawn", Chance = 0.0015 },
			{ ItemId = "weapon_warden", Chance = 0.0005 },
		},
	},
} :: { [string]: Table }

function Loot.getTable(enemyId: string): Table?
	return Loot.Tables[enemyId]
end

return Loot
