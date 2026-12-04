--!nonstrict

-- Объекты Animation для всех треков AnimationsConfig (Loops + Actions).
--
-- Сервер (init.server) вызывает AnimationLibrary.build(): создаёт папку ReplicatedStorage.Animations
-- с Animation на каждый ОПУБЛИКОВАННЫЙ трек (имя = ключ конфига, AnimationId = из конфига).
-- Клиент берёт их через AnimationLibrary.get(name); если папки нет (плейс без сервера/старый плейс),
-- создаёт такой же Animation локально. Неопубликованные треки (AnimationId = "") → nil, без предупреждений.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Anim = require(script.Parent.Parent:WaitForChild("Config"):WaitForChild("AnimationsConfig"))

local FOLDER_NAME = "Animations"

local AnimationLibrary = {}

-- Опубликован ли трек: "rbxassetid://<число>".
function AnimationLibrary.isPublished(def: Anim.Track?): boolean
	return def ~= nil and string.match(def.AnimationId, "^rbxassetid://%d+$") ~= nil
end

-- Описание трека по имени (циклы и действия в одном пространстве имён).
function AnimationLibrary.def(name: string): Anim.Track?
	return Anim.Loops[name] or Anim.Actions[name]
end

-- Описание с учётом Fallback: неопубликованный трек заменяется запасным (цепочкой, без циклов).
-- Возвращает (имя, описание) реально играющего трека или nil.
function AnimationLibrary.resolve(name: string): (string?, Anim.Track?)
	local seen = {}
	local current: string? = name
	while current and not seen[current] do
		seen[current] = true
		local def = AnimationLibrary.def(current)
		if not def then
			return nil, nil
		end
		if AnimationLibrary.isPublished(def) then
			return current, def
		end
		current = def.Fallback
	end
	return nil, nil
end

local localCache: { [string]: Animation } = {}

-- Animation для трека (без Fallback). nil — трек не опубликован.
function AnimationLibrary.get(name: string): Animation?
	local def = AnimationLibrary.def(name)
	if not def or not AnimationLibrary.isPublished(def) then
		return nil
	end
	local folder = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
	local shared = folder and folder:FindFirstChild(name)
	if shared and shared:IsA("Animation") and shared.AnimationId == def.AnimationId then
		return shared
	end
	local cached = localCache[name]
	if not cached then
		cached = Instance.new("Animation")
		cached.Name = name
		cached.AnimationId = def.AnimationId
		localCache[name] = cached
	end
	return cached
end

-- Все опубликованные Animation (для ContentProvider:PreloadAsync).
function AnimationLibrary.all(): { Animation }
	local list = {}
	for _, group in { Anim.Loops, Anim.Actions } do
		for name in group do
			local animation = AnimationLibrary.get(name)
			if animation then
				table.insert(list, animation)
			end
		end
	end
	return list
end

-- Имя трека по AnimationId (для реплицированных треков чужих игроков).
function AnimationLibrary.nameById(animationId: string): string?
	for _, group in { Anim.Actions, Anim.Loops } do
		for name, def in group do
			if def.AnimationId == animationId and animationId ~= "" then
				return name
			end
		end
	end
	return nil
end

-- Только сервер: папка ReplicatedStorage.Animations с Animation на каждый опубликованный трек.
function AnimationLibrary.build()
	assert(RunService:IsServer(), "AnimationLibrary.build вызывается на сервере")
	local folder = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = FOLDER_NAME
		folder.Parent = ReplicatedStorage
	end
	for _, group in { Anim.Loops, Anim.Actions } do
		for name, def in group do
			local existing = folder:FindFirstChild(name)
			if AnimationLibrary.isPublished(def) then
				local animation = if existing and existing:IsA("Animation")
					then existing
					else Instance.new("Animation")
				animation.Name = name
				animation.AnimationId = def.AnimationId
				animation:SetAttribute("Source", def.Source)
				animation.Parent = folder
			elseif existing then
				existing:Destroy()
			end
		end
	end
	return folder
end

return AnimationLibrary
