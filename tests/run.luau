--!strict

local suites = {
	require("./progression_spec"),
	require("./loot_spec"),
	require("./profile_schema_spec"),
	require("./party_rewards_spec"),
}

local total = 0
for _, suite in suites do
	total += suite()
end

print(("OK: %d проверок"):format(total))
