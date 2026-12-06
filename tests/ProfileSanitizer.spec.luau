-- Loaded save profiles are repaired before use.

local ProfileSanitizer = require(SERVER.Utilities.ProfileSanitizer)
local PlayerConfig = require(SHARED.Config.PlayerConfig)

local TEMPLATE = PlayerConfig.DataTemplate
local MAX = PlayerConfig.MaxLevel

local function fresh()
	return {
		Version = 1,
		Level = 3,
		Exp = 40,
		Coins = 120,
		Weapon = "Cutlass",
		UnlockedAbilities = { Tidecaller = true },
		Quests = { FirstVoyage = { Stage = 2, Completed = false, Progress = 0 } },
		Stats = { EnemiesDefeated = 4, BossesDefeated = 0 },
	}
end

describe("ProfileSanitizer", function()
	it("leaves a clean profile untouched", function()
		local data = fresh()
		local fixes = ProfileSanitizer.sanitize(data, TEMPLATE, MAX)
		expectEqual(#fixes, 0, "fixes")
		expectEqual(data.Level, 3, "level")
		expectEqual(data.UnlockedAbilities.Tidecaller, true, "unlock kept")
	end)

	it("fills keys added to the template later", function()
		local data = fresh()
		data.Stats = { EnemiesDefeated = 4 } -- older save without BossesDefeated
		data.Weapon = nil
		ProfileSanitizer.sanitize(data, TEMPLATE, MAX)
		expectEqual(data.Stats.BossesDefeated, 0, "new stat")
		expectEqual(data.Weapon, "Cutlass", "weapon default")
	end)

	it("replaces wrongly typed values with defaults", function()
		local data = fresh()
		data.Level = "99"
		data.Weapon = 12
		data.Quests = "broken"
		data.Stats = 5
		local fixes = ProfileSanitizer.sanitize(data, TEMPLATE, MAX)
		assert(#fixes >= 4, "reported fixes")
		expectEqual(data.Level, 1, "level")
		expectEqual(data.Weapon, "Cutlass", "weapon")
		expectEqual(type(data.Quests), "table", "quests")
		expectEqual(data.Stats.EnemiesDefeated, 0, "stats")
	end)

	it("clamps numbers into range and removes NaN / infinity", function()
		local data = fresh()
		data.Level = 1e9
		data.Exp = 0 / 0
		data.Coins = -50
		data.Stats.EnemiesDefeated = math.huge
		ProfileSanitizer.sanitize(data, TEMPLATE, MAX)
		expectEqual(data.Level, MAX, "level capped")
		expectEqual(data.Exp, 0, "NaN exp")
		expectEqual(data.Coins, 0, "negative coins")
		expectEqual(data.Stats.EnemiesDefeated, 0, "infinite stat")
	end)

	it("drops junk ability and quest entries", function()
		local data = fresh()
		data.UnlockedAbilities.Fake = "yes"
		data.UnlockedAbilities[1] = true
		data.Quests.Bad = 7
		ProfileSanitizer.sanitize(data, TEMPLATE, MAX)
		expectEqual(data.UnlockedAbilities.Fake, nil, "string flag removed")
		expectEqual(data.UnlockedAbilities[1], nil, "numeric key removed")
		expectEqual(data.UnlockedAbilities.Tidecaller, true, "real unlock kept")
		expectEqual(data.Quests.Bad, nil, "junk quest removed")
		expectEqual(data.Quests.FirstVoyage.Stage, 2, "real quest kept")
	end)

	it("never shares tables with the template", function()
		local data = {}
		ProfileSanitizer.sanitize(data, TEMPLATE, MAX)
		data.Stats.EnemiesDefeated = 10
		expectEqual(TEMPLATE.Stats.EnemiesDefeated, 0, "template untouched")
	end)
end)
