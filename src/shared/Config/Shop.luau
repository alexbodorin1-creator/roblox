--!strict

-- Магазин: каталог товаров, лимиты и тексты ответов.
-- Сервер берёт цену/эффект ТОЛЬКО отсюда; клиент шлёт лишь Id товара.
--
-- Новый товар = новая строка в Shop.Items:
--   Kind = "Weapon"     → WeaponId из Config/Weapons (статы оттуда), покупается один раз
--   Kind = "Artifact"   → ArtifactId из Config/Artifacts (бонусы статов), один раз, надевается сразу
--   Kind = "Consumable" → стак в сумке, Effect = { Heal = HP, Stamina = SP }
--   Kind = "Material"   → стак в сумке (заготовка под заточку/крафт)

local Weapons = require(script.Parent.Weapons)
local Artifacts = require(script.Parent.Artifacts)

export type Kind = "Weapon" | "Artifact" | "Consumable" | "Material"

export type Effect = {
	Heal: number?,
	Stamina: number?,
}

export type Item = {
	Id: string,
	Category: string,
	Kind: Kind,
	Price: number, -- Col за 1 шт.
	Rarity: string,
	Name: string?, -- для Weapon/Artifact берётся из их конфигов
	Description: string?,
	WeaponId: string?,
	ArtifactId: string?,
	Effect: Effect?,
	MaxStack: number?,
}

local Shop = {}

-- Мир
Shop.StallTag = "ShopStall" -- тег CollectionService на якоре ларька (BasePart)
Shop.ShopIdAttribute = "ShopId"
Shop.PromptName = "ShopPrompt"
Shop.PromptAction = "Открыть лавку" -- текст ProximityPrompt ([E] / тап)
Shop.MerchantTag = "ShopMerchant" -- тег на модели NPC-торговца: idle-анимация и взгляд на игрока (ShopService)
Shop.MerchantLookDistance = 18 -- торговец поворачивает голову к ближайшему игроку в этом радиусе
Shop.PromptDistance = 10 -- MaxActivationDistance подсказки
Shop.MaxDistance = 16 -- сервер: покупка только в этом радиусе от якоря
Shop.CloseDistance = 20 -- клиент: окно закрывается, если отойти дальше

-- Лимиты
Shop.MaxBulk = 5 -- сколько расходников можно купить за раз
Shop.DefaultMaxStack = 20
Shop.UseCooldown = 1.5 -- между использованиями расходников, сек
Shop.RequestInterval = 0.12 -- анти-спам запросов, сек

Shop.Stalls = {
	TownMerchant = {
		Title = "ОРУЖЕЙНАЯ ЛАВКА", -- подпись ProximityPrompt
		Banner = "ЛАВКА", -- короткий заголовок на ленте окна
		Subtitle = "Город Начал · оружие, снаряжение, зелья",
	},
}

-- Вкладки окна (макет Figma «Башня — UI магазина»). Subtitle — подпись над сеткой.
-- Материалы (Misc) показываются во вкладке «Расходники» отдельной секцией.
Shop.Categories = {
	{ Id = "Weapons", Title = "Мечи", Subtitle = "Одноручные клинки" },
	{
		Id = "Gear",
		Title = "Снаряжение",
		Subtitle = "Артефакты · надеваются сразу",
	},
	{
		Id = "Consumables",
		Title = "Расходники",
		Subtitle = "Зелья и материалы",
		Include = { "Misc" },
	},
}

-- Редкость: только тонкая рамка/бейдж, без заливки карточки.
Shop.RarityColors = {
	Common = Color3.fromRGB(122, 130, 150), -- #7A8296
	Uncommon = Color3.fromRGB(111, 167, 127), -- #6FA77F
	Rare = Color3.fromRGB(74, 144, 226), -- #4A90E2
	Epic = Color3.fromRGB(155, 89, 182), -- #9B59B6
	Legendary = Color3.fromRGB(229, 169, 60), -- #E5A93C
}
-- Подписи бейджей — сразу заглавными (string.upper в Luau не переводит кириллицу).
Shop.RarityNames = {
	Common = "ОБЫЧНЫЙ",
	Uncommon = "НЕОБЫЧНЫЙ",
	Rare = "РЕДКИЙ",
	Epic = "ЭПИЧЕСКИЙ",
	Legendary = "ЛЕГЕНДАРНЫЙ",
}

Shop.Items = {
	-- Оружие
	{
		Id = "weapon_basic",
		Category = "Weapons",
		Kind = "Weapon",
		WeaponId = "BasicSword",
		Price = 0,
		Rarity = "Common",
	},
	{
		Id = "weapon_dagger",
		Category = "Weapons",
		Kind = "Weapon",
		WeaponId = "Dagger",
		Price = 120,
		Rarity = "Common",
	},
	{
		Id = "weapon_katana",
		Category = "Weapons",
		Kind = "Weapon",
		WeaponId = "Katana",
		Price = 200,
		Rarity = "Common",
	},
	{
		Id = "weapon_steel",
		Category = "Weapons",
		Kind = "Weapon",
		WeaponId = "SteelBlade",
		Price = 300,
		Rarity = "Uncommon",
	},
	{
		Id = "weapon_twin_fang",
		Category = "Weapons",
		Kind = "Weapon",
		WeaponId = "TwinFang",
		Price = 550,
		Rarity = "Rare",
	},
	{
		Id = "weapon_rapier",
		Category = "Weapons",
		Kind = "Weapon",
		WeaponId = "SweptRapier",
		Price = 600,
		Rarity = "Rare",
	},
	{
		Id = "weapon_greatsword",
		Category = "Weapons",
		Kind = "Weapon",
		WeaponId = "GildedGreatsword",
		Price = 650,
		Rarity = "Rare",
	},
	{
		Id = "weapon_dawn",
		Category = "Weapons",
		Kind = "Weapon",
		WeaponId = "DawnBlade",
		Price = 900,
		Rarity = "Rare",
	},
	{
		Id = "weapon_warden",
		Category = "Weapons",
		Kind = "Weapon",
		WeaponId = "EmeraldWarden",
		Price = 2200,
		Rarity = "Epic",
	},
	{
		Id = "weapon_flame_rune",
		Category = "Weapons",
		Kind = "Weapon",
		WeaponId = "FlameRuneSword",
		Price = 2600,
		Rarity = "Epic",
	},
	{
		Id = "weapon_neon_katana",
		Category = "Weapons",
		Kind = "Weapon",
		WeaponId = "NeonKatana",
		Price = 3200,
		Rarity = "Legendary",
	},
	{
		Id = "weapon_abyss",
		Category = "Weapons",
		Kind = "Weapon",
		WeaponId = "AbyssGreatsword",
		Price = 3600,
		Rarity = "Legendary",
	},
	{
		Id = "weapon_storm_scythe",
		Category = "Weapons",
		Kind = "Weapon",
		WeaponId = "StormScythe",
		Price = 4000,
		Rarity = "Legendary",
	},

	-- Снаряжение (артефакты: бонусы к статам через StatsService)
	{
		Id = "gear_iron_heart",
		Category = "Gear",
		Kind = "Artifact",
		ArtifactId = "iron_heart",
		Price = 200,
		Rarity = "Common",
	},
	{
		Id = "gear_swift_anklet",
		Category = "Gear",
		Kind = "Artifact",
		ArtifactId = "swift_anklet",
		Price = 350,
		Rarity = "Uncommon",
	},
	{
		Id = "gear_guardian_plate",
		Category = "Gear",
		Kind = "Artifact",
		ArtifactId = "guardian_plate",
		Price = 350,
		Rarity = "Uncommon",
	},
	{
		Id = "gear_titan_heart",
		Category = "Gear",
		Kind = "Artifact",
		ArtifactId = "titan_heart",
		Price = 1500,
		Rarity = "Rare",
	},

	-- Расходники
	{
		Id = "potion_small",
		Category = "Consumables",
		Kind = "Consumable",
		Name = "Малое зелье лечения",
		Description = "Мгновенно восстанавливает 35 HP.",
		Price = 30,
		Rarity = "Common",
		Effect = { Heal = 35 },
		MaxStack = 20,
	},
	{
		Id = "potion_large",
		Category = "Consumables",
		Kind = "Consumable",
		Name = "Зелье лечения",
		Description = "Мгновенно восстанавливает 90 HP.",
		Price = 75,
		Rarity = "Uncommon",
		Effect = { Heal = 90 },
		MaxStack = 10,
	},
	{
		Id = "tonic_stamina",
		Category = "Consumables",
		Kind = "Consumable",
		Name = "Бодрящий отвар",
		Description = "Полностью восстанавливает выносливость.",
		Price = 40,
		Rarity = "Common",
		Effect = { Stamina = 100 },
		MaxStack = 10,
	},

	-- Разное (материалы — заготовка под заточку/крафт)
	{
		Id = "mat_whetstone",
		Category = "Misc",
		Kind = "Material",
		Name = "Точильный камень",
		Description = "Материал для заточки оружия у кузнеца (заточка — скоро).",
		Price = 60,
		Rarity = "Common",
		MaxStack = 99,
	},
	{
		Id = "mat_crystal_shard",
		Category = "Misc",
		Kind = "Material",
		Name = "Осколок кристалла",
		Description = "Редкий материал для улучшения снаряжения (скоро).",
		Price = 150,
		Rarity = "Uncommon",
		MaxStack = 50,
	},
} :: { Item }

-- Ответы сервера: code → текст (клиент показывает как уведомление).
Shop.Messages = {
	Ok = "Готово",
	Bought = "Куплено: %s",
	BoughtEquipped = "Куплено и взято в руки: %s",
	Equipped = "В руках: %s",
	ArtifactOn = "Надето: %s",
	ArtifactOff = "Снято: %s",
	Used = "Использовано: %s",
	NotEnough = "Не хватает Col: нужно %d",
	TooFar = "Подойдите ближе к лавке",
	Owned = "Уже куплено",
	NotOwned = "Этого предмета у вас нет",
	StackFull = "Сумка полна: максимум %d шт.",
	Unknown = "Товар не найден",
	BadRequest = "Некорректный запрос",
	TooFast = "Слишком часто",
	NoProfile = "Профиль ещё загружается",
	Dead = "Недоступно, пока вы мертвы",
	Cooldown = "Подождите %.1f с",
	NotNeeded = "Сейчас это не нужно",
	Failed = "Не удалось выдать предмет, Col возвращены",
}

local byId: { [string]: Item } = {}
local byWeapon: { [string]: Item } = {}
local byArtifact: { [string]: Item } = {}
for _, item in Shop.Items do
	assert(byId[item.Id] == nil, "[Shop] повтор Id: " .. item.Id)
	byId[item.Id] = item
	if item.WeaponId then
		byWeapon[item.WeaponId] = item
	end
	if item.ArtifactId then
		byArtifact[item.ArtifactId] = item
	end
end

function Shop.get(id: any): Item?
	if type(id) ~= "string" then
		return nil
	end
	return byId[id]
end

function Shop.forWeapon(weaponId: string): Item?
	return byWeapon[weaponId]
end

function Shop.forArtifact(artifactId: string): Item?
	return byArtifact[artifactId]
end

function Shop.isStackable(item: Item): boolean
	return item.Kind == "Consumable" or item.Kind == "Material"
end

function Shop.maxStack(item: Item): number
	return item.MaxStack or Shop.DefaultMaxStack
end

function Shop.displayName(item: Item): string
	if item.Kind == "Weapon" and item.WeaponId then
		return Weapons.get(item.WeaponId).DisplayName
	elseif item.Kind == "Artifact" and item.ArtifactId then
		local def = Artifacts.get(item.ArtifactId)
		return if def then def.name else item.ArtifactId
	end
	return item.Name or item.Id
end

function Shop.description(item: Item): string
	if item.Kind == "Weapon" and item.WeaponId then
		return Weapons.get(item.WeaponId).Description
	elseif item.Kind == "Artifact" and item.ArtifactId then
		local def = Artifacts.get(item.ArtifactId)
		return if def then def.description else ""
	end
	return item.Description or ""
end

return Shop
