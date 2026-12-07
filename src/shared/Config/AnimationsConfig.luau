--!strict

-- Анимации персонажей и мобов — ТОЛЬКО штатные Animation-ассеты Roblox (без процедурки в скриптах).
--
-- Откуда берутся анимации:
--   1. Черновики KeyframeSequence генерируют скрипты studio_scripts/ (create_sword_slash1,
--      create_combat_pack, create_extra_pack) → ServerStorage.RBX_ANIMSAVES.Rig. Поле Source ниже —
--      имя такой KeyframeSequence.
--   2. Animation Editor → Load → Source → (правки) → Publish to Roblox → получаете ID.
--   3. Вписываете "rbxassetid://<ID>" в AnimationId. Пустая строка "" — ещё не опубликовано:
--      скрипт молча пропускает анимацию (без ошибок и без спама в Output) — работает запасной
--      вариант (Fallback) или стандартный Animate Roblox.
-- Объекты Animation с этими ID сервер кладёт в ReplicatedStorage.Animations (Util/AnimationLibrary).
--
-- Priority задаётся здесь и перекрывает приоритет из редактора. FadeIn/FadeOut — сглаживание
-- track:Play(fade)/track:Stop(fade): стойки и движение 0.15–0.25 с, удары 0.08–0.12 с.

local V = Vector3.new

local AnimationsConfig = {}

export type Track = {
	AnimationId: string, -- "rbxassetid://<ID>" или "" (не опубликовано)
	Source: string, -- имя KeyframeSequence в ServerStorage.RBX_ANIMSAVES.Rig
	Priority: Enum.AnimationPriority,
	FadeIn: number,
	FadeOut: number,
	Speed: number?, -- множитель скорости (по умолчанию 1)
	StartTime: number?, -- с какой секунды трека начинать (пропуск медленного начала замаха)
	-- Окно следа клинка во ВРЕМЕНИ ТРЕКА — запасной вариант, если в треке нет маркеров HitStart/HitEnd.
	TrailStart: number?,
	TrailEnd: number?,
	Fallback: string?, -- имя трека, который играет, пока этот не опубликован
}

---------------------------------------------------------------------------
-- Циклы (состояния): играют, пока длится состояние, переключаются с FadeIn нового цикла.
---------------------------------------------------------------------------
-- Idle — Movement, а не Idle: штатный idle Animate тоже Idle, и с равным приоритетом треки
-- смешивались бы пополам. Стоя бег не звучит — конфликта нет.
AnimationsConfig.Loops = {
	Idle = {
		AnimationId = "rbxassetid://111759303804856",
		Source = "Sword_Idle",
		Priority = Enum.AnimationPriority.Movement,
		FadeIn = 0.25,
		FadeOut = 0.2,
	} :: Track,
	Walk = {
		AnimationId = "rbxassetid://87715008748459",
		Source = "Sword_Walk",
		Priority = Enum.AnimationPriority.Movement,
		FadeIn = 0.2,
		FadeOut = 0.2,
		Fallback = "Run",
	} :: Track,
	Run = {
		AnimationId = "rbxassetid://94663178715092",
		Source = "Sword_Run",
		Priority = Enum.AnimationPriority.Movement,
		FadeIn = 0.15,
		FadeOut = 0.2,
	} :: Track,
	Sprint = {
		AnimationId = "rbxassetid://79291812077802",
		Source = "Sword_Sprint",
		Priority = Enum.AnimationPriority.Movement,
		FadeIn = 0.15,
		FadeOut = 0.2,
		Fallback = "Run",
	} :: Track,
	Block = {
		AnimationId = "rbxassetid://111568077218376",
		Source = "Block_Idle",
		Priority = Enum.AnimationPriority.Action2,
		FadeIn = 0.15,
		FadeOut = 0.15,
	} :: Track,
	-- Оглушение — реакция на удар: вход быстрее, чем у стоек.
	Stagger = {
		AnimationId = "rbxassetid://80087384544132",
		Source = "Sword_Stagger",
		Priority = Enum.AnimationPriority.Action2,
		FadeIn = 0.1,
		FadeOut = 0.2,
	} :: Track,
	-- Замах моба над головой, пока горит красная подсветка телеграфа.
	Telegraph = {
		AnimationId = "rbxassetid://85128624325995",
		Source = "Enemy_Telegraph",
		Priority = Enum.AnimationPriority.Action,
		FadeIn = 0.15,
		FadeOut = 0.08,
	} :: Track,
	-- Двуручник (WeaponSets.TwoHandedSword): меч обеими руками. Генератор — studio_scripts/create_greatsword_pack.luau.
	GreatswordIdle = {
		AnimationId = "rbxassetid://135853023160417",
		Source = "Greatsword_Idle",
		Priority = Enum.AnimationPriority.Movement,
		FadeIn = 0.25,
		FadeOut = 0.2,
		Fallback = "Idle",
	} :: Track,
	-- Один цикл на шаг, бег и спринт: темп подстраивается под скорость (Locomotion).
	GreatswordMove = {
		AnimationId = "rbxassetid://101466483370878",
		Source = "Greatsword_WalkRun",
		Priority = Enum.AnimationPriority.Movement,
		FadeIn = 0.2,
		FadeOut = 0.2,
		Fallback = "Run",
	} :: Track,
	GreatswordBlock = {
		AnimationId = "rbxassetid://82557163852335",
		Source = "Greatsword_Block",
		Priority = Enum.AnimationPriority.Action2,
		FadeIn = 0.15,
		FadeOut = 0.15,
		Fallback = "Block",
	} :: Track,
	-- Оглушение и прыжок двуручника. Генератор — studio_scripts/create_greatsword_reactions.luau.
	GreatswordStagger = {
		AnimationId = "rbxassetid://77334812760328",
		Source = "Greatsword_Stagger",
		Priority = Enum.AnimationPriority.Action2,
		FadeIn = 0.1,
		FadeOut = 0.2,
		Fallback = "Stagger",
	} :: Track,
	GreatswordAir = {
		AnimationId = "rbxassetid://120324536071376",
		Source = "Greatsword_Air",
		Priority = Enum.AnimationPriority.Movement,
		FadeIn = 0.12,
		FadeOut = 0.15,
	} :: Track,
	-- Стойки по классам оружия (референсы). Генератор — studio_scripts/create_stance_pack.luau.
	-- *Idle — спокойная поза в безопасной зоне (IdleSafe набора), *Stance — боевая вне её.
	SwordStance = {
		AnimationId = "rbxassetid://97401265081173",
		Source = "Sword_Stance",
		Priority = Enum.AnimationPriority.Movement,
		FadeIn = 0.25,
		FadeOut = 0.2,
		Fallback = "Idle",
	} :: Track,
	KatanaIdle = {
		AnimationId = "rbxassetid://138687872366049",
		Source = "Katana_Idle",
		Priority = Enum.AnimationPriority.Movement,
		FadeIn = 0.3,
		FadeOut = 0.2,
		Fallback = "Idle",
	} :: Track,
	KatanaStance = {
		AnimationId = "rbxassetid://113407175103464",
		Source = "Katana_Stance",
		Priority = Enum.AnimationPriority.Movement,
		FadeIn = 0.25,
		FadeOut = 0.2,
		Fallback = "Idle",
	} :: Track,
	RapierStance = {
		AnimationId = "rbxassetid://106033961005043",
		Source = "Rapier_Stance",
		Priority = Enum.AnimationPriority.Movement,
		FadeIn = 0.25,
		FadeOut = 0.2,
		Fallback = "Idle",
	} :: Track,
	ScytheIdle = {
		AnimationId = "rbxassetid://126606339075277",
		Source = "Scythe_Idle",
		Priority = Enum.AnimationPriority.Movement,
		FadeIn = 0.3,
		FadeOut = 0.2,
		Fallback = "Idle",
	} :: Track,
	ScytheStance = {
		AnimationId = "rbxassetid://130980152289268",
		Source = "Scythe_Stance",
		Priority = Enum.AnimationPriority.Movement,
		FadeIn = 0.25,
		FadeOut = 0.2,
		Fallback = "Idle",
	} :: Track,
	-- Блоки клинком/древком (create_stance_pack.luau): хват у пояса, защита оружием.
	KatanaBlock = {
		AnimationId = "rbxassetid://90196908797450",
		Source = "Katana_Block",
		Priority = Enum.AnimationPriority.Action2,
		FadeIn = 0.15,
		FadeOut = 0.15,
		Fallback = "Block",
	} :: Track,
	ScytheBlock = {
		AnimationId = "rbxassetid://129104545994985",
		Source = "Scythe_Block",
		Priority = Enum.AnimationPriority.Action2,
		FadeIn = 0.15,
		FadeOut = 0.15,
		Fallback = "Block",
	} :: Track,
} :: { [string]: Track }

---------------------------------------------------------------------------
-- Действия (одноразовые): новое действие останавливает текущее с FadeIn нового.
---------------------------------------------------------------------------
AnimationsConfig.Actions = {
	-- Sword_Slash1 (0.85 с): контакт ≈ 0.30 с трека → ≈ 0.11 с после клика при Speed 1.6.
	Slash1 = {
		AnimationId = "rbxassetid://112797543148672",
		Source = "Sword_Slash1",
		Priority = Enum.AnimationPriority.Action,
		Speed = 1.6,
		StartTime = 0.12,
		FadeIn = 0.08,
		FadeOut = 0.15,
		TrailStart = 0.2,
		TrailEnd = 0.45,
	} :: Track,
	-- Sword_Slash2 (1.1 с): старт с замаха у левого плеча, рез ≈ 0.42 с трека.
	Slash2 = {
		AnimationId = "rbxassetid://72674872644200",
		Source = "Sword_Slash2",
		Priority = Enum.AnimationPriority.Action,
		Speed = 1.3,
		StartTime = 0.22,
		FadeIn = 0.08,
		FadeOut = 0.2,
		TrailStart = 0.34,
		TrailEnd = 0.66,
	} :: Track,
	-- Sword_Slash3 (0.95 с, финишер): удар сверху ≈ 0.49 с трека.
	Slash3 = {
		AnimationId = "rbxassetid://133779155775017",
		Source = "Sword_Slash3",
		Priority = Enum.AnimationPriority.Action,
		Speed = 1.3,
		StartTime = 0.12,
		FadeIn = 0.1,
		FadeOut = 0.2,
		TrailStart = 0.36,
		TrailEnd = 0.56,
	} :: Track,
	-- Рывок (0.55 с). Action2 — перекрывает удар, который прервал.
	Dash = {
		AnimationId = "rbxassetid://72281739926531",
		Source = "Dash",
		Priority = Enum.AnimationPriority.Action2,
		Speed = 1.1,
		FadeIn = 0.08,
		FadeOut = 0.15,
	} :: Track,
	-- Успешное парирование (0.5 с): отбив клинка вправо-вверх из блока.
	Parry = {
		AnimationId = "rbxassetid://82076171581576",
		Source = "Sword_Parry",
		Priority = Enum.AnimationPriority.Action2,
		FadeIn = 0.08,
		FadeOut = 0.15,
		TrailStart = 0.02,
		TrailEnd = 0.16,
	} :: Track,
	-- Смена оружия (лавка/сумка): играет, когда меняется атрибут WeaponId игрока.
	Equip = {
		AnimationId = "rbxassetid://90135137426689",
		Source = "Sword_Equip",
		Priority = Enum.AnimationPriority.Action,
		FadeIn = 0.12,
		FadeOut = 0.2,
	} :: Track,
	-- Удар моба сверху сразу из поднятого положения (после телеграфа). Fallback — если ID убрать.
	EnemyChop = {
		AnimationId = "rbxassetid://92813818325196",
		Source = "Enemy_Chop",
		Priority = Enum.AnimationPriority.Action,
		FadeIn = 0.08,
		FadeOut = 0.2,
		TrailStart = 0.04,
		TrailEnd = 0.2,
		Fallback = "Slash3",
	} :: Track,
	-- Двуручник: удары тяжелее и длиннее одноручных; окно следа — по маркерам HitStart/HitEnd.
	-- Касание клинка — ≈ 0.22 с после клика (финишер ≈ 0.36); урон на сервере ждёт Weapons[*].Combo[*].HitDelay.
	-- Меняя Speed/StartTime, подстройте и HitDelay.
	GreatswordAttack1 = {
		AnimationId = "rbxassetid://71683557721735",
		Source = "Greatsword_Attack1",
		Priority = Enum.AnimationPriority.Action,
		Speed = 1.5,
		StartTime = 0.14,
		FadeIn = 0.08,
		FadeOut = 0.2,
		TrailStart = 0.32,
		TrailEnd = 0.56,
		Fallback = "Slash1",
	} :: Track,
	GreatswordAttack2 = {
		AnimationId = "rbxassetid://89641912027126",
		Source = "Greatsword_Attack2",
		Priority = Enum.AnimationPriority.Action,
		Speed = 1.5,
		StartTime = 0.14,
		FadeIn = 0.08,
		FadeOut = 0.2,
		TrailStart = 0.3,
		TrailEnd = 0.56,
		Fallback = "Slash2",
	} :: Track,
	GreatswordAttack3 = {
		AnimationId = "rbxassetid://114601251027394",
		Source = "Greatsword_Attack3",
		Priority = Enum.AnimationPriority.Action2,
		Speed = 1.5,
		StartTime = 0.12,
		FadeIn = 0.08,
		FadeOut = 0.25,
		TrailStart = 0.48,
		TrailEnd = 0.68,
		Fallback = "Slash3",
	} :: Track,
	GreatswordDash = {
		AnimationId = "rbxassetid://138316174842193",
		Source = "Greatsword_Dash",
		Priority = Enum.AnimationPriority.Action2,
		FadeIn = 0.08,
		FadeOut = 0.15,
		Speed = 1.1,
		Fallback = "Dash",
	} :: Track,
	GreatswordParry = {
		AnimationId = "rbxassetid://74446327352097",
		Source = "Greatsword_Parry",
		Priority = Enum.AnimationPriority.Action2,
		FadeIn = 0.08,
		FadeOut = 0.15,
		TrailStart = 0.02,
		TrailEnd = 0.18,
		Fallback = "Parry",
	} :: Track,
	GreatswordEquip = {
		AnimationId = "rbxassetid://135285222217619",
		Source = "Greatsword_Equip",
		Priority = Enum.AnimationPriority.Action,
		FadeIn = 0.12,
		FadeOut = 0.2,
		Fallback = "Equip",
	} :: Track,
} :: { [string]: Track }

-- Какое действие играет каждый удар комбо игрока.
AnimationsConfig.ComboClips = { "Slash1", "Slash2", "Slash3" }

-- Наборы анимаций по типу оружия (Weapons[*].Type): базовое имя трека → трек этого типа.
-- Чего нет в наборе — играет общий трек.
AnimationsConfig.WeaponSets = {
	-- Сначала ищется набор Weapons[*].Stance, потом набор по Type. IdleSafe — Idle в безопасной зоне.
	OneHandedSword = { Idle = "SwordStance" },
	Katana = { Idle = "KatanaStance", IdleSafe = "KatanaIdle", Block = "KatanaBlock" },
	Rapier = { Idle = "RapierStance" },
	Scythe = { Idle = "ScytheStance", IdleSafe = "ScytheIdle", Block = "ScytheBlock" },
	TwoHandedSword = {
		Idle = "GreatswordIdle",
		Walk = "GreatswordMove",
		Run = "GreatswordMove",
		Sprint = "GreatswordMove",
		Block = "GreatswordBlock",
		Slash1 = "GreatswordAttack1",
		Slash2 = "GreatswordAttack2",
		Slash3 = "GreatswordAttack3",
		Dash = "GreatswordDash",
		Parry = "GreatswordParry",
		Equip = "GreatswordEquip",
		Stagger = "GreatswordStagger",
		Air = "GreatswordAir", -- прыжок/падение; без этого ключа в воздухе играет штатный Animate
	},
} :: { [string]: { [string]: string } }

-- Имена маркеров (Animation Events). Генераторы studio_scripts/ уже ставят их в KeyframeSequence;
-- в Animation Editor: правая кнопка по шкале времени → Add Animation Event → имя ровно как здесь.
--   HitStart / HitEnd — окно удара: след клинка и VFX (без маркеров — окно TrailStart/TrailEnd);
--   ComboWindow — с этого момента клик во время удара буферизуется в следующий удар комбо,
--                 клики раньше игнорируются (защита от спама). Без маркера буфер открыт весь удар.
AnimationsConfig.Markers = {
	HitStart = "HitStart",
	HitEnd = "HitEnd",
	ComboWindow = "ComboWindow",
}

-- Темп удара под оружие: Speed × (Recovery базового меча / Recovery удара), в пределах [Min, Max].
-- Кинжал (Recovery меньше) машет быстрее, коса и двуручник — медленнее.
AnimationsConfig.ComboSpeed = {
	Enabled = true,
	Min = 0.85,
	Max = 1.3,
}

-- Выбор цикла движения и его темп (AdjustSpeed = скорость / RefSpeed в пределах [Min, Max]).
AnimationsConfig.Locomotion = {
	MoveThreshold = 2, -- ниже этой горизонтальной скорости (стад/с) персонаж стоит
	WalkMaxSpeed = 13, -- медленнее — Walk (тач-стик не до упора, блок на ходу), быстрее — Run
	SpeedSmoothing = 10, -- насколько быстро темп догоняет скорость (1/с): без рывков шага
	Walk = { RefSpeed = 10, Min = 0.7, Max = 1.3 },
	Run = { RefSpeed = 18, Min = 0.8, Max = 1.5 },
	Sprint = { RefSpeed = 25, Min = 0.8, Max = 1.4 },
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
