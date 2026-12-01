--!strict

-- Каталог врагов. Пока один тренировочный манекен для соло-теста боёвки.

export type Enemy = {
	Id: string,
	DisplayName: string,
	MaxHealth: number,
	WalkSpeed: number,
	AggroRange: number, -- радиус обнаружения игрока
	LeashRange: number, -- дальше этого от точки спавна моб возвращается
	AttackDamage: number,
	AttackRange: number,
	AttackAngle: number, -- полный угол конуса удара, градусы
	AttackCooldown: number, -- пауза между атаками
	TelegraphTime: number, -- красная подсветка перед ударом
	RecoverTime: number,
	MaxPoise: number, -- заполнение стойки → оглушение
	PoiseRegenPerSecond: number,
	StaggerDuration: number,
	StaggerDamageMultiplier: number, -- бонус к урону по оглушённому
	RespawnTime: number,
	Stationary: boolean, -- true = стоит на месте, только поворачивается
	BodyColor: Color3,
}

local Enemies = {}

Enemies.Tag = "Enemy"

local list: { [string]: Enemy } = {
	TrainingDummy = {
		Id = "TrainingDummy",
		DisplayName = "Training Dummy",
		MaxHealth = 300,
		WalkSpeed = 9,
		AggroRange = 30,
		LeashRange = 40,
		AttackDamage = 20,
		AttackRange = 7,
		AttackAngle = 120,
		AttackCooldown = 3,
		TelegraphTime = 0.8,
		RecoverTime = 0.6,
		MaxPoise = 60,
		PoiseRegenPerSecond = 8,
		StaggerDuration = 2.0,
		StaggerDamageMultiplier = 1.5,
		RespawnTime = 5,
		Stationary = false,
		BodyColor = Color3.fromRGB(120, 70, 60),
	},
}
Enemies.List = list

-- Где спавнить манекен, если в Workspace нет модели с именем Id.
-- Смещение считается от SpawnLocation (или от начала координат).
Enemies.AutoSpawn = {
	{ Id = "TrainingDummy", Offset = Vector3.new(0, 0, -20) },
}

function Enemies.get(id: string): Enemy?
	return list[id]
end

return Enemies
