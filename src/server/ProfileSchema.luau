--!strict

-- Чистая схема профиля: без Roblox API, чтобы её можно было прогонять в Lune.
-- Все зависимости (конфиги оружия/предметов и формула уровней) передаются через Options.

export type InventoryItem = {
	uid: string,
	itemId: string,
	type: string,
	rarity: string,
	equipped: boolean,
}

export type Profile = {
	Version: number,
	Gold: number,
	Floor: number,
	Xp: number,
	Sp: number,
	Cp: number,
	Inventory: { InventoryItem },
	OwnedWeapons: { string },
	EquippedWeapon: string,
	Stacks: { [string]: number },
}

export type Options = {
	version: number,
	startingMoney: number,
	defaultWeaponId: string,
	maxSavedStack: number,
	isKnownWeapon: (id: any) -> boolean,
	isKnownArtifact: (id: any) -> boolean,
	isKnownStack: (id: any) -> boolean,
	levelForXp: (xp: number) -> number,
}

local ProfileSchema = {}

local function numberOrZero(value: any): number
	local numberValue = tonumber(value)
	if type(numberValue) == "number" and numberValue == numberValue then
		return numberValue
	end
	return 0
end

local function pointsOr(value: any, fallback: number): number
	local numberValue = tonumber(value)
	if type(numberValue) ~= "number" or numberValue ~= numberValue then
		return fallback
	end
	return math.max(math.floor(numberValue), 0)
end

function ProfileSchema.defaults(options: Options): Profile
	return {
		Version = options.version,
		Gold = options.startingMoney,
		Floor = 1,
		Xp = 0,
		Sp = 0,
		Cp = 0,
		Inventory = {},
		OwnedWeapons = { options.defaultWeaponId },
		EquippedWeapon = options.defaultWeaponId,
		Stacks = {},
	}
end

local function sanitizeInventory(raw: any, options: Options): { InventoryItem }
	local clean = {}
	if type(raw) ~= "table" then
		return clean
	end

	for _, item in raw do
		if
			type(item) == "table"
			and type(item.uid) == "string"
			and type(item.itemId) == "string"
			and options.isKnownArtifact(item.itemId)
		then
			table.insert(clean, {
				uid = item.uid,
				itemId = item.itemId,
				type = "Artifact",
				rarity = if type(item.rarity) == "string" then item.rarity else "Common",
				equipped = item.equipped == true,
			})
		end
	end

	return clean
end

-- Купленное оружие: только существующие Id без повторов, базовый меч есть всегда.
local function sanitizeWeapons(data: any, options: Options): ({ string }, string)
	local owned, seen = {}, {}

	local function add(id: any)
		if options.isKnownWeapon(id) and not seen[id] then
			seen[id] = true
			table.insert(owned, id)
		end
	end

	add(options.defaultWeaponId)

	local list = if type(data.OwnedWeapons) == "table" then data.OwnedWeapons else {}
	for _, id in list do
		add(id)
	end
	add(data.EquippedWeapon)

	local equipped = if seen[data.EquippedWeapon] then data.EquippedWeapon else options.defaultWeaponId
	return owned, equipped
end

local function sanitizeStacks(raw: any, options: Options): { [string]: number }
	local stacks = {}
	if type(raw) ~= "table" then
		return stacks
	end

	for id, count in raw do
		local amount = math.floor(numberOrZero(count))
		if type(id) == "string" and amount > 0 and options.isKnownStack(id) then
			stacks[id] = math.min(amount, options.maxSavedStack)
		end
	end

	return stacks
end

function ProfileSchema.sanitize(data: any, options: Options): Profile
	if type(data) ~= "table" then
		return ProfileSchema.defaults(options)
	end

	local xp = math.max(math.floor(numberOrZero(data.Xp)), 0)
	-- Профили, сохранённые до появления очков, получают их за уже взятые уровни.
	local earnedPoints = math.max(math.floor(options.levelForXp(xp)) - 1, 0)
	local ownedWeapons, equippedWeapon = sanitizeWeapons(data, options)

	return {
		Version = options.version,
		Gold = math.max(numberOrZero(data.Gold), 0),
		Floor = math.max(math.floor(numberOrZero(data.Floor)), 1),
		Xp = xp,
		Sp = pointsOr(data.Sp, earnedPoints),
		Cp = pointsOr(data.Cp, earnedPoints),
		Inventory = sanitizeInventory(data.Inventory, options),
		OwnedWeapons = ownedWeapons,
		EquippedWeapon = equippedWeapon,
		Stacks = sanitizeStacks(data.Stacks, options),
	}
end

return ProfileSchema
