--!strict

-- Каталог оружия. Все клинки — одноручные мечи (общие анимации комбо из 3 ударов).
-- Цена и продажа — в Config/Shop; здесь только боевые статы и внешний вид.

export type ComboHit = {
	Damage: number,
	Poise: number, -- урон по стойке цели
	StaminaCost: number,
	Recovery: number, -- пауза до следующего удара
}

-- Внешний вид меча (SwordBuilder). Не влияет на хитбокс.
export type SwordLook = {
	BladeColor: Color3,
	GuardColor: Color3,
	BladeMaterial: Enum.Material?,
	-- 3D-модель из Blender (Model-ассет с MeshPart Blade/Guard/Grip/Pommel, см. blender_scripts/).
	-- Без неё меч собирается из Part. Точка хвата — центр Grip.
	ModelAssetId: number?,
	GripColor: Color3?, -- цвет обмотки рукояти (по умолчанию тёмная кожа)
}

export type Weapon = {
	Id: string,
	DisplayName: string,
	Description: string,
	Tier: number,
	Type: "OneHandedSword",
	Range: number,
	HitAngle: number, -- полный угол конуса удара, градусы
	MaxTargets: number,
	ComboWindow: number, -- сколько ждать следующий клик после Recovery, прежде чем комбо сбросится
	Combo: { ComboHit },
	TrailColor: Color3,
	FinisherTrailColor: Color3,
	Look: SwordLook,
}

local Weapons = {}

Weapons.DefaultId = "BasicSword"

local list: { [string]: Weapon } = {
	BasicSword = {
		Id = "BasicSword",
		DisplayName = "Железный длинный меч",
		Description = "Надёжный клинок новичка. Есть у каждого с первого дня в Башне.",
		Tier = 1,
		Type = "OneHandedSword",
		Range = 7,
		HitAngle = 110,
		MaxTargets = 3,
		ComboWindow = 0.8,
		Combo = {
			{ Damage = 12, Poise = 10, StaminaCost = 6, Recovery = 0.35 },
			{ Damage = 14, Poise = 12, StaminaCost = 6, Recovery = 0.35 },
			-- Финишер: больше урона и стойки, длинное восстановление.
			{ Damage = 26, Poise = 30, StaminaCost = 12, Recovery = 0.75 },
		},
		TrailColor = Color3.fromRGB(170, 230, 255),
		FinisherTrailColor = Color3.fromRGB(255, 170, 60),
		Look = { BladeColor = Color3.fromRGB(205, 210, 220), GuardColor = Color3.fromRGB(60, 60, 70) },
	},
	SteelBlade = {
		Id = "SteelBlade",
		DisplayName = "Стальной клинок",
		Description = "Кованая сталь из кузни Города Начал. Чуть больше урона и стойки.",
		Tier = 2,
		Type = "OneHandedSword",
		Range = 7,
		HitAngle = 110,
		MaxTargets = 3,
		ComboWindow = 0.8,
		Combo = {
			{ Damage = 15, Poise = 12, StaminaCost = 6, Recovery = 0.35 },
			{ Damage = 17, Poise = 14, StaminaCost = 6, Recovery = 0.35 },
			{ Damage = 32, Poise = 34, StaminaCost = 12, Recovery = 0.75 },
		},
		TrailColor = Color3.fromRGB(200, 236, 255),
		FinisherTrailColor = Color3.fromRGB(255, 190, 90),
		Look = {
			BladeColor = Color3.fromRGB(222, 228, 236),
			GuardColor = Color3.fromRGB(96, 98, 110),
			GripColor = Color3.fromRGB(46, 34, 28),
			ModelAssetId = 100392501130659, -- assets/models/sword_steel/sword_steel.fbx
		},
	},
	DawnBlade = {
		Id = "DawnBlade",
		DisplayName = "Клинок Рассвета",
		Description = "Лёгкий закалённый меч: быстрее восстановление между ударами и шире замах.",
		Tier = 3,
		Type = "OneHandedSword",
		Range = 7.5,
		HitAngle = 115,
		MaxTargets = 3,
		ComboWindow = 0.8,
		Combo = {
			{ Damage = 18, Poise = 14, StaminaCost = 6, Recovery = 0.32 },
			{ Damage = 21, Poise = 16, StaminaCost = 6, Recovery = 0.32 },
			{ Damage = 40, Poise = 38, StaminaCost = 12, Recovery = 0.7 },
		},
		TrailColor = Color3.fromRGB(255, 214, 140),
		FinisherTrailColor = Color3.fromRGB(255, 140, 60),
		Look = { BladeColor = Color3.fromRGB(236, 222, 196), GuardColor = Color3.fromRGB(176, 140, 78) },
	},
	EmeraldWarden = {
		Id = "EmeraldWarden",
		DisplayName = "Изумрудный Страж",
		Description = "Реликвия Изумрудных Лугов. Длинный клинок, бьёт до 4 целей и ломает стойку.",
		Tier = 4,
		Type = "OneHandedSword",
		Range = 8,
		HitAngle = 115,
		MaxTargets = 4,
		ComboWindow = 0.8,
		Combo = {
			{ Damage = 22, Poise = 16, StaminaCost = 7, Recovery = 0.34 },
			{ Damage = 25, Poise = 18, StaminaCost = 7, Recovery = 0.34 },
			{ Damage = 48, Poise = 45, StaminaCost = 14, Recovery = 0.75 },
		},
		TrailColor = Color3.fromRGB(130, 255, 180),
		FinisherTrailColor = Color3.fromRGB(60, 230, 140),
		Look = {
			BladeColor = Color3.fromRGB(170, 230, 196),
			GuardColor = Color3.fromRGB(40, 90, 66),
			BladeMaterial = Enum.Material.Glass,
		},
	},
}
Weapons.List = list

function Weapons.get(id: string?): Weapon
	return list[id or Weapons.DefaultId] or list[Weapons.DefaultId]
end

function Weapons.exists(id: any): boolean
	return type(id) == "string" and list[id] ~= nil
end

return Weapons
