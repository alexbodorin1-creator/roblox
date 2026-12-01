--!strict

-- Общие параметры боевой системы (не привязанные к конкретному оружию).
-- Все тайминги в секундах, расстояния в стадах. Меняйте баланс только здесь.

local Game = require(script.Parent.Game)

local Combat = {}

-- Базовые ресурсы игрока. HP берётся из Game, чтобы не дублировать число.
Combat.Player = {
	BaseMaxHealth = Game.BaseMaxHealth,
	BaseMaxStamina = 100,
}

-- Выносливость: регенерация стартует через RegenDelay после последней траты
-- и не идёт, пока игрок держит блок.
Combat.Stamina = {
	RegenPerSecond = 32,
	RegenDelay = 1.0,
}

-- Рывок (Q).
Combat.Dash = {
	StaminaCost = 20,
	Cooldown = 1.2,
	IFrames = 0.25,
	Distance = 14,
	Duration = 0.2,
}

-- Спринт (удержание LeftShift). Скорость меняется плавно на сервере.
Combat.Sprint = {
	WalkSpeed = 25, -- при базовой 16; бонусы скорости от предметов добавляются сверху
	StaminaPerSecond = 14,
	MinStaminaToStart = 15, -- гистерезис: после опустошения нужно накопить, чтобы снова бежать
	Acceleration = 6, -- скорость сближения WalkSpeed с целевой (1/с)
	Deceleration = 12,
	MinMoveSpeed = 1, -- спринт тратит стамину, только если персонаж реально движется
}

-- Блок (удержание ПКМ).
Combat.Block = {
	DamageReduction = 0.7, -- доля урона, которую съедает блок (70%)
	StaminaPerHit = 10, -- фиксированная цена удара по блоку
	StaminaPerDamage = 0.5, -- плюс доля от исходного урона
	WalkSpeedMultiplier = 0.5, -- замедление во время блока
	MinStaminaToRaise = 1, -- без стамины блок не поднять
	Angle = 200, -- полный угол защиты перед лицом, градусы (удар в спину не блокируется)
}

-- Perfect block (парирование): блок, поднятый не раньше чем за Window секунд до попадания.
-- Урон по блокирующему не проходит, атакующий получает ReflectShare от урона оружия блокирующего.
Combat.Parry = {
	Window = 0.2,
	-- Повторное нажатие ПКМ раньше этого срока не открывает новое окно (анти-спам).
	Lockout = 0.5,
	StaminaRestore = 25,
	-- PvP: игрок, чей удар парировали, оглушается на это время.
	AttackerStunDuration = 1.2,
	-- Доля урона базового удара оружия, которая возвращается атакующему.
	ReflectShare = 0.2,
}

-- Пробитие блока: стамины не хватило на удар по блоку.
Combat.GuardBreak = {
	StunDuration = 0.9,
	DamageMultiplier = 1.0, -- урон проходит полностью
}

-- Сетевые допуски.
Combat.Network = {
	-- Насколько раньше КД сервер ещё принимает запрос (джиттер пинга).
	CooldownGrace = 0.06,
	-- Запас к дальности хитбокса на рассинхрон позиций.
	RangeTolerance = 1.5,
	-- Максимальное отклонение направления удара клиента от взгляда персонажа (градусы).
	MaxAimDeviation = 120,
	-- Частота отправки CombatStats клиенту.
	StatsSyncInterval = 0.1,
}

-- Формула защиты: damage * Scale / (Scale + Defense).
Combat.DefenseScale = 100

return Combat
