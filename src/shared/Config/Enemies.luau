--!strict

-- Каталог врагов и точки автоспавна для тестовой арены.

export type Enemy = {
	Id: string,
	DisplayName: string,
	MaxHealth: number,
	WalkSpeed: number,
	AggroRange: number, -- радиус, в котором моб замечает ближайшего игрока
	LeashRange: number, -- дальше этого от точки спавна моб бросает погоню и возвращается
	AggroMemory: number, -- сколько секунд моб помнит игрока, который его ударил
	RetargetInterval: number, -- как часто пересматривает цель
	PatrolRadius: number, -- 0 = не патрулирует
	PatrolWaitMin: number,
	PatrolWaitMax: number,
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
	MoneyReward: number, -- Col каждому, кто нанёс урон
	Stationary: boolean, -- true = стоит на месте, только поворачивается
	Unarmed: boolean?, -- true = без меча в руках (манекены)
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
		AggroMemory = 8,
		RetargetInterval = 0.5,
		PatrolRadius = 0,
		PatrolWaitMin = 2,
		PatrolWaitMax = 4,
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
		MoneyReward = 40,
		Stationary = false,
		BodyColor = Color3.fromRGB(120, 70, 60),
	},

	-- Манекен у ворот города: не ходит и не бьёт, просто держит удары (проверка урона/комбо).
	-- Наград нет (MoneyReward 0, нет таблицы в Config/Loot), после «смерти» сразу встаёт.
	PracticeDummy = {
		Id = "PracticeDummy",
		DisplayName = "Practice Dummy",
		MaxHealth = 5000,
		WalkSpeed = 0,
		AggroRange = 0,
		LeashRange = 1000,
		AggroMemory = 3,
		RetargetInterval = 1,
		PatrolRadius = 0,
		PatrolWaitMin = 2,
		PatrolWaitMax = 4,
		AttackDamage = 0,
		AttackRange = 0,
		AttackAngle = 0,
		AttackCooldown = 999,
		TelegraphTime = 0,
		RecoverTime = 0,
		MaxPoise = 80,
		PoiseRegenPerSecond = 20,
		StaggerDuration = 1.2,
		StaggerDamageMultiplier = 1,
		RespawnTime = 2,
		MoneyReward = 0,
		Stationary = true,
		Unarmed = true,
		BodyColor = Color3.fromRGB(206, 172, 112),
	},

	-- Быстрый слабый моб для групповых стычек: патрулирует и нападает стаей.
	KoboldScout = {
		Id = "KoboldScout",
		DisplayName = "Kobold Scout",
		MaxHealth = 160,
		WalkSpeed = 13,
		AggroRange = 26,
		LeashRange = 45,
		AggroMemory = 8,
		RetargetInterval = 0.5,
		PatrolRadius = 12,
		PatrolWaitMin = 1.5,
		PatrolWaitMax = 3.5,
		AttackDamage = 12,
		AttackRange = 6,
		AttackAngle = 110,
		AttackCooldown = 2.2,
		TelegraphTime = 0.6,
		RecoverTime = 0.5,
		MaxPoise = 35,
		PoiseRegenPerSecond = 10,
		StaggerDuration = 1.6,
		StaggerDamageMultiplier = 1.5,
		RespawnTime = 8,
		MoneyReward = 25,
		Stationary = false,
		BodyColor = Color3.fromRGB(85, 120, 70),
	},
}
Enemies.List = list

-- Автоспавн при старте сервера.
-- Spawn — имя детали в Workspace.World.Spawns.Enemies (точка ставится в Studio).
-- Если такой точки нет, используется Offset — от SpawnLocation (или от начала координат).
-- Если в Workspace уже лежит модель с именем Name (или Id) и Humanoid — используется она.
Enemies.SpawnPointsPath = { "World", "Spawns", "Enemies" }
Enemies.AutoSpawn = {
	{ Id = "TrainingDummy", Name = "TrainingDummy", Spawn = "Enemy_1", Offset = Vector3.new(0, 0, -20) },
	-- манекены у главных ворот (точки ставит Tools/HubBuilder по Config/Hub.Glade)
	{ Id = "PracticeDummy", Name = "PracticeDummy_1", Spawn = "Dummy_1", Offset = Vector3.new(-12, 0, -100) },
	{ Id = "PracticeDummy", Name = "PracticeDummy_2", Spawn = "Dummy_2", Offset = Vector3.new(12, 0, -100) },
	{ Id = "KoboldScout", Name = "KoboldScout_1", Spawn = "Enemy_2", Offset = Vector3.new(-14, 0, -30) },
	-- Группа: три кобольда рядом друг с другом
	{ Id = "KoboldScout", Name = "KoboldScout_2", Spawn = "Enemy_3", Offset = Vector3.new(14, 0, -30) },
	{ Id = "KoboldScout", Name = "KoboldScout_3", Spawn = "Enemy_4", Offset = Vector3.new(20, 0, -36) },
	{ Id = "KoboldScout", Name = "KoboldScout_4", Spawn = "Enemy_5", Offset = Vector3.new(8, 0, -36) },
}

function Enemies.get(id: string): Enemy?
	return list[id]
end

return Enemies
