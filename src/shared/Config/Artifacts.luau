--!strict

export type ArtifactDefinition = {
	name: string,
	rarity: string,
	description: string,
	modifiers: { [string]: number },
}

local definitions: { [string]: ArtifactDefinition } = {
	iron_heart = {
		name = "Железное сердце",
		rarity = "Common",
		description = "+40 к максимальному здоровью",
		modifiers = { MaxHealth = 40 },
	},
	swift_anklet = {
		name = "Браслет скорости",
		rarity = "Uncommon",
		description = "+3 к скорости передвижения",
		modifiers = { WalkSpeed = 3 },
	},
	guardian_plate = {
		name = "Латный нагрудник",
		rarity = "Uncommon",
		description = "+4 к защите",
		modifiers = { Defense = 4 },
	},
	titan_heart = {
		name = "Сердце титана",
		rarity = "Rare",
		description = "+120 к здоровью и +2 к защите",
		modifiers = { MaxHealth = 120, Defense = 2 },
	},
}

local Artifacts = {}

function Artifacts.get(itemId: string): ArtifactDefinition?
	return definitions[itemId]
end

return Artifacts
