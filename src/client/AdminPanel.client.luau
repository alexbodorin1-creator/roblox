--!nonstrict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Admin = require(Shared:WaitForChild("Config"):WaitForChild("Admin"))

local started = false

local function start()
	if started then
		return
	end

	started = true

	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local remote = remotes:WaitForChild(Admin.RemoteName)
	local adminFolder = script.Parent:WaitForChild("Admin")
	local Panel = require(adminFolder:WaitForChild("Panel"))

	Panel.new(player, remote)
end

local function check()
	if player:GetAttribute(Admin.AttributeName) == true then
		start()
	end
end

check()
player:GetAttributeChangedSignal(Admin.AttributeName):Connect(check)
