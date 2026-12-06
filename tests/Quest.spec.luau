-- The First Voyage, played end to end through the real QuestLogic rules.

local QuestConfig = require(SHARED.Config.QuestConfig)
local QuestLogic = require(SHARED.Quest.QuestLogic)
local EnemyConfig = require(SHARED.Config.EnemyConfig)
local NPCConfig = require(SHARED.Config.NPCConfig)
local AttackRegistry = require(SHARED.Combat.AttackRegistry)
local IslandLayout = require(SERVER.Map.IslandLayout)

local quest = QuestConfig.Quests.FirstVoyage

local function play(entry, event)
	return QuestLogic.apply(quest, entry, event)
end

describe("First Voyage walkthrough", function()
	it("runs start to finish with exactly one completion per stage", function()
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

		expectEqual(step({ kind = "Talk", npcId = "HarborMasterWren" }).advanced, true, "talk")
		expectEqual(entry.Stage, 2, "now training")
		step({ kind = "Hit", attackId = "M1_1", archetype = "TrainingDummy" }) -- wrong attack
		expectEqual(entry.Stage, 2, "M1_1 does not count")
		step({ kind = "Hit", attackId = "M1_4", archetype = "GuardDummy" }) -- wrong target
		expectEqual(entry.Stage, 2, "guard dummy does not count")
		expectEqual(
			step({ kind = "Hit", attackId = "M1_4", archetype = "TrainingDummy" }).advanced,
			true,
			"train"
		)

		-- West: the Veteran. The Elite does not count yet (no skipping).
		expectEqual(step({ kind = "Defeat", archetype = "Elite" }).changed, false, "elite early")
		expectEqual(step({ kind = "Defeat", archetype = "Veteran" }).advanced, true, "veteran")
		expectEqual(entry.Progress, 0, "progress reset for next stage")
		-- East: the Elite. Another Veteran kill does not count for it.
		expectEqual(step({ kind = "Defeat", archetype = "Veteran" }).changed, false, "veteran again")
		expectEqual(step({ kind = "Defeat", archetype = "Elite" }).advanced, true, "elite")

		expectEqual(step({ kind = "Discover", target = "HiddenTreasure" }).advanced, true, "treasure")
		expectEqual(step({ kind = "Enter", target = "BossArena" }).advanced, true, "arena")
		expectEqual(step({ kind = "Defeat", archetype = "IronCaptain" }).advanced, true, "boss")
		local final = step({ kind = "Talk", npcId = "HarborMasterWren" })
		expectEqual(final.questCompleted, true, "complete")
		expectEqual(entry.Completed, true, "flag")
		expectEqual(advances, #quest.Stages, "one advance per stage")
		expectEqual(completions, 1, "one completion")

		-- Anything after completion is ignored: rewards cannot be paid twice.
		expectEqual(step({ kind = "Talk", npcId = "HarborMasterWren" }).changed, false, "replay talk")
		expectEqual(completions, 1, "still one completion")
	end)

	it("never skips ahead: future-stage events do nothing", function()
		local entry = QuestLogic.newEntry()
		expectEqual(play(entry, { kind = "Defeat", archetype = "IronCaptain" }).changed, false, "boss early")
		expectEqual(
			play(entry, { kind = "Discover", target = "HiddenTreasure" }).changed,
			false,
			"chest early"
		)
		expectEqual(entry.Stage, 1, "still stage 1")
	end)

	it("describes counted stages with progress", function()
		local entry = { Stage = 2, Completed = false, Progress = 0 }
		expectEqual(
			QuestLogic.describe(quest, entry),
			"Finish a full 4-hit combo on a Training Dummy",
			"single-count stage has no counter"
		)
		expectEqual(
			QuestLogic.describe(quest, { Stage = 3, Completed = false, Progress = 0 }),
			"Defeat the pirate Veteran at the west camp",
			"veteran stage"
		)
		expectEqual(
			QuestLogic.describe(quest, { Stage = #quest.Stages, Completed = true, Progress = 0 }),
			"Complete",
			"done"
		)
	end)
end)

describe("Quest save data repair", function()
	it("repairs junk without losing valid progress", function()
		local fixed = QuestLogic.sanitize(quest, { Stage = 3, Completed = false, Progress = 2 })
		expectEqual(fixed.Stage, 3, "kept stage")
		expectEqual(fixed.Progress, 2, "kept progress")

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

describe("Quest references", function()
	it("points at things that exist", function()
		for index, stage in quest.Stages do
			local where = "stage " .. index
			if stage.NpcId then
				assert(NPCConfig.Npcs[stage.NpcId], where .. ": unknown NPC " .. stage.NpcId)
			end
			if stage.EnemyType then
				assert(EnemyConfig.Archetypes[stage.EnemyType], where .. ": unknown enemy")
				assert(
					EnemyConfig.Archetypes[stage.EnemyType].Rewards,
					where .. ": enemy pays no reward, kills never credit"
				)
			end
			if stage.BossId then
				assert(EnemyConfig.Archetypes[stage.BossId], where .. ": unknown boss")
			end
			if stage.Kind == "Train" then
				assert(EnemyConfig.Archetypes[stage.Target], where .. ": unknown training target")
				assert(AttackRegistry.get(stage.AttackId), where .. ": unknown attack")
			end
			if stage.Kind == "Discover" or stage.Kind == "Enter" then
				assert(IslandLayout.QuestPoints[stage.Target], where .. ": no map point " .. stage.Target)
			end
			if stage.Kind == "Enter" then
				assert(IslandLayout.QuestPoints[stage.Target].radius, where .. ": zone needs a radius")
			end
			assert(stage.Waypoint and IslandLayout.QuestPoints[stage.Waypoint], where .. ": waypoint missing")
		end
		assert(IslandLayout.Npcs[quest.GiverNpc], "quest giver has no stand in the map")
	end)

	it("gives Talk stages dialogue and keeps lines short enough for phones", function()
		for index, stage in quest.Stages do
			if stage.Kind == "Talk" then
				assert(stage.Dialogue and #stage.Dialogue > 0, "stage " .. index .. " has no dialogue")
				for _, line in stage.Dialogue do
					assert(#line <= 120, "line too long for the dialogue box: " .. line)
				end
			end
		end
	end)
end)
