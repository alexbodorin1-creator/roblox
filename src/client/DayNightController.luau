--!nonstrict

-- Клиент: плавный 24-часовой цикл суток (Config/DayNight, Util/DayNightLighting).
-- Время считается по серверным часам — у всех игроков одно и то же, сеть не нагружается.

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DayNightLighting =
	require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Util"):WaitForChild("DayNightLighting"))

local DayNightController = {}

function DayNightController.init()
	local cfg = DayNightLighting.loadConfig()
	if not cfg.Enabled then
		return
	end

	local world = workspace:WaitForChild("World", 30)
	local lastGlow = -1 -- −1: свечение нужно применить заново (новые детали)
	local sets, byKey = { Lamps = {}, Windows = {}, Fires = {}, Shells = {} }, {}
	if world then
		sets, byKey = DayNightLighting.collect(cfg, world)
		-- детали, появившиеся позже (стрим, пересборка города), подхватываем по мере появления
		world.DescendantAdded:Connect(function(d)
			if d:IsA("BasePart") then
				local group = byKey[d:GetAttribute("MaterialKey")]
				if group then
					task.defer(function()
						DayNightLighting.register(sets, group, d)
						lastGlow = -1 -- подгрузилась деталь посреди ночи — сразу включить ей свечение
					end)
				end
			end
		end)
		world.DescendantRemoving:Connect(function(d)
			if d:IsA("BasePart") then
				for _, list in sets do
					for i = #list, 1, -1 do
						if list[i].part == d then
							table.remove(list, i)
						end
					end
				end
			end
		end)
	end

	local lightStep, glowStep = 1 / cfg.UpdateHz, 1 / cfg.LightsHz
	local lightAcc, glowAcc = math.huge, math.huge
	RunService.Heartbeat:Connect(function(dt)
		lightAcc += dt
		glowAcc += dt
		if lightAcc < lightStep then
			return
		end
		lightAcc = 0
		local hour = DayNightLighting.currentHour(cfg)
		local p = DayNightLighting.sample(cfg, hour)
		DayNightLighting.applyLighting(p, hour)
		if glowAcc >= glowStep and math.abs(p.Lights - lastGlow) > 0.01 then
			glowAcc = 0
			lastGlow = p.Lights
			DayNightLighting.applyGlow(cfg, sets, p.Lights)
		end
	end)
end

return DayNightController
