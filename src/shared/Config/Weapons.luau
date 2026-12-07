--!strict

-- Каталог оружия. Все клинки — одноручные мечи (общие анимации комбо из 3 ударов).
-- Цена и продажа — в Config/Shop; здесь только боевые статы и внешний вид.

export type ComboHit = {
	Damage: number,
	Poise: number, -- урон по стойке цели
	StaminaCost: number,
	Recovery: number, -- пауза до следующего удара
	HitDelay: number?, -- через сколько секунд после запроса сервер наносит урон (замах тяжёлого оружия); nil — сразу
}

-- Эффекты оружия (клиент, косметика). Всё включается только во время удара/попадания.
export type SwordVfx = {
	-- След (SwordTrail): доля клинка от острия, которую он покрывает (1 — весь), время жизни,
	-- ширина у хвоста (WidthScale 1 → TrailTaper), прозрачность у клинка и LightEmission.
	TrailCoverage: number?,
	TrailLifetime: number?,
	TrailTaper: number?,
	TrailTransparency: number?,
	TrailLightEmission: number?,
	-- Блик на острие в начале каждого удара (ParticleEmitter "TipGlint" на TrailTip).
	TipGlint: { Color: Color3, Count: number }?,
	-- Искры-иглы в точке попадания (VFXController).
	HitSparks: { Color: Color3, Count: number, Speed: number }?,
	-- Мелкие молнии у основания клинка (ParticleEmitter "BaseLightning" на "BaseLightningAtt").
	-- Mode: "Always" — тихий поток всё время, пока меч в руке; "Attack" — только во время удара.
	-- Rate — частиц в секунду в активном состоянии, Burst — выброс в начале каждого удара,
	-- Texture — свой спрайт молнии (rbxassetid://…), иначе встроенная искра, вытянутая Squash'ем.
	BaseLightning: { Color: Color3, Mode: string, Rate: number, Burst: number, Texture: string? }?,
	-- Неоновая деталь Glow (например, молнии модели) мерцает: клиент дёргает прозрачность (VFXController).
	GlowFlicker: boolean?,
	-- Пламя вдоль клинка: Points эмиттеров "BladeFire" от основания к острию (поток Rate/с каждый,
	-- в начале удара — выброс Burst). Не привязаны к клинку → при взмахе пламя тянется шлейфом.
	BladeFire: { Color: Color3, ColorTip: Color3, Points: number, Rate: number, Burst: number, Size: number }?,
	-- Мини-молнии по всему клинку: Points эмиттеров "BladeLightning" (как BaseLightning, всегда включены).
	BladeLightning: {
		Color: Color3,
		Core: Color3?,
		Points: number,
		Rate: number,
		Burst: number,
		Texture: string?,
	}?,
	Glow2Flicker: boolean?, -- мерцает вторая неоновая деталь Glow2
	-- Коса: след от верха древка до острия серпа (деталь Guard), а не вдоль оси клинка.
	TrailFromGuard: boolean?,
	-- Коса: молнии (+ искры при Sparks) в Points точках вдоль серпа; Core — цвет ядра вспышки. Нужен TrailFromGuard.
	GuardLightning: {
		Color: Color3,
		Core: Color3?,
		Points: number,
		AxisPoints: { number }?,
		Rate: number,
		Burst: number,
		Sparks: boolean?,
	}?,
}

-- Внешний вид меча (SwordBuilder). Не влияет на хитбокс.
export type SwordLook = {
	BladeColor: Color3,
	GuardColor: Color3,
	BladeMaterial: Enum.Material?,
	-- 3D-модель из Blender (Model-ассет с MeshPart Blade/Guard/Grip/Pommel, см. blender_scripts/).
	-- Без неё меч собирается из Part. Точка хвата — центр Grip.
	ModelAssetId: number?,
	GripColor: Color3?, -- цвет обмотки рукояти (по умолчанию тёмная кожа)
	-- Low-poly модель на общей палитре (docs/оружие_3d_тз.md): детали не перекрашиваются,
	-- Material = SmoothPlastic, цвет берётся из TextureID. PaletteTexture — "rbxassetid://…",
	-- если импортёр не сохранил встроенную в FBX палитру.
	UsePalette: boolean?,
	PaletteTexture: string?,
	-- Свой хват (SwordBuilder.gripFrame): поворот вокруг точки хвата в градусах, порядок YXZ
	-- (X — наклон клинка вверх, Y — разворот, Z — вращение вокруг клинка) и сдвиг Offset в осях кисти.
	-- По умолчанию клинок смотрит вперёд от кисти, плоскость гарды — поперёк (вправо).
	Grip: { Rotation: Vector3?, Offset: Vector3? }?,
	-- Цвет неоновой детали Glow (светящиеся узоры модели), по умолчанию золотой.
	GlowColor: Color3?,
	Glow2Color: Color3?, -- цвет второй неоновой детали Glow2 (по умолчанию фиолетовый)
	Vfx: SwordVfx?, -- без поля — стандартный след, без бликов и искр
	-- Масштаб 3D-модели (1 — как в ассете). Хитбокс и эффекты считаются по уже увеличенной модели.
	Scale: number?,
	-- Двуручный хват: левая кисть держит рукоять (IKControl "TwoHandIK" у Humanoid, ставит SwordBuilder).
	-- LeftHandZ — где левая кисть на рукояти: доля от правой кисти к навершию в единицах модели (до масштаба).
	TwoHanded: boolean?,
	LeftHandZ: number?,
}

export type Weapon = {
	Id: string,
	DisplayName: string,
	Description: string,
	Tier: number,
	Type: "OneHandedSword" | "TwoHandedSword",
	-- Класс стойки (AnimationsConfig.WeaponSets): своя поза ожидания поверх наборов по Type.
	Stance: ("Katana" | "Rapier" | "Scythe")?,
	Retired: boolean?, -- снят с продажи и дропа; остаётся только у тех, кто уже купил
	Range: number,
	HitAngle: number, -- полный угол конуса удара, градусы
	MaxTargets: number,
	ComboWindow: number, -- сколько ждать следующий клик после Recovery, прежде чем комбо сбросится
	Combo: { ComboHit },
	TrailColor: Color3,
	FinisherTrailColor: Color3,
	Look: SwordLook,
}

local Weapons = {}

-- Готовые наборы эффектов (Look.Vfx = Weapons.Vfx.<имя>).
Weapons.Vfx = {
	-- Дуэльное оружие (рапира): узкий короткий след у острия, блик кончика на выпаде, тонкие искры при попадании.
	-- Под дневной свет: LightEmission умеренный (на ярком небе аддитивный след иначе «выгорает»), цвет не белый.
	Rapier = {
		TrailCoverage = 0.55,
		TrailLifetime = 0.1,
		TrailTaper = 0.15,
		TrailTransparency = 0.3,
		TrailLightEmission = 0.4,
		TipGlint = { Color = Color3.fromRGB(255, 236, 170), Count = 3 },
		HitSparks = { Color = Color3.fromRGB(235, 242, 255), Count = 10, Speed = 16 },
		BaseLightning = { Color = Color3.fromRGB(255, 214, 40), Mode = "Always", Rate = 9, Burst = 6 },
		GlowFlicker = true, -- молнии-зигзаги модели (деталь Glow); у оружия поставить GlowColor = Color3.fromRGB(255, 220, 40)
	} :: SwordVfx,
	-- Неоновая катана: розовый след на весь клинок, блик острия, розовые искры;
	-- фиолетовые мини-молнии по всему клинку (частицы + мерцающая деталь Glow2 модели).
	Neon = {
		TrailCoverage = 1,
		TrailLifetime = 0.14,
		TrailTaper = 0.2,
		TrailTransparency = 0.15,
		TrailLightEmission = 0.8,
		TipGlint = { Color = Color3.fromRGB(255, 150, 230), Count = 4 },
		HitSparks = { Color = Color3.fromRGB(255, 90, 210), Count = 12, Speed = 18 },
		BladeLightning = { Color = Color3.fromRGB(175, 90, 255), Points = 5, Rate = 5, Burst = 3 },
		Glow2Flicker = true,
	} :: SwordVfx,
	-- Грозовая коса: след по серпу (TrailFromGuard), голубые блик и искры при попадании, молнии вдоль серпа.
	Storm = {
		TrailFromGuard = true,
		TrailLifetime = 0.18,
		TrailTaper = 0.3,
		TrailTransparency = 0.2,
		TrailLightEmission = 0.7,
		HitSparks = { Color = Color3.fromRGB(120, 220, 255), Count = 14, Speed = 18 },
		TipGlint = { Color = Color3.fromRGB(160, 235, 255), Count = 4 },
		-- голубые молнии с белым ядром и мелкие искры вдоль серпа: тихий поток + выброс на каждый удар
		GuardLightning = {
			Color = Color3.fromRGB(110, 210, 255),
			Core = Color3.new(1, 1, 1),
			Points = 7,
			AxisPoints = { -0.3, 0.45, 1.0 }, -- ядро в просвете пластины и литая броня с когтями
			Rate = 6,
			Burst = 5,
			Sparks = true,
		},
	} :: SwordVfx,
	-- Оружие Бездны (мифический двуручник): тёмно-фиолетовый след, фиолетовые искры, пламя-«дымка» Бездны.
	Abyss = {
		TrailCoverage = 0.95,
		TrailLifetime = 0.18,
		TrailTaper = 0.25,
		TrailTransparency = 0.2,
		TrailLightEmission = 0.7,
		HitSparks = { Color = Color3.fromRGB(190, 110, 255), Count = 16, Speed = 15 },
		BladeFire = {
			Color = Color3.fromRGB(200, 120, 255),
			ColorTip = Color3.fromRGB(70, 20, 140),
			Points = 4,
			Rate = 5,
			Burst = 4,
			Size = 0.6,
		},
	} :: SwordVfx,
	-- Огненное оружие (пылающий рунный меч): широкий тёплый след, пламя по клинку, угольки при попадании.
	Flame = {
		TrailCoverage = 0.9,
		TrailLifetime = 0.16,
		TrailTaper = 0.3,
		TrailTransparency = 0.25,
		TrailLightEmission = 0.6,
		HitSparks = { Color = Color3.fromRGB(255, 80, 40), Count = 14, Speed = 14 },
		BladeFire = {
			Color = Color3.fromRGB(255, 110, 50),
			ColorTip = Color3.fromRGB(200, 20, 15),
			Points = 4,
			Rate = 7,
			Burst = 4,
			Size = 0.55,
		},
	} :: SwordVfx,
}

-- Хват 3D-моделей «ребром»: клинок поворачивается на 90° вокруг своей оси, лезвие смотрит вниз
-- (у катан обух сверху), гарда стоит вертикально, как у меча-заглушки из Part.
-- Без него шаблон (SwordBuilder: ось X — длинная ось гарды) держится плашмя.
local EDGE_DOWN_GRIP = { Rotation = Vector3.new(0, 0, 90) }

Weapons.DefaultId = "BasicSword"

local list: { [string]: Weapon } = {
	BasicSword = {
		Id = "BasicSword",
		DisplayName = "Ржавый короткий меч",
		Description = "Старый клинок в сколах и ржавчине. Есть у каждого с первого дня в Башне.",
		Tier = 1,
		Type = "OneHandedSword",
		Range = 7,
		HitAngle = 110,
		MaxTargets = 3,
		ComboWindow = 0.8,
		Combo = {
			{ Damage = 12, Poise = 10, StaminaCost = 6, Recovery = 0.35 },
			{ Damage = 14, Poise = 12, StaminaCost = 6, Recovery = 0.35 },
			-- Финишер: больше урона и стойки, длинное восстановление.
			{ Damage = 26, Poise = 30, StaminaCost = 12, Recovery = 0.75 },
		},
		TrailColor = Color3.fromRGB(170, 230, 255),
		FinisherTrailColor = Color3.fromRGB(255, 170, 60),
		-- 3D-модель: blender_scripts/sword_rusty.py → assets/models/sword_rusty/sword_rusty.fbx (палитра встроена).
		Look = {
			BladeColor = Color3.fromRGB(205, 210, 220),
			GuardColor = Color3.fromRGB(60, 60, 70),
			ModelAssetId = 93247742541557,
			Grip = EDGE_DOWN_GRIP,
			UsePalette = true,
		},
	},
	-- Быстрый и короткий: меньше урона за удар, но короче паузы; бьёт максимум двоих.
	Dagger = {
		Id = "Dagger",
		DisplayName = "Кинжал",
		Description = "Короткий листовидный клинок. Удары быстрее, но достаёт ближе и задевает не больше двоих.",
		Tier = 1,
		Type = "OneHandedSword",
		Range = 6,
		HitAngle = 95,
		MaxTargets = 2,
		ComboWindow = 0.7,
		Combo = {
			{ Damage = 10, Poise = 7, StaminaCost = 5, Recovery = 0.26 },
			{ Damage = 11, Poise = 8, StaminaCost = 5, Recovery = 0.26 },
			{ Damage = 22, Poise = 20, StaminaCost = 10, Recovery = 0.6 },
		},
		TrailColor = Color3.fromRGB(225, 232, 240),
		FinisherTrailColor = Color3.fromRGB(255, 200, 120),
		-- 3D-модель: blender_scripts/dagger.py → assets/models/dagger/dagger.fbx.
		Look = {
			BladeColor = Color3.fromRGB(205, 212, 222),
			GuardColor = Color3.fromRGB(110, 106, 102),
			ModelAssetId = 102535540020047,
			Grip = EDGE_DOWN_GRIP,
			UsePalette = true,
		},
	},
	-- Длинный и размеренный: дальше достаёт, чуть сильнее финишер, паузы длиннее.
	Katana = {
		Id = "Katana",
		DisplayName = "Простая катана",
		Description = "Изогнутый клинок с плетёной рукоятью. Достаёт дальше, удары размереннее.",
		Tier = 1,
		Type = "OneHandedSword",
		Stance = "Katana",
		Range = 8,
		HitAngle = 100,
		MaxTargets = 3,
		ComboWindow = 0.85,
		Combo = {
			{ Damage = 13, Poise = 11, StaminaCost = 6, Recovery = 0.38 },
			{ Damage = 15, Poise = 13, StaminaCost = 6, Recovery = 0.38 },
			{ Damage = 28, Poise = 32, StaminaCost = 12, Recovery = 0.8 },
		},
		TrailColor = Color3.fromRGB(235, 240, 255),
		FinisherTrailColor = Color3.fromRGB(255, 120, 120),
		-- 3D-модель: blender_scripts/katana.py → assets/models/katana/katana.fbx.
		Look = {
			BladeColor = Color3.fromRGB(214, 220, 230),
			GuardColor = Color3.fromRGB(92, 100, 112),
			ModelAssetId = 125997430312929,
			Grip = EDGE_DOWN_GRIP,
			UsePalette = true,
		},
	},
	SteelBlade = {
		Id = "SteelBlade",
		DisplayName = "Стальной клинок",
		Description = "Кованая сталь из кузни Города Начал. Чуть больше урона и стойки.",
		Tier = 2,
		Type = "OneHandedSword",
		Range = 7,
		HitAngle = 110,
		MaxTargets = 3,
		ComboWindow = 0.8,
		Combo = {
			{ Damage = 15, Poise = 12, StaminaCost = 6, Recovery = 0.35 },
			{ Damage = 17, Poise = 14, StaminaCost = 6, Recovery = 0.35 },
			{ Damage = 32, Poise = 34, StaminaCost = 12, Recovery = 0.75 },
		},
		TrailColor = Color3.fromRGB(200, 236, 255),
		FinisherTrailColor = Color3.fromRGB(255, 190, 90),
		Look = {
			BladeColor = Color3.fromRGB(222, 228, 236),
			GuardColor = Color3.fromRGB(96, 98, 110),
			GripColor = Color3.fromRGB(46, 34, 28),
			ModelAssetId = 100392501130659, -- assets/models/sword_steel/sword_steel.fbx
			Grip = EDGE_DOWN_GRIP,
		},
	},
	-- Tier 2 (Rare): модели blender_scripts/{twin_fang,greatsword_gilded,rapier_swept}.py, деталь Glow — неон.
	-- Пока все — тип OneHandedSword (общие анимации); различаются темпом, дальностью и шириной удара.
	TwinFang = {
		Id = "TwinFang",
		DisplayName = "Клык",
		Description = "Изогнутый клинок-коготь с пилой на обухе и золотой инкрустацией. Короткий, но очень быстрый.",
		Tier = 2,
		Type = "OneHandedSword", -- парное оружие из лора: пока одиночный правый клык
		Range = 6.5,
		HitAngle = 100,
		MaxTargets = 2,
		ComboWindow = 0.7,
		Combo = {
			{ Damage = 14, Poise = 10, StaminaCost = 5, Recovery = 0.26 },
			{ Damage = 15, Poise = 11, StaminaCost = 5, Recovery = 0.26 },
			{ Damage = 27, Poise = 26, StaminaCost = 10, Recovery = 0.6 },
		},
		TrailColor = Color3.fromRGB(255, 205, 120),
		FinisherTrailColor = Color3.fromRGB(255, 110, 70),
		-- 3D-модель: assets/models/twin_fang/twin_fang.fbx (левый — twin_fang_mirror.fbx, на будущее).
		Look = {
			BladeColor = Color3.fromRGB(200, 208, 220),
			GuardColor = Color3.fromRGB(200, 160, 70),
			ModelAssetId = 127105008880567,
			Grip = EDGE_DOWN_GRIP,
			UsePalette = true,
			GlowColor = Color3.fromRGB(255, 196, 60),
		},
	},
	GildedGreatsword = {
		Id = "GildedGreatsword",
		DisplayName = "Золочёный двуручник",
		Description = "Широкий клинок со светящейся филигранью. Медленный, но бьёт широко, до 4 целей, и ломает стойку.",
		Tier = 2,
		Type = "TwoHandedSword",
		Range = 9,
		HitAngle = 130,
		MaxTargets = 4,
		ComboWindow = 1.0,
		Combo = {
			{ Damage = 24, Poise = 22, StaminaCost = 9, Recovery = 0.55, HitDelay = 0.16 },
			{ Damage = 27, Poise = 25, StaminaCost = 9, Recovery = 0.55, HitDelay = 0.16 },
			{ Damage = 48, Poise = 55, StaminaCost = 16, Recovery = 1.1, HitDelay = 0.3 },
		},
		TrailColor = Color3.fromRGB(255, 226, 150),
		FinisherTrailColor = Color3.fromRGB(255, 170, 60),
		-- 3D-модель: assets/models/greatsword_gilded/greatsword_gilded.fbx.
		Look = {
			BladeColor = Color3.fromRGB(222, 228, 236),
			GuardColor = Color3.fromRGB(170, 120, 60),
			ModelAssetId = 114886079601669,
			Grip = EDGE_DOWN_GRIP,
			UsePalette = true,
			GlowColor = Color3.fromRGB(255, 200, 70),
			Scale = 1.45,
			TwoHanded = true,
		},
	},
	SweptRapier = {
		Id = "SweptRapier",
		DisplayName = "Рапира с витой гардой",
		Description = "Длинный дуэльный клинок, у основания потрескивают молнии. Дальний узкий укол, быстрое восстановление.",
		Tier = 2,
		Type = "OneHandedSword",
		Stance = "Rapier",
		Range = 9.5,
		HitAngle = 70,
		MaxTargets = 2,
		ComboWindow = 0.75,
		Combo = {
			{ Damage = 16, Poise = 11, StaminaCost = 6, Recovery = 0.3 },
			{ Damage = 18, Poise = 13, StaminaCost = 6, Recovery = 0.3 },
			{ Damage = 34, Poise = 30, StaminaCost = 12, Recovery = 0.68 },
		},
		TrailColor = Color3.fromRGB(255, 236, 170),
		FinisherTrailColor = Color3.fromRGB(255, 214, 40),
		-- 3D-модель: assets/models/rapier_swept/rapier_swept.fbx; молнии — деталь Glow + Vfx.Rapier.
		Look = {
			BladeColor = Color3.fromRGB(222, 228, 236),
			GuardColor = Color3.fromRGB(200, 160, 70),
			ModelAssetId = 134791020005063,
			Grip = EDGE_DOWN_GRIP,
			UsePalette = true,
			GlowColor = Color3.fromRGB(255, 220, 40),
			Vfx = Weapons.Vfx.Rapier,
		},
	},
	DawnBlade = {
		Id = "DawnBlade",
		Retired = true,
		DisplayName = "Клинок Рассвета",
		Description = "Лёгкий закалённый меч: быстрее восстановление между ударами и шире замах.",
		Tier = 3,
		Type = "OneHandedSword",
		Range = 7.5,
		HitAngle = 115,
		MaxTargets = 3,
		ComboWindow = 0.8,
		Combo = {
			{ Damage = 18, Poise = 14, StaminaCost = 6, Recovery = 0.32 },
			{ Damage = 21, Poise = 16, StaminaCost = 6, Recovery = 0.32 },
			{ Damage = 40, Poise = 38, StaminaCost = 12, Recovery = 0.7 },
		},
		TrailColor = Color3.fromRGB(255, 214, 140),
		FinisherTrailColor = Color3.fromRGB(255, 140, 60),
		Look = { BladeColor = Color3.fromRGB(236, 222, 196), GuardColor = Color3.fromRGB(176, 140, 78) },
	},
	EmeraldWarden = {
		Id = "EmeraldWarden",
		Retired = true,
		DisplayName = "Изумрудный Страж",
		Description = "Реликвия Изумрудных Лугов. Длинный клинок, бьёт до 4 целей и ломает стойку.",
		Tier = 4,
		Type = "OneHandedSword",
		Range = 8,
		HitAngle = 115,
		MaxTargets = 4,
		ComboWindow = 0.8,
		Combo = {
			{ Damage = 22, Poise = 16, StaminaCost = 7, Recovery = 0.34 },
			{ Damage = 25, Poise = 18, StaminaCost = 7, Recovery = 0.34 },
			{ Damage = 48, Poise = 45, StaminaCost = 14, Recovery = 0.75 },
		},
		TrailColor = Color3.fromRGB(130, 255, 180),
		FinisherTrailColor = Color3.fromRGB(60, 230, 140),
		Look = {
			BladeColor = Color3.fromRGB(170, 230, 196),
			GuardColor = Color3.fromRGB(40, 90, 66),
			BladeMaterial = Enum.Material.Glass,
		},
	},
	FlameRuneSword = {
		Id = "FlameRuneSword",
		DisplayName = "Рунный клинок пламени",
		Description = "Чёрная сталь с пылающими рунами и огненной кромкой. Удары оставляют шлейф огня.",
		Tier = 4,
		Type = "OneHandedSword",
		Range = 8,
		HitAngle = 110,
		MaxTargets = 3,
		ComboWindow = 0.8,
		Combo = {
			{ Damage = 23, Poise = 16, StaminaCost = 7, Recovery = 0.34 },
			{ Damage = 26, Poise = 18, StaminaCost = 7, Recovery = 0.34 },
			{ Damage = 50, Poise = 44, StaminaCost = 14, Recovery = 0.74 },
		},
		TrailColor = Color3.fromRGB(255, 120, 60),
		FinisherTrailColor = Color3.fromRGB(255, 45, 30),
		-- 3D-модель: assets/models/flame_rune_sword/flame_rune_sword.fbx.
		Look = {
			BladeColor = Color3.fromRGB(40, 36, 40),
			GuardColor = Color3.fromRGB(120, 30, 24),
			ModelAssetId = 109390635517068,
			Grip = EDGE_DOWN_GRIP,
			UsePalette = true,
			GlowColor = Color3.fromRGB(255, 45, 30),
			Vfx = Weapons.Vfx.Flame,
		},
	},
	NeonKatana = {
		Id = "NeonKatana",
		DisplayName = "Неоновая катана",
		Description = "Розовая неоновая кромка и фиолетовые молнии по всему клинку. Быстрые точные удары.",
		Tier = 4,
		Type = "OneHandedSword",
		Stance = "Katana",
		Range = 8.5,
		HitAngle = 105,
		MaxTargets = 3,
		ComboWindow = 0.8,
		Combo = {
			{ Damage = 21, Poise = 14, StaminaCost = 6, Recovery = 0.3 },
			{ Damage = 23, Poise = 16, StaminaCost = 6, Recovery = 0.3 },
			{ Damage = 46, Poise = 38, StaminaCost = 12, Recovery = 0.68 },
		},
		TrailColor = Color3.fromRGB(255, 120, 220),
		FinisherTrailColor = Color3.fromRGB(175, 90, 255),
		-- 3D-модель: assets/models/neon_katana/neon_katana.fbx (Glow — розовая кромка, Glow2 — фиолетовые молнии).
		Look = {
			BladeColor = Color3.fromRGB(40, 40, 48),
			GuardColor = Color3.fromRGB(90, 50, 130),
			ModelAssetId = 126829853386900,
			Grip = EDGE_DOWN_GRIP,
			UsePalette = true,
			GlowColor = Color3.fromRGB(255, 60, 200),
			Glow2Color = Color3.fromRGB(175, 90, 255),
			Vfx = Weapons.Vfx.Neon,
		},
	},
	AbyssGreatsword = {
		Id = "AbyssGreatsword",
		DisplayName = "Двуручник Бездны",
		Description = "Массивный клинок с шипами и фиолетовыми рунами. Медленный, но бьёт до 5 целей и крушит стойку.",
		Tier = 4,
		Type = "TwoHandedSword",
		Range = 9.5,
		HitAngle = 135,
		MaxTargets = 5,
		ComboWindow = 1.05,
		Combo = {
			{ Damage = 34, Poise = 26, StaminaCost = 10, Recovery = 0.6, HitDelay = 0.16 },
			{ Damage = 38, Poise = 29, StaminaCost = 10, Recovery = 0.6, HitDelay = 0.16 },
			{ Damage = 70, Poise = 62, StaminaCost = 18, Recovery = 1.15, HitDelay = 0.3 },
		},
		TrailColor = Color3.fromRGB(190, 130, 255),
		FinisherTrailColor = Color3.fromRGB(140, 60, 255),
		-- 3D-модель: assets/models/abyss_greatsword/abyss_greatsword.fbx.
		Look = {
			BladeColor = Color3.fromRGB(30, 28, 40),
			GuardColor = Color3.fromRGB(60, 40, 90),
			ModelAssetId = 138970261552234,
			Grip = EDGE_DOWN_GRIP,
			UsePalette = true,
			GlowColor = Color3.fromRGB(178, 92, 255),
			Scale = 1.45,
			TwoHanded = true,
			Vfx = Weapons.Vfx.Abyss,
		},
	},
	StormScythe = {
		Id = "StormScythe",
		DisplayName = "Грозовая коса",
		Description = "Литая броня с шипами и голубые неоновые лезвия, по серпу бегут молнии. Самый широкий замах.",
		Tier = 4,
		Type = "OneHandedSword", -- отдельного типа «коса» нет: удары общие, стойка своя
		Stance = "Scythe",
		Range = 10.5,
		HitAngle = 150,
		MaxTargets = 5,
		ComboWindow = 0.95,
		Combo = {
			{ Damage = 28, Poise = 20, StaminaCost = 9, Recovery = 0.45 },
			{ Damage = 31, Poise = 23, StaminaCost = 9, Recovery = 0.45 },
			{ Damage = 60, Poise = 52, StaminaCost = 16, Recovery = 0.95 },
		},
		TrailColor = Color3.fromRGB(150, 230, 255),
		FinisherTrailColor = Color3.fromRGB(80, 200, 255),
		-- 3D-модель: assets/models/storm_scythe/storm_scythe.fbx (Guard — голова, след и молнии по серпу).
		Look = {
			BladeColor = Color3.fromRGB(30, 32, 40),
			GuardColor = Color3.fromRGB(30, 32, 40),
			ModelAssetId = 131390477271948,
			UsePalette = true,
			GlowColor = Color3.fromRGB(110, 225, 255),
			Vfx = Weapons.Vfx.Storm,
			-- коса держится древком вверх-вперёд, серп смотрит вперёд (по взгляду), а не вбок
			Grip = { Rotation = Vector3.new(70, 90, 0) },
		},
	},
}
Weapons.List = list

function Weapons.get(id: string?): Weapon
	return list[id or Weapons.DefaultId] or list[Weapons.DefaultId]
end

function Weapons.exists(id: any): boolean
	return type(id) == "string" and list[id] ~= nil
end

return Weapons
