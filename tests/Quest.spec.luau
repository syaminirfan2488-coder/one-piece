--[[
	Quest engine rules (QuestLogic) on a local fixture quest. The game ships
	with no quests since the tutorial was removed, but the engine stays and
	must keep its guarantees: in-order stages, exactly-once rewards, repair of
	bad save data.
]]

local QuestConfig = require(SHARED.Config.QuestConfig)
local QuestLogic = require(SHARED.Quest.QuestLogic)
local EnemyConfig = require(SHARED.Config.EnemyConfig)
local NPCConfig = require(SHARED.Config.NPCConfig)
local IslandLayout = require(SERVER.Map.IslandLayout)

-- A fixture in the same shape as QuestConfig entries.
local quest = {
	DisplayName = "Fixture",
	Stages = {
		{ Kind = "Defeat", EnemyType = "Veteran", Count = 2, Text = "Defeat Veterans" },
		{ Kind = "Defeat", EnemyType = "Elite", Count = 1, Text = "Defeat the Elite" },
		{ Kind = "DefeatBoss", BossId = "IronCaptain", Text = "Defeat the Iron Captain" },
	},
}

local function play(entry, event)
	return QuestLogic.apply(quest, entry, event)
end

describe("Quest engine", function()
	it("runs start to finish with exactly one completion", function()
		local entry = QuestLogic.newEntry()
		local advances, completions = 0, 0
		local function step(event)
			local outcome = play(entry, event)
			if outcome.advanced then
				advances += 1
			end
			if outcome.questCompleted then
				completions += 1
			end
			return outcome
		end

		expectEqual(step({ kind = "Defeat", archetype = "Elite" }).changed, false, "elite early")
		expectEqual(step({ kind = "Defeat", archetype = "Veteran" }).advanced, false, "1st veteran")
		expectEqual(entry.Progress, 1, "progress")
		expectEqual(step({ kind = "Defeat", archetype = "Veteran" }).advanced, true, "2nd veteran")
		expectEqual(entry.Progress, 0, "progress reset for next stage")
		expectEqual(step({ kind = "Defeat", archetype = "Veteran" }).changed, false, "veteran again")
		expectEqual(step({ kind = "Defeat", archetype = "Elite" }).advanced, true, "elite")
		local final = step({ kind = "Defeat", archetype = "IronCaptain" })
		expectEqual(final.questCompleted, true, "complete")
		expectEqual(advances, #quest.Stages, "one advance per stage")
		expectEqual(completions, 1, "one completion")
		expectEqual(step({ kind = "Defeat", archetype = "IronCaptain" }).changed, false, "replay ignored")
	end)

	it("describes counted stages with progress", function()
		expectEqual(
			QuestLogic.describe(quest, { Stage = 1, Completed = false, Progress = 1 }),
			"Defeat Veterans (1/2)",
			"counted"
		)
		expectEqual(
			QuestLogic.describe(quest, { Stage = 2, Completed = false, Progress = 0 }),
			"Defeat the Elite",
			"single"
		)
		expectEqual(
			QuestLogic.describe(quest, { Stage = 3, Completed = true, Progress = 0 }),
			"Complete",
			"done"
		)
	end)
end)

describe("Quest save data repair", function()
	it("repairs junk without losing valid progress", function()
		local fixed = QuestLogic.sanitize(quest, { Stage = 2, Completed = false, Progress = 0 })
		expectEqual(fixed.Stage, 2, "kept stage")

		local junk = QuestLogic.sanitize(quest, { Stage = "x", Progress = -4 })
		expectEqual(junk.Stage, 1, "bad stage")
		expectEqual(junk.Progress, 0, "bad progress")
		expectEqual(junk.Completed, false, "not completed")

		local beyond = QuestLogic.sanitize(quest, { Stage = 99, Completed = false, Progress = 0 })
		expectEqual(beyond.Completed, true, "past the end counts as completed")
		expectEqual(beyond.Stage, #quest.Stages, "clamped")

		expectEqual(QuestLogic.sanitize(quest, nil).Stage, 1, "missing entry")
		local nan = QuestLogic.sanitize(quest, { Stage = 0 / 0, Progress = 0 / 0 })
		expectEqual(nan.Stage, 1, "NaN stage")
		expectEqual(nan.Progress, 0, "NaN progress")
	end)
end)

describe("Tutorial removed", function()
	it("has no Harbor Master Wren and no auto-started quest", function()
		expectEqual(NPCConfig.Npcs.HarborMasterWren, nil, "Wren NPC")
		expectEqual(IslandLayout.Npcs.HarborMasterWren, nil, "Wren stand")
		expectEqual(IslandLayout.QuestPoints.HarborMasterWren, nil, "Wren waypoint")
		for id, q in QuestConfig.Quests do
			assert(not q.AutoStart, id .. " starts automatically (forced tutorial)")
		end
	end)

	it("any configured quest still points at things that exist", function()
		for questId, q in QuestConfig.Quests do
			for index, stage in q.Stages do
				local where = `{questId} stage {index}`
				if stage.NpcId then
					assert(NPCConfig.Npcs[stage.NpcId], where .. ": unknown NPC")
				end
				if stage.EnemyType then
					assert(EnemyConfig.Archetypes[stage.EnemyType], where .. ": unknown enemy")
				end
			end
		end
	end)
end)
