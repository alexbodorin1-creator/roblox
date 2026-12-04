--!nonstrict

-- Общий ограничитель запросов в DataStore.
-- Роблокс предупреждает "request was added to queue", когда мы шлём слишком часто,
-- и при переполнении очереди запросы начинают отбрасываться. Здесь:
--   * не больше N одновременных запросов;
--   * пауза между любыми запросами;
--   * отдельная пауза между запросами к одному ключу игрока;
--   * повторы с нарастающей задержкой при ответах throttled/queue.

local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("Game"))

local DataStoreLimiter = {}

local THROTTLE_MARKERS = {
	"throttl",
	"queue",
	"too many",
	"slow down",
	"request was added",
}

local jobs = {}
local active = 0
local lastGlobal = 0
local lastByKey = {}

local function isThrottleError(err: any): boolean
	local text = string.lower(tostring(err))
	for _, marker in THROTTLE_MARKERS do
		if string.find(text, marker, 1, true) then
			return true
		end
	end
	return false
end

local function budgetReady(): boolean
	local readOk, readBudget = pcall(function()
		return DataStoreService:GetRequestBudgetForRequestType(Enum.DataStoreRequestType.StandardRead)
	end)
	local writeOk, writeBudget = pcall(function()
		return DataStoreService:GetRequestBudgetForRequestType(Enum.DataStoreRequestType.StandardWrite)
	end)

	if not readOk or not writeOk or type(readBudget) ~= "number" or type(writeBudget) ~= "number" then
		return true
	end

	return readBudget > 0 and writeBudget > 0
end

local function waitForSlot(key: string)
	while true do
		local now = os.clock()
		local globalWait = Game.DataStoreMinGlobalInterval - (now - lastGlobal)
		local keyWait = Game.DataStoreMinKeyInterval - (now - (lastByKey[key] or -math.huge))
		local waitTime = math.max(globalWait, keyWait)

		if waitTime <= 0 then
			if budgetReady() then
				lastGlobal = os.clock()
				lastByKey[key] = lastGlobal
				return
			end
			task.wait(1)
		else
			task.wait(waitTime)
		end
	end
end

local function runJob(job)
	local attempts = math.max(Game.DataStoreRetryAttempts, 1)
	local delay = Game.DataStoreRetryBaseDelay

	for attempt = 1, attempts do
		waitForSlot(job.key)

		local results = table.pack(pcall(function()
			return job.store:UpdateAsync(job.key, job.transform)
		end))

		if results[1] or not isThrottleError(results[2]) then
			return results
		end

		if attempt < attempts then
			task.wait(delay + math.random() * 0.5)
			delay = math.min(delay * 2, 20)
		end
	end

	return table.pack(
		false,
		"DataStore: превышено число повторов после троттлинга"
	)
end

local function startNext()
	if active >= math.max(Game.DataStoreMaxConcurrent, 1) then
		return
	end

	local job = table.remove(jobs, 1)
	if not job then
		return
	end

	active += 1
	task.spawn(function()
		local results = runJob(job)
		job.results = results
		job.done = true
		active -= 1
		startNext()
	end)
end

-- Выполнить UpdateAsync через очередь. Возвращает те же значения, что pcall:
-- (true, result) или (false, error).
function DataStoreLimiter.update(store: DataStore, key: string, transform: (any) -> any)
	local job = {
		store = store,
		key = key,
		transform = transform,
		done = false,
	}

	table.insert(jobs, job)
	startNext()

	while not job.done do
		task.wait(0.05)
	end

	local results = job.results
	return table.unpack(results, 1, results.n)
end

-- Забыть ключ после выхода игрока, чтобы таблица не росла.
function DataStoreLimiter.forget(key: string)
	lastByKey[key] = nil
end

return DataStoreLimiter
