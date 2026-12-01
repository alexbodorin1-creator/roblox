--!strict

-- PvP: по умолчанию выключен. Урон между игроками проходит, только если
-- у ОБОИХ PvP активен и НИ ОДИН не стоит в безопасной зоне.

local Pvp = {}

Pvp.DefaultEnabled = false

-- После включения PvP становится активным не сразу (нельзя включить и тут же ударить).
Pvp.EnableDelay = 3
-- Переключать нельзя, если игрок наносил/получал урон за последние N секунд.
Pvp.CombatLockDuration = 10
-- Анти-спам переключателя.
Pvp.ToggleCooldown = 2

-- Безопасные зоны: любой BasePart с этим тегом CollectionService,
-- с атрибутом SafeZone = true или лежащий в папке Workspace.SafeZones.
Pvp.SafeZoneTag = "SafeZone"
Pvp.SafeZoneAttribute = "SafeZone"
Pvp.SafeZoneFolderName = "SafeZones"
-- Мобы не выбирают целью игроков в безопасной зоне.
Pvp.MobsIgnoreSafeZone = true

-- Как часто сервер пересчитывает, кто в безопасной зоне.
Pvp.ZoneCheckInterval = 0.25

-- Атрибуты на Player (реплицируются, читаются HUD).
Pvp.Attributes = {
	Enabled = "PvPEnabled", -- PvP включён и активен
	Pending = "PvPPending", -- включение ожидает EnableDelay
	InSafeZone = "InSafeZone",
}

return Pvp
