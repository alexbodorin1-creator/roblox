--!strict

-- Параметры процедурных анимаций персонажа и меча (без внешних rbxassetid).
--
-- Поза = таблица «сустав → Vector3(pitch, yaw, roll)» в градусах.
-- Поворот задаётся в пространстве РОДИТЕЛЬСКОЙ части сустава (у плеча — торс,
-- у локтя — плечо и т.д.) и одинаково работает на R15 и R6:
--   pitch (+) — поднять конечность вперёд / откинуть торс назад;
--   yaw   (+) — повернуть влево (по часовой стрелке, если смотреть снизу);
--   roll  (+) — отвести конечность вправо / наклонить торс влево.
-- Порядок применения: roll → pitch → yaw (CFrame.fromEulerAnglesYXZ).
--
-- Суставы: Root (весь корпус), Waist (верх торса; на R6 добавляется к Root),
-- Neck, RShoulder, RElbow, RWrist, LShoulder, LElbow (локти/кисть только R15),
-- RHip, LHip, RKnee, LKnee (колени только R15: pitch (−) сгибает колено),
-- Grip (хват меча: pitch (+) поднимает остриё).
-- Особый ключ RootOffset — сдвиг корпуса в стадах (Vector3), например для выпада.

local V = Vector3.new

export type Pose = { [string]: Vector3 }

export type Keyframe = {
	Time: number, -- секунды от начала клипа
	Pose: Pose,
	Easing: Enum.EasingStyle?, -- как прийти к этому кадру от предыдущего
}

export type Clip = {
	Duration: number,
	FadeIn: number, -- плавный вход из базовой позы
	FadeOut: number, -- плавный выход в базовую позу в конце клипа
	TrailStart: number?, -- окно, когда включён след клинка
	TrailEnd: number?,
	Keyframes: { Keyframe },
}

local AnimationsConfig = {}

---------------------------------------------------------------------------
-- Базовые позы (смешиваются пружинами по весам состояний)
---------------------------------------------------------------------------

AnimationsConfig.Poses = {
	-- Боевая стойка: меч чуть впереди, остриё вверх-вперёд, корпус развёрнут правым плечом.
	Stance = {
		Waist = V(0, -10, 0),
		Neck = V(0, 8, 0),
		RShoulder = V(25, 0, 10),
		RElbow = V(35, 0, 0),
		Grip = V(-30, 0, 0),
		LShoulder = V(10, 0, -8),
		LElbow = V(15, 0, 0),
	} :: Pose,

	-- Аниме-бег: корпус вперёд, рука с мечом отведена назад, клинок «стелется» за спиной.
	Sprint = {
		Root = V(-16, 0, 0),
		Waist = V(-10, 0, 0),
		Neck = V(16, 0, 0),
		RShoulder = V(-45, 0, 18),
		RElbow = V(8, 0, 0),
		Grip = V(-155, 0, 0),
		LShoulder = V(25, 0, -10),
		LElbow = V(40, 0, 0),
	} :: Pose,

	-- Защитная стойка: клинок по диагонали перед грудью, левая рука поддерживает.
	Block = {
		RootOffset = V(0, -0.35, 0), -- присед в стойке защиты
		Root = V(-4, 0, 0),
		RHip = V(18, 0, 0),
		LHip = V(-6, 0, 0),
		RKnee = V(-30, 0, 0),
		LKnee = V(-22, 0, 0),
		Waist = V(0, 12, 0),
		Neck = V(0, -6, 0),
		RShoulder = V(60, 40, 0),
		RElbow = V(70, 0, 0),
		Grip = V(-70, 45, 0),
		LShoulder = V(50, -30, 0),
		LElbow = V(60, 0, 0),
	} :: Pose,

	-- Оглушение / пробитый блок: корпус откинут, руки опущены.
	Stagger = {
		Root = V(6, 0, 0),
		Waist = V(14, 0, 0),
		Neck = V(18, 0, 0),
		RShoulder = V(-10, 0, 30),
		RElbow = V(5, 0, 0),
		Grip = V(-60, 0, 0),
		LShoulder = V(-5, 0, -25),
	} :: Pose,

	-- Замах моба во время телеграфа (красная подсветка): меч над головой.
	Telegraph = {
		Waist = V(8, -20, 0),
		Neck = V(-6, 10, 0),
		RShoulder = V(165, -20, 15),
		RElbow = V(40, 0, 0),
		Grip = V(-110, 0, 0),
		LShoulder = V(40, 0, -20),
	} :: Pose,
}

-- Дыхание в стойке (аддитивно, масштабируется весом стойки).
AnimationsConfig.Breathing = {
	Speed = 1.6, -- рад/с
	Waist = 1.6, -- амплитуда наклона, градусы
	Shoulders = 2.0,
	Grip = 2.5, -- лёгкое покачивание острия
}

---------------------------------------------------------------------------
-- Клипы (одноразовые действия поверх базовой позы)
---------------------------------------------------------------------------

AnimationsConfig.Clips = {
	-- 1: диагональный разрез справа-сверху налево-вниз.
	Slash1 = {
		Duration = 0.36,
		FadeIn = 0.06,
		FadeOut = 0.12,
		TrailStart = 0.06,
		TrailEnd = 0.2,
		Keyframes = {
			{
				Time = 0,
				Pose = {
					Waist = V(0, -28, 0),
					Neck = V(0, 20, 0),
					RShoulder = V(150, -40, 20),
					RElbow = V(30, 0, 0),
					Grip = V(-80, 0, 0),
					LShoulder = V(20, 0, -15),
				},
			},
			{
				Time = 0.06,
				Pose = {
					Waist = V(0, -30, 0),
					Neck = V(0, 22, 0),
					RShoulder = V(155, -45, 22),
					RElbow = V(30, 0, 0),
					Grip = V(-80, 0, 0),
					LShoulder = V(20, 0, -15),
				},
			},
			{
				Time = 0.18,
				Easing = Enum.EasingStyle.Quart,
				Pose = {
					Waist = V(-6, 32, 0),
					Neck = V(0, -22, 0),
					RShoulder = V(40, 60, 0),
					RElbow = V(10, 0, 0),
					Grip = V(-70, 0, 0),
					LShoulder = V(-15, 0, -20),
				},
			},
			{
				Time = 0.26,
				Pose = {
					Waist = V(-4, 28, 0),
					Neck = V(0, -18, 0),
					RShoulder = V(35, 55, 0),
					RElbow = V(15, 0, 0),
					Grip = V(-65, 0, 0),
					LShoulder = V(-10, 0, -18),
				},
			},
		},
	} :: Clip,

	-- 2: обратный горизонтальный срез слева направо.
	Slash2 = {
		Duration = 0.36,
		FadeIn = 0.06,
		FadeOut = 0.12,
		TrailStart = 0.06,
		TrailEnd = 0.2,
		Keyframes = {
			{
				Time = 0,
				Pose = {
					Waist = V(0, 30, 0),
					Neck = V(0, -20, 0),
					RShoulder = V(90, 70, 0),
					RElbow = V(40, 0, 0),
					Grip = V(-130, 0, 0),
					LShoulder = V(15, 0, -10),
				},
			},
			{
				Time = 0.06,
				Pose = {
					Waist = V(0, 34, 0),
					Neck = V(0, -22, 0),
					RShoulder = V(90, 78, 0),
					RElbow = V(45, 0, 0),
					Grip = V(-135, 0, 0),
					LShoulder = V(15, 0, -10),
				},
			},
			{
				Time = 0.18,
				Easing = Enum.EasingStyle.Quart,
				Pose = {
					Waist = V(0, -38, 0),
					Neck = V(0, 25, 0),
					RShoulder = V(90, -85, 0),
					RElbow = V(5, 0, 0),
					Grip = V(-95, 0, 0),
					LShoulder = V(25, 0, -30),
				},
			},
			{
				Time = 0.26,
				Pose = {
					Waist = V(0, -34, 0),
					Neck = V(0, 22, 0),
					RShoulder = V(85, -80, 0),
					RElbow = V(10, 0, 0),
					Grip = V(-90, 0, 0),
					LShoulder = V(20, 0, -25),
				},
			},
		},
	} :: Clip,

	-- 3: разворот корпуса, меч над головой и мощный удар сверху с выпадом.
	Slash3 = {
		Duration = 0.58,
		FadeIn = 0.08,
		FadeOut = 0.16,
		TrailStart = 0.16,
		TrailEnd = 0.32,
		Keyframes = {
			{
				Time = 0,
				Pose = {
					Root = V(4, 0, 0),
					Waist = V(6, -50, 0),
					Neck = V(-5, 35, 0),
					RShoulder = V(150, -10, 10),
					RElbow = V(40, 0, 0),
					Grip = V(-100, 0, 0),
					LShoulder = V(110, 0, -20),
					LElbow = V(30, 0, 0),
				},
			},
			{
				Time = 0.16,
				Easing = Enum.EasingStyle.Sine,
				Pose = {
					Root = V(8, 0, 0),
					Waist = V(10, -60, 0),
					Neck = V(-8, 40, 0),
					RShoulder = V(172, 0, 10),
					RElbow = V(40, 0, 0),
					Grip = V(-110, 0, 0),
					LShoulder = V(125, 0, -20),
					LElbow = V(30, 0, 0),
					RHip = V(5, 0, 0),
					LHip = V(-5, 0, 0),
				},
			},
			{
				Time = 0.3,
				Easing = Enum.EasingStyle.Quint,
				Pose = {
					Root = V(-20, 0, 0),
					RootOffset = V(0, -0.5, -0.8),
					Waist = V(-15, 15, 0),
					Neck = V(15, -10, 0),
					RShoulder = V(60, 10, 0),
					RElbow = V(0, 0, 0),
					Grip = V(-80, 0, 0),
					LShoulder = V(20, 0, -25),
					LElbow = V(10, 0, 0),
					RHip = V(35, 0, 0),
					LHip = V(-30, 0, 0),
					RKnee = V(-35, 0, 0),
					LKnee = V(-15, 0, 0),
				},
			},
			{
				Time = 0.42,
				Pose = {
					Root = V(-18, 0, 0),
					RootOffset = V(0, -0.45, -0.7),
					Waist = V(-12, 12, 0),
					Neck = V(12, -8, 0),
					RShoulder = V(55, 10, 0),
					RElbow = V(5, 0, 0),
					Grip = V(-78, 0, 0),
					LShoulder = V(18, 0, -25),
					LElbow = V(10, 0, 0),
					RHip = V(32, 0, 0),
					LHip = V(-28, 0, 0),
					RKnee = V(-32, 0, 0),
					LKnee = V(-14, 0, 0),
				},
			},
		},
	} :: Clip,

	-- Успешное парирование: резкий отбив клинка в сторону.
	ParryFlash = {
		Duration = 0.4,
		FadeIn = 0.03,
		FadeOut = 0.15,
		TrailStart = 0.02,
		TrailEnd = 0.14,
		Keyframes = {
			{
				Time = 0,
				Pose = {
					Waist = V(0, 12, 0),
					RShoulder = V(60, 40, 0),
					RElbow = V(70, 0, 0),
					Grip = V(-70, 45, 0),
					LShoulder = V(50, -30, 0),
					LElbow = V(60, 0, 0),
				},
			},
			{
				Time = 0.1,
				Easing = Enum.EasingStyle.Back,
				Pose = {
					Waist = V(4, -22, 0),
					Neck = V(0, 12, 0),
					RShoulder = V(100, -75, 10),
					RElbow = V(10, 0, 0),
					Grip = V(-95, 0, 0),
					LShoulder = V(10, 0, -35),
					LElbow = V(10, 0, 0),
				},
			},
			{
				Time = 0.25,
				Pose = {
					Waist = V(3, -18, 0),
					Neck = V(0, 10, 0),
					RShoulder = V(95, -70, 10),
					RElbow = V(15, 0, 0),
					Grip = V(-90, 0, 0),
					LShoulder = V(8, 0, -30),
					LElbow = V(10, 0, 0),
				},
			},
		},
	} :: Clip,

	-- Рывок: наклон в сторону движения считается кодом из направления (см. Dash ниже);
	-- здесь — руки, отброшенные инерцией.
	Dash = {
		Duration = 0.3,
		FadeIn = 0.03,
		FadeOut = 0.14,
		Keyframes = {
			{
				Time = 0,
				Pose = {
					RShoulder = V(-35, 0, 20),
					RElbow = V(10, 0, 0),
					Grip = V(-150, 0, 0),
					LShoulder = V(-30, 0, -20),
					LElbow = V(20, 0, 0),
					RHip = V(-10, 0, 0),
					LHip = V(28, 0, 0),
					RKnee = V(-35, 0, 0),
					LKnee = V(-20, 0, 0),
				},
			},
			{
				Time = 0.18,
				Easing = Enum.EasingStyle.Quad,
				Pose = {
					RShoulder = V(-25, 0, 15),
					RElbow = V(15, 0, 0),
					Grip = V(-140, 0, 0),
					LShoulder = V(-20, 0, -15),
					LElbow = V(20, 0, 0),
					RHip = V(-5, 0, 0),
					LHip = V(14, 0, 0),
					RKnee = V(-20, 0, 0),
					LKnee = V(-12, 0, 0),
				},
			},
		},
	} :: Clip,
}

-- Какой клип играет каждый удар комбо.
AnimationsConfig.ComboClips = { "Slash1", "Slash2", "Slash3" }

-- Наклон корпуса при рывке (градусы на единицу направления в локальных осях персонажа).
AnimationsConfig.Dash = {
	LeanForward = 24, -- рывок вперёд → наклон вперёд, назад → откидывается
	LeanSide = 22, -- рывок вбок → крен в сторону рывка
}

---------------------------------------------------------------------------
-- Пружины весов базовых поз (частота, Гц; демпфирование 1 = без перелёта)
---------------------------------------------------------------------------

AnimationsConfig.Springs = {
	Stance = { Frequency = 4, Damping = 1 },
	Sprint = { Frequency = 3.5, Damping = 0.85 },
	Block = { Frequency = 7, Damping = 0.8 }, -- блок поднимается быстро и чуть «пружинит»
	Stagger = { Frequency = 6, Damping = 0.7 },
	Telegraph = { Frequency = 3, Damping = 1 },
}

-- Насколько подавлять штатные анимации Roblox (ходьба/бег) на суставах,
-- которыми управляет процедурка: 1 = полностью, 0 = чистое наложение.
AnimationsConfig.Override = {
	RightArmInStance = 0.6, -- правая рука в стойке не болтается от ходьбы
	RightArmInSprint = 0.9,
	RightArmInBlock = 1,
	ClipUpperBody = 1, -- во время удара/рывка верх тела целиком под процедуркой
	ClipLegs = 0.7, -- ноги во время клипа: шаги частично остаются
}

---------------------------------------------------------------------------
-- Камера и Shift-Lock
---------------------------------------------------------------------------

AnimationsConfig.Camera = {
	BaseFov = 70,
	SprintFov = 78,
	FovSpeed = 6, -- скорость сглаживания FOV (1/с)
	ShiftLockOffset = V(1.75, 0.35, 0), -- смещение «через правое плечо»
	ShiftLockBlend = 12, -- скорость въезда/выезда смещения
	ShiftLockTurnSpeed = 18, -- скорость поворота персонажа за камерой
	ShakeDecay = 2.5,
	HitShake = 0.15, -- микротряска при попадании
	FinisherShake = 0.35,
}

-- Цвет следа клинка для удара комбо (по умолчанию — из Weapons; здесь только мобы).
AnimationsConfig.EnemyTrailColor = Color3.fromRGB(255, 80, 80)

-- Через сколько секунд клиент создаст локальный меч, если серверный так и не появился.
AnimationsConfig.FallbackSwordDelay = 3

return AnimationsConfig
