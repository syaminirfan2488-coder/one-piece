-- Enemy archetype data sanity and readability rules.

local EnemyConfig = require(SHARED.Config.EnemyConfig)
local AttackRegistry = require(SHARED.Combat.AttackRegistry)

local OPPONENTS = { "Veteran", "Elite", "IronCaptain" }

describe("Enemy archetypes", function()
	it("defines exactly three opponents: Veteran, Elite and the boss", function()
		for _, name in OPPONENTS do
			assert(EnemyConfig.Archetypes[name], "missing " .. name)
		end
		-- Everything else must be a training dummy (no reward, no melee AI).
		local opponents = 0
		for name, config in EnemyConfig.Archetypes do
			if config.Rewards or config.Boss then
				opponents += 1
				assert(table.find(OPPONENTS, name), "unexpected opponent " .. name)
			end
		end
		expectEqual(opponents, #OPPONENTS, "opponent count")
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

	it("orders the opponents easy -> medium -> hard", function()
		local A = EnemyConfig.Archetypes
		local veteran, elite, boss = A.Veteran, A.Elite, A.IronCaptain
		assert(elite.Poise and elite.Poise > 0, "elite has poise")
		assert(veteran.Poise == nil, "veteran can always be interrupted")
		assert(veteran.Rig.MaxHealth < elite.Rig.MaxHealth, "elite health")
		assert(elite.Rig.MaxHealth < boss.Rig.MaxHealth, "boss health")
		assert(veteran.DamageMultiplier < elite.DamageMultiplier, "elite hits harder")
		assert(veteran.WindupScale > elite.WindupScale, "veteran telegraphs longer")
		assert(veteran.AI.PatternPause[1] > elite.AI.PatternPause[1], "veteran pauses longer")
		assert(veteran.Rewards.Exp < elite.Rewards.Exp, "elite pays more")
		assert(boss.Boss == true, "boss flag")
	end)

	it("leaves a punish window after every regular enemy attack", function()
		for name, config in EnemyConfig.Archetypes do
			if config.Brain == "Melee" then
				assert((config.RecoveryScale or 1) >= 1.5, name .. ": recovery too short to punish")
				assert(config.AI.ReactiveBlockChance <= 0.2, name .. ": parries too often")
				assert(config.AI.DetectRange <= 30, name .. ": notices players from too far away")
			end
		end
	end)

	it("limits how many enemies attack one player at once", function()
		for name, config in EnemyConfig.Archetypes do
			if config.AI then
				assert(config.AI.MaxAttackers <= 3, name .. ": MaxAttackers too high")
			end
		end
	end)
end)
