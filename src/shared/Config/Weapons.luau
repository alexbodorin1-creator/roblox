--!strict

-- Каталог оружия. Сейчас только базовый одноручный меч (Этап 1).

export type ComboHit = {
	Damage: number,
	Poise: number, -- урон по стойке цели
	StaminaCost: number,
	Recovery: number, -- пауза до следующего удара
}

export type Weapon = {
	Id: string,
	DisplayName: string,
	Type: "OneHandedSword",
	Range: number,
	HitAngle: number, -- полный угол конуса удара, градусы
	MaxTargets: number,
	ComboWindow: number, -- сколько ждать следующий клик после Recovery, прежде чем комбо сбросится
	Combo: { ComboHit },
	TrailColor: Color3,
	FinisherTrailColor: Color3,
}

local Weapons = {}

Weapons.DefaultId = "BasicSword"

local list: { [string]: Weapon } = {
	BasicSword = {
		Id = "BasicSword",
		DisplayName = "Iron Longsword",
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
	},
}
Weapons.List = list

function Weapons.get(id: string?): Weapon
	return list[id or Weapons.DefaultId] or list[Weapons.DefaultId]
end

return Weapons
