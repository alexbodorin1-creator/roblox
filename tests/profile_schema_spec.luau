--!strict

local ProfileSchema = require("../src/server/ProfileSchema")
local H = require("./helpers")

local options: ProfileSchema.Options = {
	version = 2,
	startingMoney = 50,
	defaultWeaponId = "BasicSword",
	maxSavedStack = 999,
	isKnownWeapon = function(id)
		return id == "BasicSword" or id == "SteelBlade"
	end,
	isKnownArtifact = function(id)
		return id == "iron_heart" or id == "titan_heart"
	end,
	isKnownStack = function(id)
		return id == "potion_small" or id == "mat_whetstone"
	end,
	levelForXp = function(xp)
		return math.floor(xp / 100) + 1
	end,
}

return function(): number
	local count = 0

	local function check(actual: any, expected: any, label: string)
		count += 1
		H.equal(actual, expected, label)
	end

	local defaults = ProfileSchema.defaults(options)
	check(defaults.Version, 2, "defaults: Version")
	check(defaults.Gold, 50, "defaults: Gold")
	check(defaults.Floor, 1, "defaults: Floor")
	check(defaults.OwnedWeapons[1], "BasicSword", "defaults: оружие")
	check(defaults.EquippedWeapon, "BasicSword", "defaults: экипировка")

	local empty = ProfileSchema.sanitize(nil, options)
	check(empty.Gold, 50, "nil: Gold по умолчанию")
	check(#empty.OwnedWeapons, 1, "nil: одно базовое оружие")

	local sourceWeapons = { "SteelBlade", "SteelBlade", "Junk" }
	local raw = {
		Gold = -5,
		Floor = 0,
		Xp = 250,
		Inventory = {
			{ uid = "a", itemId = "iron_heart", rarity = "Common", equipped = true },
			{ uid = "b", itemId = "unknown_artifact", rarity = "Rare", equipped = true },
		},
		OwnedWeapons = sourceWeapons,
		EquippedWeapon = "SteelBlade",
		Stacks = {
			potion_small = 5000,
			unknown_item = 3,
		},
	}

	local profile = ProfileSchema.sanitize(raw, options)
	check(profile.Gold, 0, "sanitize: отрицательное золото обнулено")
	check(profile.Floor, 1, "sanitize: Floor 0 → 1")
	check(profile.Xp, 250, "sanitize: XP")
	check(profile.Sp, 2, "sanitize: Sp добрано за уровни")
	check(profile.Cp, 2, "sanitize: Cp добрано за уровни")
	check(#profile.Inventory, 1, "sanitize: битый артефакт выкинут")
	check(profile.Inventory[1].itemId, "iron_heart", "sanitize: годный артефакт остался")
	check(profile.Inventory[1].equipped, true, "sanitize: флаг экипировки сохранён")
	check(#profile.OwnedWeapons, 2, "sanitize: дубль и мусор выкинуты")
	check(profile.OwnedWeapons[1], "BasicSword", "sanitize: базовое оружие первым")
	check(profile.OwnedWeapons[2], "SteelBlade", "sanitize: купленное оружие осталось")
	check(profile.EquippedWeapon, "SteelBlade", "sanitize: экипированное оружие")
	check(profile.Stacks.potion_small, 999, "sanitize: стопка обрезана лимитом")
	check(profile.Stacks.unknown_item, nil, "sanitize: неизвестный товар выкинут")
	check(sourceWeapons[1], "SteelBlade", "sanitize: исходная таблица не изменена")

	local fallback = ProfileSchema.sanitize(
		{ OwnedWeapons = { "Junk" }, EquippedWeapon = "Junk", Sp = 0, Cp = 0 },
		options
	)
	check(#fallback.OwnedWeapons, 1, "sanitize: только базовое оружие")
	check(
		fallback.EquippedWeapon,
		"BasicSword",
		"sanitize: битая экипировка → базовый меч"
	)
	check(fallback.Sp, 0, "sanitize: явный Sp=0 не перезаписывается")

	return count
end
