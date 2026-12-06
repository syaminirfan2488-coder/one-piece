-- Enemy archetype data sanity and readability rules.

local EnemyConfig = require(SHARED.Config.EnemyConfig)
local AttackRegistry = require(SHARED.Combat.AttackRegistry)

local REQUIRED = { "Deckhand", "Duelist", "BosunBrute", "IronCaptain" }

describe("Enemy archetypes", function()
	it("defines the three enemy types and the boss", function()
		for _, name in REQUIRED do
			assert(EnemyConfig.Archetypes[name], "missing " .. name)
		end
	end)

	it("gives every melee enemy complete AI data", function()
		for name, config in EnemyConfig.Archetypes do
			if config.Brain == "Melee" then
				local ai = config.AI
				assert(ai, name .. " has no AI table")
				for _, key in { "DetectRange", "LeashRange", "AttackRange", "ChaseSpeed", "MaxAttackers" } do
					assert(type(ai[key]) == "number", `{name}.AI.{key}`)
				end
				assert(ai.LeashRange > ai.DetectRange, name .. ": leash must exceed detect range")
				assert(#ai.Patterns > 0, name .. ": no patterns")
				for _, pattern in ai.Patterns do
					for _, input in pattern do
						assert(input == "M1" or input == "Heavy", `{name}: bad input {input}`)
					end
				end
				assert(ai.BlockChance + ai.ReactiveBlockChance <= 1, name .. ": block chances exceed 1")
				assert(config.Rewards and config.Rewards.Exp > 0, name .. ": no rewards")
			end
		end
	end)

	it("slows every enemy windup to at least the glint threshold (readable, always telegraphed)", function()
		for name, config in EnemyConfig.Archetypes do
			if config.Brain == "Melee" then
				for _, pattern in config.AI.Patterns do
					for _, input in pattern do
						local id = if input == "Heavy" then "Heavy" else "M1_1"
						local windup = AttackRegistry.get(id).Windup * (config.WindupScale or 1)
						assert(windup >= EnemyConfig.GlintThreshold, `{name} {input}: {windup}s`)
					end
				end
			end
		end
	end)

	it("makes the elite armoured and the boss tougher still", function()
		local brute, boss = EnemyConfig.Archetypes.BosunBrute, EnemyConfig.Archetypes.IronCaptain
		assert(brute.Poise and brute.Poise > 0, "brute has poise")
		assert(boss.Rig.MaxHealth > brute.Rig.MaxHealth, "boss health")
		assert(boss.Boss == true, "boss flag")
	end)

	it("limits how many enemies attack one player at once", function()
		for name, config in EnemyConfig.Archetypes do
			if config.AI then
				assert(config.AI.MaxAttackers <= 3, name .. ": MaxAttackers too high")
			end
		end
	end)
end)
