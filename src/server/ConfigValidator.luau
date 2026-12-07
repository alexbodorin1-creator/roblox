--!nonstrict

-- Проверка согласованности конфигов на старте сервера.
-- Ловит опечатки в Id, битые ссылки магазина/лута и опасные числа до того,
-- как они проявятся в игре. Ничего не меняет и не крашит сервер: только warn.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Enemies = require(Config:WaitForChild("Enemies"))
local Loot = require(Config:WaitForChild("Loot"))
local Party = require(Config:WaitForChild("Party"))
local Progression = require(Config:WaitForChild("Progression"))
local Shop = require(Config:WaitForChild("Shop"))
local Weapons = require(Config:WaitForChild("Weapons"))
local Artifacts = require(Config:WaitForChild("Artifacts"))

local ConfigValidator = {}

local function add(issues, level: string, message: string)
	table.insert(issues, { level = level, message = message })
end

function ConfigValidator.run()
	local issues = {}
	local checks = 0

	local function check(condition: boolean, level: string, message: string)
		checks += 1
		if not condition then
			add(issues, level, message)
		end
	end

	local weaponIds = {}
	for _, weapon in Weapons.List do
		local id = weapon.Id
		check(type(id) == "string" and id ~= "", "error", "оружие без Id")
		if type(id) == "string" and id ~= "" then
			check(not weaponIds[id], "error", ("дубль Id оружия: %s"):format(id))
			weaponIds[id] = true
		end
		check(
			weapon.Type == "OneHandedSword" or weapon.Type == "TwoHandedSword",
			"warn",
			("%s: неизвестный тип %s"):format(tostring(id), tostring(weapon.Type))
		)
		check((tonumber(weapon.Range) or 0) > 0, "error", ("%s: Range <= 0"):format(tostring(id)))
		check(
			(tonumber(weapon.HitAngle) or 0) > 0 and (tonumber(weapon.HitAngle) or 0) <= 360,
			"error",
			("%s: HitAngle вне 0..360"):format(tostring(id))
		)
		check((tonumber(weapon.MaxTargets) or 0) >= 1, "error", ("%s: MaxTargets < 1"):format(tostring(id)))

		if type(weapon.Combo) == "table" then
			check(
				#weapon.Combo == 3,
				"error",
				("%s: в комбо %d удара вместо 3"):format(tostring(id), #weapon.Combo)
			)

			for index, hit in weapon.Combo do
				check(
					hit.HitDelay == nil
						or (
							type(hit.HitDelay) == "number"
							and hit.HitDelay > 0
							and hit.HitDelay < (tonumber(hit.Recovery) or 0)
						),
					"error",
					("%s: удар %d — HitDelay должен быть больше 0 и меньше Recovery"):format(
						tostring(id),
						index
					)
				)
				check(
					(tonumber(hit.Damage) or 0) > 0,
					"error",
					("%s: удар %d без урона"):format(tostring(id), index)
				)
				check(
					(tonumber(hit.Poise) or -1) >= 0,
					"error",
					("%s: удар %d с отрицательной стойкой"):format(
						tostring(id),
						index
					)
				)
				check(
					(tonumber(hit.StaminaCost) or -1) >= 0,
					"error",
					("%s: удар %d с отрицательной стаминой"):format(
						tostring(id),
						index
					)
				)
				check(
					(tonumber(hit.Recovery) or 0) > 0,
					"error",
					("%s: удар %d с Recovery <= 0"):format(tostring(id), index)
				)
			end
		else
			check(false, "error", ("%s: Combo не таблица"):format(tostring(id)))
		end
	end
	check(
		weaponIds[Weapons.DefaultId] == true,
		"error",
		("нет базового оружия %s"):format(Weapons.DefaultId)
	)

	local shopItemIds = {}
	local weaponShopItems = {}
	for _, item in Shop.Items do
		local id = item.Id
		check(type(id) == "string" and id ~= "", "error", "товар магазина без Id")
		if type(id) == "string" and id ~= "" then
			check(not shopItemIds[id], "error", ("дубль Id товара: %s"):format(id))
			shopItemIds[id] = true
		end
		check(
			(tonumber(item.Price) or -1) >= 0,
			"error",
			("%s: отрицательная цена"):format(tostring(id))
		)

		if item.Kind == "Weapon" then
			check(
				type(item.WeaponId) == "string" and weaponIds[item.WeaponId] == true,
				"error",
				("%s: ссылка на неизвестное оружие %s"):format(
					tostring(id),
					tostring(item.WeaponId)
				)
			)
			if type(item.WeaponId) == "string" then
				weaponShopItems[item.WeaponId] = true
			end
		elseif item.Kind == "Artifact" then
			check(
				type(item.ArtifactId) == "string" and Artifacts.get(item.ArtifactId) ~= nil,
				"error",
				("%s: ссылка на неизвестный артефакт %s"):format(
					id,
					tostring(item.ArtifactId)
				)
			)
		elseif item.Kind == "Consumable" then
			check(type(item.Effect) == "table", "error", ("%s: расходник без Effect"):format(id))
			if type(item.Effect) == "table" then
				local heal = tonumber(item.Effect.Heal) or 0
				local stamina = tonumber(item.Effect.Stamina) or 0
				check(
					heal > 0 or stamina > 0,
					"error",
					("%s: Effect ничего не восстанавливает"):format(id)
				)
			end
		elseif item.Kind ~= "Material" then
			check(false, "error", ("%s: неизвестный Kind %s"):format(id, tostring(item.Kind)))
		end

		if Shop.isStackable(item) then
			check(
				(tonumber(Shop.maxStack(item)) or 0) > 0,
				"error",
				("%s: MaxStack <= 0"):format(tostring(id))
			)
		end
	end

	for _, weapon in Weapons.List do
		if type(weapon.Id) == "string" and not weapon.Retired then
			check(
				weaponShopItems[weapon.Id] == true,
				"warn",
				("оружие %s не продаётся в магазине"):format(weapon.Id)
			)
		end
	end

	for enemyId, lootTable in Loot.Tables do
		check(
			Enemies.get(enemyId) ~= nil,
			"error",
			("лут для неизвестного моба %s"):format(tostring(enemyId))
		)

		if type(lootTable.Xp) == "table" then
			local minXp = tonumber(lootTable.Xp.Min) or -1
			local maxXp = tonumber(lootTable.Xp.Max) or -1
			check(minXp >= 0, "error", "лут: отрицательный Min XP")
			check(maxXp >= minXp, "error", "лут: Max XP меньше Min")
		end

		for _, drop in (if type(lootTable.Drops) == "table" then lootTable.Drops else {}) do
			check(
				type(drop.ItemId) == "string" and shopItemIds[drop.ItemId] == true,
				"error",
				("лут: неизвестный товар %s"):format(tostring(drop.ItemId))
			)
			local chance = tonumber(drop.Chance)
			check(
				chance ~= nil and chance >= 0 and chance <= 1,
				"error",
				("лут: Chance %s вне 0..1"):format(tostring(drop.Chance))
			)
			if drop.Min ~= nil and drop.Max ~= nil then
				local minCount = tonumber(drop.Min) or -1
				local maxCount = tonumber(drop.Max) or -1
				check(
					maxCount >= minCount,
					"error",
					("лут: Max %d меньше Min %d"):format(maxCount, minCount)
				)
			end
		end
	end

	local enemyIds = {}
	for id, enemy in Enemies.List do
		check(
			id == enemy.Id,
			"error",
			("ключ моба %s не совпадает с Id %s"):format(tostring(id), tostring(enemy.Id))
		)
		check(not enemyIds[id], "error", ("дубль Id моба: %s"):format(tostring(id)))
		enemyIds[id] = true
		check((tonumber(enemy.MaxHealth) or 0) > 0, "error", ("%s: MaxHealth <= 0"):format(tostring(id)))
		check((tonumber(enemy.WalkSpeed) or -1) >= 0, "error", ("%s: WalkSpeed < 0"):format(tostring(id)))
		check(
			(tonumber(enemy.AttackDamage) or -1) >= 0,
			"error",
			("%s: AttackDamage < 0"):format(tostring(id))
		)
		check((tonumber(enemy.AttackRange) or -1) >= 0, "error", ("%s: AttackRange < 0"):format(tostring(id)))
		check(
			(tonumber(enemy.AttackCooldown) or 0) > 0,
			"error",
			("%s: AttackCooldown <= 0"):format(tostring(id))
		)
		check(
			(tonumber(enemy.TelegraphTime) or -1) >= 0,
			"error",
			("%s: TelegraphTime < 0"):format(tostring(id))
		)
		check((tonumber(enemy.RecoverTime) or -1) >= 0, "error", ("%s: RecoverTime < 0"):format(tostring(id)))
		check((tonumber(enemy.MaxPoise) or -1) >= 0, "error", ("%s: MaxPoise < 0"):format(tostring(id)))
		check((tonumber(enemy.RespawnTime) or -1) >= 0, "error", ("%s: RespawnTime < 0"):format(tostring(id)))
		check((tonumber(enemy.MoneyReward) or -1) >= 0, "error", ("%s: MoneyReward < 0"):format(tostring(id)))
	end

	for _, spawn in Enemies.AutoSpawn do
		check(
			enemyIds[spawn.Id] == true,
			"error",
			("автоспавн: неизвестный моб %s"):format(tostring(spawn.Id))
		)
		check(
			type(spawn.Name) == "string" and spawn.Name ~= "",
			"error",
			"автоспавн без имени модели"
		)
	end

	check(Progression.MaxLevel >= 1, "error", "Progression.MaxLevel < 1")
	check(Progression.BaseXpForLevel > 0, "error", "Progression.BaseXpForLevel <= 0")
	check(Progression.XpGrowthPerLevel >= 0, "error", "Progression.XpGrowthPerLevel < 0")
	check(Progression.MaxTotalXp > 0, "error", "Progression.MaxTotalXp <= 0")

	check(Party.MaxSize >= 2, "error", "Party.MaxSize < 2")
	check(Party.MoneyBonusPerMember >= 0, "error", "Party.MoneyBonusPerMember < 0")
	check(Party.XpBonusPerMember >= 0, "error", "Party.XpBonusPerMember < 0")
	check(Party.InviteDistance > 0, "error", "Party.InviteDistance <= 0")
	check(Party.InviteLifetime > 0, "error", "Party.InviteLifetime <= 0")
	check(
		Party.BossSplitModes[Party.DefaultBossSplit] ~= nil,
		"error",
		"Party.DefaultBossSplit неизвестен"
	)

	local errors = 0
	for _, issue in issues do
		if issue.level == "error" then
			errors += 1
		end
		warn(
			("[Конфиги] %s: %s"):format(
				if issue.level == "error" then "ОШИБКА" else "предупреждение",
				issue.message
			)
		)
	end

	print(
		("[Башня] проверка конфигов: %d проверок, %d ошибок, %d предупреждений"):format(
			checks,
			errors,
			#issues - errors
		)
	)

	return issues
end

return ConfigValidator
