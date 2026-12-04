--!strict

-- Геометрия хитбоксов ближнего боя. Используется сервером (авторитетно)
-- и клиентом (только для автонаведения/предсказания VFX).

local Hitbox = {}

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

-- Горизонтальное направление единичной длины или nil, если вектор вырожден.
function Hitbox.flatUnit(v: Vector3): Vector3?
	local f = flat(v)
	if f.Magnitude < 1e-3 then
		return nil
	end
	return f.Unit
end

-- Попадает ли точка target в горизонтальный конус от origin.
-- angleDeg — полный угол конуса.
function Hitbox.inCone(
	origin: Vector3,
	forward: Vector3,
	target: Vector3,
	range: number,
	angleDeg: number
): boolean
	local offset = flat(target - origin)
	local distance = offset.Magnitude
	if distance > range then
		return false
	end
	-- Цель вплотную — считаем попаданием при любом угле.
	if distance < 1 then
		return true
	end

	local dir = Hitbox.flatUnit(forward)
	if not dir then
		return false
	end

	local cosHalf = math.cos(math.rad(angleDeg / 2))
	return offset.Unit:Dot(dir) >= cosHalf
end

-- Угол между двумя горизонтальными направлениями, градусы.
function Hitbox.angleBetween(a: Vector3, b: Vector3): number
	local ua, ub = Hitbox.flatUnit(a), Hitbox.flatUnit(b)
	if not ua or not ub then
		return 180
	end
	return math.deg(math.acos(math.clamp(ua:Dot(ub), -1, 1)))
end

return Hitbox
