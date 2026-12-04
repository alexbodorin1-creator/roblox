--!strict

-- Партия: лимиты, бонус к наградам и режимы дележа награды с босса.

local Party = {}

Party.MaxSize = 4
Party.InviteDistance = 16 -- стадов: на каком расстоянии сервер ищет ближайшего игрока
Party.InviteCooldown = 2 -- секунд между приглашениями от одного игрока
Party.InviteLifetime = 30 -- секунд жизни приглашения

-- Бонус растёт с каждым участником сверх лидера:
-- 2 игрока → +2% Col / +1% XP, 3 → +4% / +2%, 4 → +6% / +3%.
Party.MoneyBonusPerMember = 0.02
Party.XpBonusPerMember = 0.01

Party.DefaultBossSplit = "Equal" -- Equal | Damage
Party.BossSplitModes = {
	Equal = "Equal",
	Damage = "Damage",
}

Party.BossSplitNames = {
	Equal = "ПОРОВНУ",
	Damage = "ПО УРОНУ",
}

return Party
