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
	Inventory: { Item },
}

return {}
