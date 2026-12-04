--!strict
-- СГЕНЕРИРОВАНО blender_scripts/town_pack.py — не править вручную.
-- Габариты моделей пака в стадах (оси Roblox): Size = (ширина X, высота Y, глубина Z).
-- Center — центр габарита относительно точки опоры (центр основания, y = 0).
-- Лицевая сторона каждой модели смотрит в −Z (вперёд в Roblox).

return {
	House1 = {
		Size = Vector3.new(18.60, 19.30, 18.70),
		Center = Vector3.new(-0.00, 9.65, -0.35),
		Meshes = {
			"Brass",
			"CityStone",
			"CityStoneDark",
			"DarkWood",
			"Plaster",
			"RoofRed",
			"WarmWood",
			"WindowGlass",
		},
	},
	House2 = {
		Size = Vector3.new(17.37, 22.90, 18.92),
		Center = Vector3.new(-0.01, 11.45, -1.76),
		Meshes = {
			"Brass",
			"CityStone",
			"CityStoneDark",
			"ClothGreen",
			"DarkWood",
			"ForgedMetal",
			"Plaster",
			"RoofSlate",
			"WarmWood",
			"WindowGlass",
		},
	},
	StreetLamp = {
		Size = Vector3.new(1.80, 10.85, 3.65),
		Center = Vector3.new(-0.00, 5.43, -0.93),
		Meshes = { "CityStoneDark", "ForgedMetal", "GlowWarm" },
	},
	Brazier = {
		Size = Vector3.new(3.14, 4.05, 3.30),
		Center = Vector3.new(-0.00, 2.03, 0.00),
		Meshes = { "CityStone", "CityStoneDark", "ForgedMetal", "GlowForge" },
	},
	Crate = {
		Size = Vector3.new(3.23, 3.00, 3.23),
		Center = Vector3.new(-0.06, 1.50, -0.07),
		Meshes = { "DarkWood", "WoodPlanks" },
	},
	Barrel = {
		Size = Vector3.new(2.86, 3.50, 2.86),
		Center = Vector3.new(-0.00, 1.75, 0.00),
		Meshes = { "DarkWood", "ForgedMetal", "WarmWood" },
	},
	Bench = {
		Size = Vector3.new(6.00, 4.35, 1.78),
		Center = Vector3.new(-0.00, 2.17, 0.04),
		Meshes = { "CityStone", "DarkWood", "WarmWood" },
	},
	MarketStall = {
		Size = Vector3.new(8.80, 8.61, 5.23),
		Center = Vector3.new(-0.00, 4.30, -0.05),
		Meshes = { "Brass", "ClothRust", "DarkWood", "Plaster", "WarmWood", "WoodPlanks" },
	},
}
