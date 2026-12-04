--!nonstrict
-- Инструмент генерации KeyframeSequence для R15 (Workspace.Rig) в Studio.
-- Используется скриптом studio_scripts/create_combat_pack.luau (Command Bar / execute_luau, режим Edit).
--
-- Оси Pose.CFrame = оси Attachment0 сустава = оси части: X — вправо, Y — вверх, Z — назад (вперёд = −Z).
-- Формат значений в спецификации клипа:
--   обычный сустав  {x, y, z}  → R(x,y,z) = Rz·Ry·Rx (градусы, X применяется первым)
--   локоть          {flex, twist} → Rx(flex)·Ry(twist); flex > 0 — сгиб
--   запястье        {x, z}
--   колено          {x}, x < 0 — сгиб (голень назад)
--   Root            {x, y, z} + RootPos = {x, y, z} (стады, в осях HumanoidRootPart)
-- Знаки: плечо X+ — рука вперёд/вверх, правое Z+ / левое Z− — в сторону от тела,
--        Y+ у поднятой вперёд руки — влево; Waist/Root Y+ — поворот влево, X− — наклон вперёд;
--        бедро X+ — вперёд; правое Z+ / левое Z− — в сторону.
-- Автоматика:
--   * бёдра получают Y −= Root.y, чтобы стопы не проворачивались вместе с тазом;
--   * стопа без явного угла выставляется параллельно земле (или под углом LFoot/RFoot);
--   * blade = {x,y,z} (направление клинка в осях HRP) → угол кисти подбирается перебором;
--   * ground ~= false → корпус опускается/поднимается так, чтобы нижняя стопа стояла на земле (+ lift).
-- Маркеры (Animation Events): clip.markers = { { "HitStart", 0.2 }, … } → KeyframeMarker в ключе с этим
-- временем (или в отдельном Keyframe без поз, если ключа нет). Игра слушает их через GetMarkerReachedSignal.

local Tools = {}

local rad, deg = math.rad, math.deg
local ServerStorage = game:GetService("ServerStorage")

local JOINTS = {
	{ key = "Root", part = "LowerTorso", parent = "HumanoidRootPart", joint = "Root" },
	{ key = "Waist", part = "UpperTorso", parent = "LowerTorso", joint = "Waist" },
	{ key = "Neck", part = "Head", parent = "UpperTorso", joint = "Neck" },
	{ key = "RShoulder", part = "RightUpperArm", parent = "UpperTorso", joint = "RightShoulder" },
	{ key = "RElbow", part = "RightLowerArm", parent = "RightUpperArm", joint = "RightElbow" },
	{ key = "RWrist", part = "RightHand", parent = "RightLowerArm", joint = "RightWrist" },
	{ key = "LShoulder", part = "LeftUpperArm", parent = "UpperTorso", joint = "LeftShoulder" },
	{ key = "LElbow", part = "LeftLowerArm", parent = "LeftUpperArm", joint = "LeftElbow" },
	{ key = "LWrist", part = "LeftHand", parent = "LeftLowerArm", joint = "LeftWrist" },
	{ key = "RHip", part = "RightUpperLeg", parent = "LowerTorso", joint = "RightHip" },
	{ key = "RKnee", part = "RightLowerLeg", parent = "RightUpperLeg", joint = "RightKnee" },
	{ key = "RAnkle", part = "RightFoot", parent = "RightLowerLeg", joint = "RightAnkle" },
	{ key = "LHip", part = "LeftUpperLeg", parent = "LowerTorso", joint = "LeftHip" },
	{ key = "LKnee", part = "LeftLowerLeg", parent = "LeftUpperLeg", joint = "LeftKnee" },
	{ key = "LAnkle", part = "LeftFoot", parent = "LeftLowerLeg", joint = "LeftAnkle" },
}
local BY_KEY = {}
for _, j in JOINTS do
	BY_KEY[j.key] = j
end

local BLADE_REACH = 3.6 -- от кисти до острия (как у SwordBuilder)
-- Поворот оружия в кисти (как SwordBuilder.gripFrame(look)): ось клинка = (кисть * gripRot).LookVector.
-- Задаётся паком перед T.build (коса: Look.Grip.Rotation). По умолчанию клинок вдоль кисти.
Tools.gripRot = CFrame.identity
local function gr(side)
	return if side == "L" then CFrame.identity else Tools.gripRot
end

function Tools.R(x, y, z)
	return CFrame.Angles(0, 0, rad(z or 0)) * CFrame.Angles(0, rad(y or 0), 0) * CFrame.Angles(rad(x or 0), 0, 0)
end
local R = Tools.R
local function elbow(flex, twist)
	return CFrame.Angles(rad(flex), 0, 0) * CFrame.Angles(0, rad(twist or 0), 0)
end
local function wrist(x, z)
	return CFrame.Angles(0, 0, rad(z or 0)) * CFrame.Angles(rad(x or 0), 0, 0)
end

-- Геометрия рига (attachment'ы суставов, размеры стоп).
local rigInfo
local function info()
	if rigInfo then
		return rigInfo
	end
	local rig = workspace:FindFirstChild("Rig")
	assert(rig, "нет Workspace.Rig")
	rigInfo = { a0 = {}, a1inv = {}, size = {} }
	for _, j in JOINTS do
		local part = rig:FindFirstChild(j.part)
		local c = part and part:FindFirstChild(j.joint)
		assert(c, "нет сустава " .. j.joint)
		rigInfo.a0[j.key] = c.Attachment0.CFrame
		rigInfo.a1inv[j.key] = c.Attachment1.CFrame:Inverse()
		rigInfo.size[j.part] = part.Size
	end
	return rigInfo
end

-- Прямая кинематика: HRP = identity, возвращает CFrame частей.
function Tools.fk(poseCF)
	local inf = info()
	local cf = { HumanoidRootPart = CFrame.identity }
	for _, j in JOINTS do
		cf[j.part] = cf[j.parent] * inf.a0[j.key] * (poseCF[j.key] or CFrame.identity) * inf.a1inv[j.key]
	end
	return cf
end

local function footMinY(cf)
	local inf = info()
	local m = math.huge
	for _, part in { "LeftFoot", "RightFoot" } do
		local s = inf.size[part] / 2
		for _, sx in { -1, 1 } do
			for _, sy in { -1, 1 } do
				for _, sz in { -1, 1 } do
					m = math.min(m, (cf[part] * Vector3.new(sx * s.X, sy * s.Y, sz * s.Z)).Y)
				end
			end
		end
	end
	return m
end

local restMin
local function groundY()
	if not restMin then
		restMin = footMinY(Tools.fk({}))
	end
	return restMin
end

local function bladeOf(cf)
	local hand = cf.RightHand
	local axis = (hand * Tools.gripRot).LookVector
	return hand.Position, axis, hand.Position + axis * (Tools.bladeReach or BLADE_REACH)
end

-- Точка внутри части (бокс, расширенный на e; e < 0 — сжатый).
local function inside(cf, size, point, e)
	local l = cf:PointToObjectSpace(point)
	return math.abs(l.X) < size.X / 2 + e and math.abs(l.Y) < size.Y / 2 + e and math.abs(l.Z) < size.Z / 2 + e
end

-- Длина оружия за кистью (навершие / древко косы), для проверки пересечений.
Tools.gripBack = 0.8

-- Проверки стандарта стоек/блоков (clip.checks = true): опора, баланс, пересечения, высота рук.
-- Возвращает список предупреждений.
local function standardChecks(clip, cf, p)
	local inf = info()
	local warn = {}
	local g = groundY()
	-- Опора: обе стопы на земле.
	for _, side in { "Left", "Right" } do
		local foot = cf[side .. "Foot"]
		local s = inf.size[side .. "Foot"] / 2
		local m = math.huge
		for _, sx in { -1, 1 } do
			for _, sz in { -1, 1 } do
				m = math.min(m, (foot * Vector3.new(sx * s.X, -s.Y, sz * s.Z)).Y)
			end
		end
		if m - g > 0.1 then
			table.insert(warn, ("%sFoot висит %.2f"):format(side, m - g))
		end
		-- Нога уведена назад/вперёд относительно таза.
		local dz = foot.Position.Z - cf.LowerTorso.Position.Z
		if dz > 0.85 then
			table.insert(warn, ("%sFoot уведена назад %.2f"):format(side, dz))
		elseif dz < -1.4 then
			table.insert(warn, ("%sFoot слишком вперёд %.2f"):format(side, -dz))
		end
	end
	for _, side in { "L", "R" } do
		local kn = p[side .. "Knee"] and p[side .. "Knee"][1] or 0
		if kn > -5 then
			table.insert(warn, side .. "Knee прямое (" .. kn .. ")")
		elseif kn < -75 then
			table.insert(warn, side .. "Knee слишком согнуто (" .. kn .. ")")
		end
	end
	-- Баланс: голова и грудь над опорой.
	local mid = (cf.LeftFoot.Position + cf.RightFoot.Position) / 2
	local lean = cf.Head.Position.Z - mid.Z
	if lean < -0.75 then
		table.insert(warn, ("корпус завален вперёд %.2f"):format(-lean))
	elseif lean > 0.45 then
		table.insert(warn, ("корпус завален назад %.2f"):format(lean))
	end
	-- Руки: кисти и предплечья не в торсе/голове.
	local body = { "UpperTorso", "LowerTorso", "Head" }
	for _, part in { "RightHand", "LeftHand", "RightLowerArm", "LeftLowerArm" } do
		local pc, ps = cf[part], inf.size[part] / 2 * 0.6
		-- Предплечье — по оси (толщина блочной руки даёт только касание), кисть — по углам.
		local probes = if part:find("Hand")
			then { Vector3.zero, Vector3.new(ps.X, ps.Y, 0), Vector3.new(-ps.X, -ps.Y, 0), Vector3.new(0, ps.Y, ps.Z), Vector3.new(0, -ps.Y, -ps.Z) }
			else { Vector3.zero, Vector3.new(0, ps.Y, 0), Vector3.new(0, -ps.Y, 0) }
		for _, off in probes do
			local pt = pc * off
			local hit
			for _, b in body do
				if inside(cf[b], inf.size[b], pt, if b == "Head" then 0.1 else -0.08) then
					hit = b
					break
				end
			end
			if hit then
				table.insert(warn, part .. " в " .. hit)
				break
			end
		end
	end
	-- Кисти не у лица/подбородка, свободная рука не за спиной.
	local head = cf.Head.Position
	for _, part in { "RightHand", "LeftHand" } do
		if (cf[part].Position - head).Magnitude < 1.15 then
			table.insert(warn, ("%s у лица %.2f"):format(part, (cf[part].Position - head).Magnitude))
		end
	end
	local back = cf.UpperTorso:PointToObjectSpace(cf.LeftHand.Position).Z
	if back > 0.35 then
		table.insert(warn, ("LeftHand за спиной %.2f"):format(back))
	end
	-- Блок: хват на уровне пояса / собранной позиции (не выше середины груди).
	if clip.handsLow then
		local limit = cf.UpperTorso.Position.Y + 0.1
		if cf.RightHand.Position.Y > limit then
			table.insert(warn, ("RightHand выше пояса/груди на %.2f"):format(cf.RightHand.Position.Y - limit))
		end
	end
	-- Оружие не проходит сквозь голову/шею/торс (кроме зоны хвата).
	local hand, axis = cf.RightHand.Position, (cf.RightHand * Tools.gripRot).LookVector
	local reach = Tools.bladeReach or BLADE_REACH
	for i = -10, 20 do
		local d = if i < 0 then Tools.gripBack * i / 10 else reach * i / 20
		if math.abs(d) > 0.35 then
			local pt = hand + axis * d
			for _, b in body do
				if inside(cf[b], inf.size[b], pt, if b == "Head" then 0.25 else 0) then
					table.insert(warn, ("оружие сквозь %s (%.1f от кисти)"):format(b, d))
					return warn
				end
			end
		end
	end
	return warn
end

-- Спецификация ключа → таблица CFrame по суставам (без кисти с blade и без заземления).
local function poseCFrames(p)
	local out = {}
	local rootYaw = p.Root and p.Root[2] or 0
	for key, v in p do
		if not BY_KEY[key] then
			continue
		end
		if key == "Root" then
			local pos = p.RootPos or { 0, 0, 0 }
			out.Root = CFrame.new(pos[1], pos[2], pos[3]) * R(v[1], v[2], v[3])
		elseif key == "RElbow" or key == "LElbow" then
			out[key] = elbow(v[1], v[2])
		elseif key == "RWrist" or key == "LWrist" then
			out[key] = wrist(v[1], v[2])
		elseif key == "RKnee" or key == "LKnee" then
			out[key] = R(v[1], 0, 0)
		elseif key == "RHip" or key == "LHip" then
			out[key] = R(v[1], (v[2] or 0) - (if p.NoHipCounter then 0 else rootYaw), v[3])
		else
			out[key] = R(v[1], v[2], v[3])
		end
	end
	-- Стопы параллельно земле (или под заданным углом), если угол не задан явно.
	for _, side in { "L", "R" } do
		local ankle = side .. "Ankle"
		if not p[ankle] and p[side .. "Hip"] then
			local target = p[side .. "Foot"] or 0
			local sum = (p.Root and p.Root[1] or 0) + p[side .. "Hip"][1] + (p[side .. "Knee"] and p[side .. "Knee"][1] or 0)
			out[ankle] = R(math.clamp(target - sum, -50, 50), 0, 0)
		end
	end
	return out
end

local function solveWrist(out, target, side)
	side = side or "R"
	local inf = info()
	local cf = Tools.fk(out)
	local la = cf[if side == "R" then "RightLowerArm" else "LeftLowerArm"]
	local a0, a1inv = inf.a0[side .. "Wrist"], inf.a1inv[side .. "Wrist"]
	target = target.Unit
	local function cost(x, z)
		local dir = (la * a0 * wrist(x, z) * a1inv * gr(side)).LookVector
		return math.acos(math.clamp(dir:Dot(target), -1, 1)) + (math.abs(x) + math.abs(z)) * 0.0015
	end
	local bx, bz, best = 0, 0, math.huge
	for x = -80, 80, 5 do
		for z = -80, 80, 5 do
			local c = cost(x, z)
			if c < best then
				bx, bz, best = x, z, c
			end
		end
	end
	for x = bx - 5, bx + 5 do
		for z = bz - 5, bz + 5 do
			if math.abs(x) <= 80 and math.abs(z) <= 80 then
				local c = cost(x, z)
				if c < best then
					bx, bz, best = x, z, c
				end
			end
		end
	end
	local dir = (la * a0 * wrist(bx, bz) * a1inv * gr(side)).LookVector
	return bx, bz, deg(math.acos(math.clamp(dir:Dot(target), -1, 1)))
end

-- Подбор плеча и локтя под точку кисти hand = {r, u, f} (оси HRP: вправо, вверх, вперёд)
-- и, если задан, клинок blade. prev — параметры руки прошлого ключа (штраф за скачок).
local function solveArm(p, side, hand, blade, prev, wide)
	local inf = info()
	local S, E, W = side .. "Shoulder", side .. "Elbow", side .. "Wrist"
	local sgn = if side == "R" then 1 else -1
	local bodyCf = Tools.fk(poseCFrames(p))
	local ut = bodyCf.UpperTorso
	local function inBody(pt)
		for _, b in { "UpperTorso", "LowerTorso", "Head" } do
			if inside(bodyCf[b], inf.size[b], pt, if b == "Head" then 0.15 else -0.05) then
				return true
			end
		end
		return false
	end
	local target = Vector3.new(hand[1], hand[2], -hand[3])
	if hand.torso then
		-- Точка в осях торса (от центра UpperTorso): удобно для поз с наклоном корпуса.
		target = ut * target
	end
	local bladeDir = blade and Vector3.new(blade[1], blade[2], blade[3]).Unit
	local cands = {}
	local n = 0
	local minD = math.huge
	local limit = 0.3
	for pass = 1, 2 do
	for sx = -40, 170, 10 do
		-- wide: рука может уйти поперёк груди (левая кисть на рукояти двуручника).
		for sy = -30, if wide then 100 else 70, 10 do
			for sz = if wide then -50 else -10, 40, 10 do
				local ua = ut * inf.a0[S] * R(sx, sgn * sy, sgn * sz) * inf.a1inv[S]
				for ef = 0, 140, 10 do
					for et = -110, 70, 15 do
						local la = ua * inf.a0[E] * elbow(ef, sgn * et) * inf.a1inv[E]
						local h = la * inf.a0[W] * inf.a1inv[W]
						local d = (h.Position - target).Magnitude
						minD = math.min(minD, d)
						if d < limit then
							local jump = 0
							if prev then
								jump = (math.abs(sx - prev[1]) + math.abs(sy - prev[2]) + math.abs(sz - prev[3]) + math.abs(ef - prev[4]) + math.abs(et - prev[5])) * 0.02
							end
							local clash = (if inBody(la.Position) then 4 else 0) + (if inBody(h.Position) then 4 else 0)
								+ (if inBody(la.Position:Lerp(h.Position, 0.5)) then 2 else 0)
							table.insert(cands, { sx, sy, sz, ef, et, d = d, la = la, pre = d * 15 + jump + math.abs(et) * 0.02 + clash })
						end
					end
				end
			end
		end
		n += 1
		if n % 4 == 0 then
			task.wait()
		end
	end
	if #cands > 0 then
		break
	end
	-- Точка вне досягаемости: берём ближайшие позы.
	limit = minD + 0.2
	end
	local miss = if minD > 0.3 then minD else nil
	table.sort(cands, function(a, b)
		return a.pre < b.pre
	end)
	local best, bestCost = cands[1], math.huge
	if bladeDir then
		for i = 1, math.min(80, #cands) do
			local c = cands[i]
			local wc = math.huge
			for wx = -70, 70, 14 do
				for wz = -70, 70, 14 do
					local dir = (c.la * inf.a0[W] * wrist(wx, wz) * inf.a1inv[W] * gr(side)).LookVector
					local cc = deg(math.acos(math.clamp(dir:Dot(bladeDir), -1, 1))) + (math.abs(wx) + math.abs(wz)) * 0.1
					wc = math.min(wc, cc)
				end
			end
			local total = c.pre + wc
			if total < bestCost then
				best, bestCost = c, total
			end
		end
	end
	p[S] = { best[1], sgn * best[2], sgn * best[3] }
	p[E] = { best[4], sgn * best[5] }
	return { best[1], best[2], best[3], best[4], best[5] }, miss
end

-- Полная поза ключа: CFrame суставов + отчёт.
local function resolveKey(clip, k, state)
	local p = table.clone(clip.base or {})
	for key, v in k.pose or {} do
		p[key] = v
	end
	local rep = { t = k.t, warn = {} }
	-- Сначала заземление (ноги от рук не зависят), чтобы точки кистей считались от итогового корпуса.
	-- Обе стопы на полу (clip.checks): выравниваем высоту стоп сгибом коленей (висящая нога
	-- разгибается, а если некуда — опорная сгибается сильнее), потом общее заземление.
	if clip.checks and k.ground ~= false and k.lift == nil then
		local inf = info()
		local function footLow(cf, side)
			local foot, s = cf[side .. "Foot"], inf.size[side .. "Foot"] / 2
			local m = math.huge
			for _, sx in { -1, 1 } do
				for _, sz in { -1, 1 } do
					m = math.min(m, (foot * Vector3.new(sx * s.X, -s.Y, sz * s.Z)).Y)
				end
			end
			return m
		end
		for _ = 1, 60 do
			local cf = Tools.fk(poseCFrames(p))
			local l, r = footLow(cf, "Left"), footLow(cf, "Right")
			if math.abs(l - r) < 0.03 then
				break
			end
			local high, low = if l > r then "L" else "R", if l > r then "R" else "L"
			local hk = p[high .. "Knee"] and p[high .. "Knee"][1] or 0
			if hk < -8 then
				p[high .. "Knee"] = { hk + 1 }
			else
				local lk = p[low .. "Knee"] and p[low .. "Knee"][1] or 0
				p[low .. "Knee"] = { lk - 1 }
			end
		end
	end
	if k.ground ~= false and clip.ground ~= false then
		local delta = groundY() + (k.lift or 0) - footMinY(Tools.fk(poseCFrames(p)))
		local pos = p.RootPos or { 0, 0, 0 }
		p.RootPos = { pos[1], pos[2] + delta, pos[3] }
	end
	if k.handT then
		k.hand = { k.handT[1], k.handT[2], k.handT[3], torso = true }
	end
	if k.hand then
		local miss
		state.R, miss = solveArm(p, "R", k.hand, k.blade, state.R, k.wide)
		rep.arm = state.R
		if miss then
			table.insert(rep.warn, ("кисть не дотянулась на %.2f"):format(miss))
		end
	elseif p.RShoulder and p.RElbow then
		state.R = { p.RShoulder[1], p.RShoulder[2], p.RShoulder[3], p.RElbow[1], p.RElbow[2] or 0 }
	end
	if k.lhand then
		state.L = solveArm(p, "L", k.lhand, nil, state.L)
	end
	local out = poseCFrames(p)
	if k.blade then
		local x, z, err = solveWrist(out, Vector3.new(k.blade[1], k.blade[2], k.blade[3]))
		out.RWrist = wrist(x, z)
		p.RWrist = { x, z }
		rep.wrist = { x, z }
		rep.bladeErr = err
		if err > 12 then
			table.insert(rep.warn, ("клинок мимо цели на %.0f°"):format(err))
		end
	end
	-- Двуручный хват: левая кисть на рукояти, на k.twoHand стад от правой к навершию,
	-- и смотрит вдоль клинка (кисти держат одну рукоять).
	if k.twoHand then
		local rh = Tools.fk(out).RightHand
		local axis = (rh * Tools.gripRot).LookVector
		local grip = rh.Position - axis * k.twoHand
		state.L = solveArm(p, "L", { grip.X, grip.Y, -grip.Z }, { axis.X, axis.Y, axis.Z }, state.L, true)
		local o2 = poseCFrames(p)
		out.LShoulder, out.LElbow = o2.LShoulder, o2.LElbow
		local x, z, err = solveWrist(out, axis, "L")
		out.LWrist = wrist(x, z)
		p.LWrist = { x, z }
		local gap = (Tools.fk(out).LeftHand.Position - grip).Magnitude
		rep.gap = gap
		if gap > 0.25 then
			table.insert(rep.warn, ("левая кисть мимо рукояти на %.2f"):format(gap))
		end
		if err > 20 then
			table.insert(rep.warn, ("левая кисть повёрнута мимо клинка на %.0f°"):format(err))
		end
	end
	-- Проверки «без выворота».
	for _, side in { "R", "L" } do
		local e = p[side .. "Elbow"]
		if e and (e[1] < -2 or e[1] > 150) then
			table.insert(rep.warn, side .. "Elbow сгиб " .. e[1])
		end
		local kn = p[side .. "Knee"]
		if kn and (kn[1] > 2 or kn[1] < -150) then
			table.insert(rep.warn, side .. "Knee сгиб " .. kn[1])
		end
		local w = p[side .. "Wrist"]
		if w and (math.abs(w[1]) > 80 or math.abs(w[2] or 0) > 80) then
			table.insert(rep.warn, side .. "Wrist " .. w[1] .. "," .. (w[2] or 0))
		end
	end
	local cf = Tools.fk(out)
	local hand, _, tip = bladeOf(cf)
	rep.hand, rep.tip = hand, tip
	rep.feet = footMinY(cf) - groundY()
	rep.rootY = p.RootPos and p.RootPos[2] or 0
	if tip.Y < groundY() + 0.15 then
		table.insert(rep.warn, ("остриё в земле (%.2f)"):format(tip.Y - groundY()))
	end
	if clip.checks then
		for _, w in standardChecks(clip, cf, p) do
			table.insert(rep.warn, w)
		end
	end
	return out, rep
end

-- Проверка промежуточных кадров (линейная интерполяция поз между ключами).
local function sweep(clip, resolved)
	local res = { tipMin = math.huge, handBackMax = -math.huge, kneeUp = false }
	for i = 1, #resolved - 1 do
		local a, b = resolved[i], resolved[i + 1]
		for s = 0, 8 do
			local alpha = s / 8
			local mix = {}
			for key in BY_KEY do
				local ca, cb = a[key] or CFrame.identity, b[key] or CFrame.identity
				mix[key] = ca:Lerp(cb, alpha)
			end
			local cf = Tools.fk(mix)
			local hand, _, tip = bladeOf(cf)
			res.tipMin = math.min(res.tipMin, tip.Y - groundY())
			res.handBackMax = math.max(res.handBackMax, hand.Z)
		end
	end
	return res
end

-- Добавить маркеры { {имя, время}, … } в KeyframeSequence (старые маркеры с теми же именами удаляются).
function Tools.addMarkers(kfs: KeyframeSequence, markers)
	local names = {}
	for _, m in markers do
		names[m[1]] = true
	end
	for _, kf in kfs:GetKeyframes() do
		for _, mk in kf:GetMarkers() do
			if names[mk.Name] then
				mk:Destroy()
			end
		end
		if kf.Name:sub(1, 6) == "Event_" and #kf:GetChildren() == 0 then
			kf:Destroy()
		end
	end
	for _, m in markers do
		local name, t = m[1], m[2]
		local target
		for _, kf in kfs:GetKeyframes() do
			if math.abs(kf.Time - t) < 1e-3 then
				target = kf
				break
			end
		end
		if not target then
			-- Ключ без поз: интерполяция поз его не замечает, он нужен только как носитель события.
			target = Instance.new("Keyframe")
			target.Name = "Event_" .. name
			target.Time = t
			target.Parent = kfs
		end
		local mk = Instance.new("KeyframeMarker")
		mk.Name = name
		mk.Value = ""
		mk.Parent = target
	end
end

-- Копия в ServerStorage.RBX_ANIMSAVES.Rig — оттуда её открывает Animation Editor (… → Load).
function Tools.saveForEditor(kfs: KeyframeSequence)
	local saves = ServerStorage:FindFirstChild("RBX_ANIMSAVES") or Instance.new("Model")
	saves.Name = "RBX_ANIMSAVES"
	saves.Parent = ServerStorage
	local rigSaves = saves:FindFirstChild("Rig") or Instance.new("ObjectValue")
	rigSaves.Name = "Rig"
	if rigSaves:IsA("ObjectValue") then
		rigSaves.Value = workspace:FindFirstChild("Rig")
	end
	rigSaves.Parent = saves
	local old = rigSaves:FindFirstChild(kfs.Name)
	if old then
		old:Destroy()
	end
	kfs:Clone().Parent = rigSaves
end

local function folder()
	local f = ServerStorage:FindFirstChild("GeneratedAnimations") or Instance.new("Folder")
	f.Name = "GeneratedAnimations"
	f.Parent = ServerStorage
	return f
end

-- Построить KeyframeSequence по спецификации и положить в ServerStorage.GeneratedAnimations.
function Tools.build(clip)
	local kfs = Instance.new("KeyframeSequence")
	kfs.Name = clip.name
	kfs.Priority = clip.priority
	kfs.Loop = clip.loop == true
	local resolved, reports, state = {}, {}, {}
	for _, k in clip.keys do
		local out, rep
		if k.copy then
			-- Точная копия другого ключа (бесшовный цикл).
			out = resolved[k.copy]
			rep = table.clone(reports[k.copy])
			rep.t = k.t
		else
			out, rep = resolveKey(clip, k, state)
		end
		table.insert(resolved, out)
		table.insert(reports, rep)
		local kf = Instance.new("Keyframe")
		kf.Name = k.name or ("t" .. k.t)
		kf.Time = k.t
		local poses = {}
		local function pose(partName, parentInst, key)
			local ps = Instance.new("Pose")
			ps.Name = partName
			ps.CFrame = key and out[key] or CFrame.identity
			ps.Weight = if key and out[key] then 1 else 0
			ps.EasingStyle = k.style or Enum.PoseEasingStyle.Cubic
			ps.EasingDirection = k.dir or Enum.PoseEasingDirection.InOut
			ps.Parent = parentInst
			poses[partName] = ps
			return ps
		end
		pose("HumanoidRootPart", kf, nil)
		for _, j in JOINTS do
			pose(j.part, poses[j.parent], j.key)
		end
		kf.Parent = kfs
	end
	if clip.markers then
		Tools.addMarkers(kfs, clip.markers)
	end
	local f = folder()
	local old = f:FindFirstChild(clip.name)
	if old then
		old:Destroy()
	end
	kfs.Parent = f

	local markerText = {}
	for _, m in clip.markers or {} do
		table.insert(markerText, ("%s@%.2f"):format(m[1], m[2]))
	end
	local lines = { ("%s: %d ключей, %.2f с, %s, loop=%s%s"):format(clip.name, #clip.keys, clip.keys[#clip.keys].t, clip.priority.Name, tostring(kfs.Loop),
		if #markerText > 0 then ", маркеры " .. table.concat(markerText, " ") else "") }
	for _, r in reports do
		local s = ("  t=%.2f кисть(r,u,f)=(%.1f,%.1f,%.1f) остриё=(%.1f,%.1f,%.1f) стопы=%+.2f rootY=%+.2f"):format(
			r.t, r.hand.X, r.hand.Y, -r.hand.Z, r.tip.X, r.tip.Y - groundY(), -r.tip.Z, r.feet, r.rootY)
		if r.arm then
			s ..= (" плечо=(%d,%d,%d) локоть=(%d,%d)"):format(r.arm[1], r.arm[2], r.arm[3], r.arm[4], r.arm[5])
		end
		if r.wrist then
			s ..= (" кисть=(%d,%d) err=%.0f°"):format(r.wrist[1], r.wrist[2], r.bladeErr)
		end
		if r.gap then
			s ..= (" левая→рукоять %.2f"):format(r.gap)
		end
		if #r.warn > 0 then
			s ..= " ⚠ " .. table.concat(r.warn, "; ")
		end
		table.insert(lines, s)
	end
	local sw = sweep(clip, resolved)
	table.insert(lines, ("  между ключами: остриё мин. над землёй %.2f, кисть макс. назад %.2f (Z>0 = за спиной)"):format(sw.tipMin, sw.handBackMax))
	return kfs, table.concat(lines, "\n")
end

-- Предпросмотр на копии рига (с мечом) в момент t; возвращает позицию для камеры.
function Tools.preview(name, t, offset)
	local KSP = game:GetService("KeyframeSequenceProvider")
	local kfs = folder():FindFirstChild(name)
	assert(kfs, "нет " .. name)
	local rig = workspace:FindFirstChild("_PackPreview")
	if not rig then
		rig = workspace.Rig:Clone()
		rig.Name = "_PackPreview"
		for _, d in rig:GetDescendants() do
			if d:IsA("AnimationConstraint") then
				d.Transform = CFrame.identity
			elseif d:IsA("BaseScript") then
				d:Destroy()
			end
		end
		rig.Parent = workspace
		rig:PivotTo(workspace.Rig:GetPivot() * CFrame.new(offset or 8, 0, 0))
		rig.HumanoidRootPart.Anchored = true
		local hand = rig.RightHand
		local blade = Instance.new("Part")
		blade.Name = "PreviewBlade"
		blade.Size = Vector3.new(0.12, 0.3, 3.4)
		blade.Color = Color3.fromRGB(220, 225, 235)
		blade.Material = Enum.Material.Metal
		blade.CanCollide = false
		blade.Massless = true
		blade.CFrame = hand.CFrame * CFrame.new(0, -0.15, -1.9)
		local w = Instance.new("WeldConstraint")
		w.Part0, w.Part1 = hand, blade
		w.Parent = blade
		blade.Parent = rig
	end
	local animator = rig.Humanoid.Animator
	local id = KSP:RegisterKeyframeSequence(kfs)
	local track
	for _, tr in animator:GetPlayingAnimationTracks() do
		if tr.Animation and tr.Animation.AnimationId == id then
			track = tr
		else
			tr:Stop(0)
		end
	end
	if not track then
		local anim = Instance.new("Animation")
		anim.Name = name
		anim.AnimationId = id
		track = animator:LoadAnimation(anim)
		track:Play(0)
		local t0 = os.clock()
		while track.Length == 0 and os.clock() - t0 < 3 do
			task.wait(0.05)
			animator:StepAnimations(0)
		end
	end
	track.TimePosition = t
	animator:StepAnimations(0)
	return rig.HumanoidRootPart.CFrame
end

function Tools.cleanup()
	local p = workspace:FindFirstChild("_PackPreview")
	if p then
		p:Destroy()
	end
end

return Tools
