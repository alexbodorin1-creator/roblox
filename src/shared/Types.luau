--!strict

export type StatName = "MaxHealth" | "Defense" | "WalkSpeed"

export type ItemType = "Artifact"

export type Item = {
	uid: string,
	itemId: string,
	type: ItemType,
	rarity: string,
	equipped: boolean,
}

export type Profile = {
	Version: number,
	Gold: number,
	Floor: number,
	Xp: number, -- накопленный опыт, уровень вычисляется (Config/Progression)
	Sp: number, -- skill points: не потрачены, дерево навыков позже
	Cp: number, -- characteristic points: под STR/AGI/VIT позже
	Inventory: { Item },
	OwnedWeapons: { string }, -- Id из Config/Weapons (DefaultId есть всегда)
	EquippedWeapon: string,
	Stacks: { [string]: number }, -- Id товара из Config/Shop → количество (расходники, материалы)
}

-- Боевое состояние игрока, видимое клиенту.
export type CombatStateName = "Idle" | "Blocking" | "Dashing" | "Sprinting" | "Stunned" | "Dead"

export type CombatStats = {
	Health: number,
	MaxHealth: number,
	Stamina: number,
	MaxStamina: number,
	State: CombatStateName,
}

-- Полезная нагрузка CombatEvent: kind из Remotes.CombatEventKind + необязательные поля.
export type CombatEvent = {
	kind: string,
	character: Model?, -- кто выполнил действие (Swing)
	target: Model?, -- по кому попали
	combo: number?,
	damage: number?,
	position: Vector3?,
	targetHealth: number?,
	targetMaxHealth: number?,
	targetName: string?,
	reason: string?,
	duration: number?,
	direction: Vector3?, -- рывок (DashPerformed)
	enabled: boolean?, -- PvpChanged
	pending: boolean?, -- PvpChanged: включение ждёт задержку
}

export type PartyMember = {
	userId: number,
	name: string,
}

export type PartyState = {
	inParty: boolean,
	leaderUserId: number?,
	size: number,
	members: { PartyMember },
	bossSplitMode: string?, -- "Equal" | "Damage"
	moneyBonus: number, -- множитель к деньгам (1 = без бонуса)
	xpBonus: number, -- множитель к опыту
	bonusMembers: number, -- сколько участников дают бонус сверх лидера
}

export type PartyInvite = {
	inviterName: string,
	partySize: number,
	expiresAt: number,
}

export type PartyNotice = {
	ok: boolean,
	text: string,
}

return {}
