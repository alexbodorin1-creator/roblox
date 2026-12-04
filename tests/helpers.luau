--!strict

local Helpers = {}

function Helpers.equal(actual: any, expected: any, label: string)
	if actual ~= expected then
		error(
			("%s: ожидалось %s, получено %s"):format(
				label,
				tostring(expected),
				tostring(actual)
			),
			2
		)
	end
end

function Helpers.truthy(value: any, label: string)
	if not value then
		error(("%s: ожидалось истинное значение"):format(label), 2)
	end
end

function Helpers.nilValue(value: any, label: string)
	if value ~= nil then
		error(("%s: ожидалось nil, получено %s"):format(label, tostring(value)), 2)
	end
end

return Helpers
