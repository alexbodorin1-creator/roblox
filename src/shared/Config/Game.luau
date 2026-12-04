--!strict

local Game = {}

Game.DataStoreName = "PlayerProfiles"
Game.ProfileVersion = 2
Game.ProfileAttribute = "DataLoaded"

-- Сохранения: конверт профиля (схема 2), блокировка сессии и автосейв.
Game.AutoSaveInterval = 90 -- секунд между фоновыми сохранениями
Game.SaveDebounce = 30 -- задержка точечного сохранения после покупки/уровня
Game.SessionLockSeconds = 120 -- сколько живёт блокировка без подтверждения
Game.SessionLockWaitSeconds = 30 -- сколько ждать чужую блокировку перед киком
Game.SessionLockRetrySeconds = 2 -- пауза между попытками захватить блокировку
Game.SaveRetryAttempts = 3
Game.ShutdownSaveTimeout = 25 -- сколько ждём сохранений при закрытии сервера

-- Ограничение частоты запросов в DataStore (защита от переполнения очереди).
Game.DataStoreMinKeyInterval = 2 -- минимум секунд между запросами к одному ключу
Game.DataStoreMinGlobalInterval = 0.2 -- минимум секунд между любыми запросами
Game.DataStoreMaxConcurrent = 2 -- сколько запросов можно держать в полёте
Game.DataStoreRetryAttempts = 4 -- повторы при ответе "throttled/queue"
Game.DataStoreRetryBaseDelay = 3 -- начальная пауза перед повтором, сек

Game.InventoryFolderName = "Inventory"

Game.BaseMaxHealth = 100
Game.BaseDefense = 0
Game.BaseWalkSpeed = 16

Game.WalkSpeedBounds = {
	Min = 8,
	Max = 32,
}

return Game
