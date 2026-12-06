-- Sanity checks for shared configuration: catches typos and impossible
-- tuning before anyone opens Studio.

local AbilityConfig = require(SHARED.Config.AbilityConfig)
local CombatConfig = require(SHARED.Config.CombatConfig)
local GameConfig = require(SHARED.Config.GameConfig)
local InputConfig = require(SHARED.Config.InputConfig)
local PlayerConfig = require(SHARED.Config.PlayerConfig)
local QuestConfig = require(SHARED.Config.QuestConfig)

describe("GameConfig", function()
	it("has a semantic version", function()
		if not string.match(GameConfig.Version, "^%d+%.%d+%.%d+$") then
			error("bad version " .. tostring(GameConfig.Version))
		end
	end)

	it("keeps unbuilt features switched off and built ones on", function()
		expectEqual(GameConfig.Features.Abilities, false, "Abilities")
		expectEqual(GameConfig.Features.Quests, true, "Quests (Stage 4)")
		expectEqual(GameConfig.Features.Boss, true, "Boss (Stage 3)")
	end)
end)

describe("PlayerConfig", function()
	it("EXP curve strictly increases", function()
		for level = 1, PlayerConfig.MaxLevel - 1 do
			if PlayerConfig.ExpToNext(level + 1) <= PlayerConfig.ExpToNext(level) then
				error("ExpToNext not increasing at level " .. level)
			end
		end
	end)

	it("max health grows with level from the base", function()
		expectEqual(PlayerConfig.MaxHealthFor(1), PlayerConfig.BaseHealth, "level 1")
		if PlayerConfig.MaxHealthFor(10) <= PlayerConfig.MaxHealthFor(9) then
			error("max health does not grow")
		end
	end)

	it("data template has every saved field", function()
		for _, field in
			{ "Version", "Level", "Exp", "Coins", "Weapon", "UnlockedAbilities", "Quests", "Stats" }
		do
			if PlayerConfig.DataTemplate[field] == nil then
				error("template missing " .. field)
			end
		end
	end)

	it("session lock outlives autosave and retries are bounded", function()
		if PlayerConfig.SessionLockTimeout <= PlayerConfig.AutosaveInterval then
			error("lock would expire between autosaves")
		end
		if PlayerConfig.LoadRetries < 1 or PlayerConfig.SaveRetries < 1 then
			error("need at least one retry")
		end
	end)
end)

describe("AbilityConfig", function()
	it("has exactly one skill per slot Skill1..Skill4, each bound in InputConfig", function()
		for i = 1, 4 do
			local slot = "Skill" .. i
			if not AbilityConfig.BySlot[slot] then
				error("no skill in " .. slot)
			end
			if not InputConfig[slot] then
				error(slot .. " has no input binding")
			end
		end
		local count = 0
		for _ in AbilityConfig.Skills do
			count += 1
		end
		expectEqual(count, 4, "skill count")
	end)

	it("every skill has the fields AbilityService will read", function()
		local required = {
			"DisplayName",
			"Slot",
			"Kind",
			"Energy",
			"Cooldown",
			"Damage",
			"Range",
			"Radius",
			"Windup",
			"Lockout",
			"Stun",
			"Knockback",
			"Lift",
			"UnlockLevel",
			"Animation",
			"Sound",
		}
		for id, skill in AbilityConfig.Skills do
			for _, field in required do
				if skill[field] == nil then
					error(id .. " missing " .. field)
				end
			end
			if skill.Energy > PlayerConfig.MaxEnergy then
				error(id .. " costs more energy than the player can hold")
			end
		end
	end)

	it("ultimate lockout respects the cinematic limit", function()
		for id, skill in AbilityConfig.Skills do
			if skill.Kind == "Ultimate" and skill.Lockout > AbilityConfig.MaxUltimateLockout then
				error(id .. " locks the player too long")
			end
		end
	end)

	it("unlocking quest exists", function()
		if not QuestConfig.Quests[AbilityConfig.UnlockedBy] then
			error("unknown quest " .. AbilityConfig.UnlockedBy)
		end
	end)
end)

describe("QuestConfig", function()
	it("FirstVoyage follows the designed 8-step flow", function()
		local quest = QuestConfig.Quests.FirstVoyage
		local kinds = {}
		for _, stage in quest.Stages do
			table.insert(kinds, stage.Kind)
		end
		expectEqual(
			table.concat(kinds, ","),
			"Talk,Train,Defeat,Defeat,Discover,Enter,DefeatBoss,Talk",
			"stages"
		)
	end)

	it("stages carry the data their kind needs", function()
		local needs = {
			Talk = "NpcId",
			Train = "AttackId",
			Defeat = "Count",
			Discover = "Target",
			Enter = "Target",
			DefeatBoss = "BossId",
		}
		for questId, quest in QuestConfig.Quests do
			for index, stage in quest.Stages do
				if not needs[stage.Kind] then
					error(questId .. " stage " .. index .. " unknown kind " .. tostring(stage.Kind))
				end
				if stage[needs[stage.Kind]] == nil or not stage.Text then
					error(questId .. " stage " .. index .. " missing " .. needs[stage.Kind])
				end
			end
		end
	end)

	it("rewards are positive and unlock a real power", function()
		local rewards = QuestConfig.Quests.FirstVoyage.Rewards
		if rewards.Exp <= 0 or rewards.Coins <= 0 then
			error("non-positive reward")
		end
		expectEqual(rewards.UnlockPower, AbilityConfig.PowerId, "power")
	end)
end)

describe("CombatConfig / InputConfig", function()
	it("every combat action has a binding", function()
		for _, action in { "M1", "Heavy", "Block", "Dodge", "Sprint", "LockOn" } do
			if not InputConfig[action] then
				error("no binding for " .. action)
			end
		end
	end)

	it("dodge i-frames do not outlast its cooldown", function()
		if CombatConfig.Dodge.IFrames >= CombatConfig.Dodge.Cooldown then
			error("permanent invulnerability possible")
		end
	end)
end)
