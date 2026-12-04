--!strict

-- Раскладка пака моделей стартового города («Город Начал») по расширенной карте.
-- Собирает и ставит всё src/server/Tools/TownBuilder.luau (см. коды_документация.md, раздел 16).
--
-- Координаты: x/z в стадах мира, высоту берёт рейкаст в землю (Terrain).
-- Facing — куда смотрит фасад модели (дверь, прилавок, фонарь):
--   0 — на север (−Z, к башне), 180 — на юг, 90 — на запад (−X), −90 — на восток (+X).
-- Модели: House1, House2, StreetLamp, Brazier, Crate, Barrel, Bench, MarketStall —
--   меши из Blender (blender_scripts/town_pack.py → ассет из Config/TownPackAsset);
--   Tree — клон существующего World.SafeZone.Decor.Tree.

export type Placement = {
	Model: string,
	X: number,
	Z: number,
	Facing: number?,
	Name: string?,
}

export type Rect = { number } -- { x0, z0, x1, z1 }

local RunService = game:GetService("RunService")
local hubModule =
	game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("Hub")
local Hub =
	require(if RunService:IsStudio() and not RunService:IsRunning() then hubModule:Clone() else hubModule)

local TownPack = {}

-- Куда ставить: workspace.<путь>. Папка пересоздаётся при каждой сборке.
TownPack.FolderPath = { "World", "SafeZone", "TownPack" }

-- Насколько утопить основание в землю (убирает щели на неровностях рельефа).
TownPack.Sink = 0.15

-- Рельеф (TownBuilder.build({ terrain = true })): идемпотентно.
TownPack.Terrain = {
	GroundY = 2, -- уровень площади
	Flatten = {} :: { Rect }, -- террейна больше нет (раздел 19)
	-- мостовые хаба (проспекты): крупные модели не должны на них залезать
	Streets = {
		{ -6, -77, 6, -20 }, -- к главным воротам
		{ -6, 60, 6, 82 }, -- к гильдии
	} :: { Rect },
	Paths = {} :: { Rect },
}

-- Свет и огонь, которые добавляются к шаблонам (по ключу материала меша).
TownPack.Lights = {
	StreetLamp = {
		Mesh = "GlowWarm",
		Light = { Range = 20, Brightness = 1.6, Color = Color3.fromRGB(255, 196, 128) },
	},
	Brazier = {
		Mesh = "GlowForge",
		Light = { Range = 16, Brightness = 2, Color = Color3.fromRGB(255, 150, 80) },
		Fire = {
			Size = 5,
			Heat = 6,
			Color = Color3.fromRGB(255, 140, 60),
			SecondaryColor = Color3.fromRGB(255, 220, 120),
		},
	},
}

-- Ключи материалов без коллизии (стекло, свечение, ткань навесов не мешает бою под ними).
TownPack.NoCollide = { WindowGlass = true, GlowWarm = true, GlowForge = true }

local P = {} :: { Placement }
local function put(model: string, x: number, z: number, facing: number?, name: string?)
	table.insert(P, { Model = model, X = x, Z = z, Facing = facing or 0, Name = name })
end
-- По кругу хаба: r, θ (Config/Hub), lx — сдвиг вдоль окружности, a — доворот от «лицом к центру».
local function ring(model: string, r: number, th: number, lx: number?, a: number?, name: string?)
	local p = Hub.at(r, th, lx or 0, 0)
	put(model, p.X, p.Y, Hub.facing(th, a), name)
end

-- Дома: кольцо у стены, фасадом к центру (фонари и мощёные проспекты между ними).
local houses = { 18, 72, 110, 133, 156, 204, 227, 250, 288, 342 }
for i, th in houses do
	ring(if i % 2 == 1 then "House1" else "House2", 73, th, 0, 0, "House_" .. th)
end

-- Жаровни у главных ворот изнутри (боковых ворот больше нет)
ring("Brazier", 83, 0, -11)
ring("Brazier", 83, 0, 11)

-- Скамьи: площадь (лицом к фонтану), вдоль проспектов, у гильдии
for _, th in { 45, 135, 225, 315 } do
	ring("Bench", 20.5, th)
end
ring("Bench", 58, 0, -9, -90)
ring("Bench", 58, 0, 9, 90)
ring("Bench", 66, 180, -5)
ring("Bench", 66, 180, 5)

-- Бочки и ящики: кластеры у зон и перед промежутками между домами
local function cluster(r: number, th: number, lx: number?)
	local p = Hub.at(r, th, lx or 0, 0)
	local f = Hub.facing(th)
	put("Crate", p.X, p.Y, f)
	local q = Hub.at(r, th, (lx or 0) + 3.4, 0.6)
	put("Barrel", q.X, q.Y, 0)
	local w = Hub.at(r + 3.2, th, (lx or 0) + 1.2, 0)
	put("Crate", w.X, w.Y, f + 25)
end
cluster(71, 315, 12) -- рынок
cluster(66, 45, -17) -- кузня
cluster(66, 180, -14) -- гильдия
cluster(66, 180, 11)
for _, th in { 121, 145, 215, 239 } do
	cluster(60, th)
end

-- Деревья на газонах между кольцом и домами (клумбы у площади ставит HubBuilder)
for _, th in { 68, 112, 155, 205, 248, 292 } do
	ring("Tree", 54, th)
end
-- на месте бывших восточных/западных ворот: деревья у стены
for _, th in { 90, 270 } do
	ring("Tree", 78, th, -11)
	ring("Tree", 78, th, 11)
end

TownPack.Placements = P

return TownPack
