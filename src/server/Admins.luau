--!strict

local Admins = {}

local DEVELOPER_IDS: { [number]: true } = {
	[474079740] = true,
	[861917278] = true,
}

function Admins.isDeveloper(userId: number): boolean
	return DEVELOPER_IDS[userId] == true
end

return Admins
