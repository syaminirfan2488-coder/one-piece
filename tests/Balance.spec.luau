--[[
	Beatability model. A pure, deterministic check of the balance numbers:
	it walks the intended progression (training -> Veteran -> Elite ->
	treasure -> boss), works out the level the player has at each fight, and
	checks hits-to-die, combos-to-kill and punish windows against design
	targets. It does NOT simulate real play (no AI, ping or player skill); the
	win-rate targets still need playtesting in Studio (docs/TEST_PLAN.md).
]]

local PlayerConfig = require(SHARED.Config.PlayerConfig)
local CombatConfig = require(SHARED.Config.CombatConfig)
local EnemyConfig = require(SHARED.Config.EnemyConfig)
local BossConfig = require(SHARED.Config.BossConfig)
local QuestConfig = require(SHARED.Config.QuestConfig)

local A = CombatConfig.Attacks
local Archetypes = EnemyConfig.Archetypes
local Resist = CombatConfig.StunResistance

-- Base damage of a full 4-hit M1 chain.
local COMBO = A.M1_1.Damage + A.M1_2.Damage + A.M1_3.Damage + A.M1_4.Damage
-- Time a 4-hit chain takes (windups + recoveries, finisher lag excluded).
local COMBO_TIME = A.M1_1.Windup
	+ A.M1_1.Recovery
	+ A.M1_2.Windup
	+ A.M1_2.Recovery
	+ A.M1_3.Windup
	+ A.M1_3.Recovery
	+ A.M1_4.Windup
-- Time for two quick M1s (the minimum useful punish).
local TWO_HITS = A.M1_1.Windup + A.M1_1.Recovery + A.M1_2.Windup

-- Level reached after collecting `exp` total EXP from level 1.
local function levelAfter(exp: number): number
	local level = 1
	while level < PlayerConfig.MaxLevel and exp >= PlayerConfig.ExpToNext(level) do
		exp -= PlayerConfig.ExpToNext(level)
		level += 1
	end
	return level
end

-- Level the player is at when each opponent is first fought, following the
-- quest with no extra grinding.
local function progression()
	local stages = QuestConfig.Quests.FirstVoyage.Stages
	local exp = 0
	local levels = {}
	for _, stage in stages do
		if stage.Kind == "Defeat" then
			levels[stage.EnemyType] = levelAfter(exp)
			exp += Archetypes[stage.EnemyType].Rewards.Exp
		elseif stage.Kind == "DefeatBoss" then
			levels[stage.BossId] = levelAfter(exp)
		end
		if stage.Reward then
			exp += stage.Reward.Exp
		end
	end
	return levels
end

local function enemyHit(attackId: string, archetype: string): number
	return A[attackId].Damage * (Archetypes[archetype].DamageMultiplier or 1)
end

-- Hits of `damage` a player at `level` survives from full health.
local function hitsToDie(level: number, damage: number): number
	local hp = PlayerConfig.MaxHealthFor(level)
	return math.ceil(hp / (damage * PlayerConfig.DamageTakenMultiplierFor(level)))
end

local function combosToKill(level: number, health: number): number
	return health / (COMBO * PlayerConfig.DamageMultiplierFor(level))
end

local LEVELS = progression()

describe("Balance: progression", function()
	it("the player grows stronger before each harder opponent", function()
		local v, e, b = LEVELS.Veteran, LEVELS.Elite, LEVELS.IronCaptain
		assert(v and e and b, "every opponent is on the quest path")
		assert(v < e and e < b, `levels should rise: Veteran {v}, Elite {e}, boss {b}`)
		print(`  [balance] level on arrival: Veteran {v}, Elite {e}, Iron Captain {b}`)
	end)

	it("levels make the player tougher AND hit harder (server-applied)", function()
		assert(PlayerConfig.MaxHealthFor(3) > PlayerConfig.MaxHealthFor(1), "health")
		assert(PlayerConfig.DamageMultiplierFor(3) > PlayerConfig.DamageMultiplierFor(1), "damage")
		assert(PlayerConfig.DamageTakenMultiplierFor(3) < PlayerConfig.DamageTakenMultiplierFor(1), "defense")
		assert(PlayerConfig.DamageTakenMultiplierFor(99) >= 1 - PlayerConfig.MaxDefense, "defense is capped")
		assert(PlayerConfig.DamageTakenMultiplierFor(PlayerConfig.MaxLevel) > 0, "never invincible")
	end)

	it("rewards grow with difficulty", function()
		local v, e = Archetypes.Veteran.Rewards, Archetypes.Elite.Rewards
		local b = BossConfig.Rewards
		assert(v.Exp < e.Exp and e.Exp < b.Exp, "exp")
		assert(v.Coins < e.Coins and e.Coins < b.Coins, "coins")
	end)
end)

describe("Balance: Veteran (easy)", function()
	local level = LEVELS.Veteran or 1

	it("the player survives many mistakes", function()
		local m1, heavy =
			hitsToDie(level, enemyHit("M1_1", "Veteran")), hitsToDie(level, enemyHit("Heavy", "Veteran"))
		print(`  [balance] Veteran @Lv{level}: player dies after {m1} slashes or {heavy} heavies`)
		assert(m1 >= 20, `only {m1} slashes to die`)
		assert(heavy >= 8, `only {heavy} heavies to die`)
	end)

	it("goes down in a handful of combos", function()
		local combos = combosToKill(level, Archetypes.Veteran.Rig.MaxHealth)
		print(`  [balance] Veteran: {string.format("%.1f", combos)} full combos to defeat`)
		assert(combos <= 6, `takes {combos} combos`)
	end)
end)

describe("Balance: Elite (medium)", function()
	local level = LEVELS.Elite or 2

	it("punishes mistakes but leaves room to learn", function()
		local m1, heavy =
			hitsToDie(level, enemyHit("M1_1", "Elite")), hitsToDie(level, enemyHit("Heavy", "Elite"))
		print(`  [balance] Elite @Lv{level}: player dies after {m1} slashes or {heavy} heavies`)
		assert(m1 >= 12 and m1 <= 30, `{m1} slashes to die`)
		assert(heavy >= 5, `only {heavy} heavies to die`)
	end)

	it("is a longer fight than the Veteran, but not a slog", function()
		local combos = combosToKill(level, Archetypes.Elite.Rig.MaxHealth)
		print(`  [balance] Elite: {string.format("%.1f", combos)} full combos to defeat`)
		assert(combos > combosToKill(LEVELS.Veteran, Archetypes.Veteran.Rig.MaxHealth), "harder than Veteran")
		assert(combos <= 14, `takes {combos} combos`)
	end)
end)

describe("Balance: enemy punish windows and stun-locks", function()
	it("every enemy pattern ends with time to punish", function()
		for name, config in Archetypes do
			if config.Brain ~= "Melee" then
				continue
			end
			for _, pattern in config.AI.Patterns do
				local last = if pattern[#pattern] == "Heavy" then A.Heavy else A.M1_2
				local window = last.Recovery * (config.RecoveryScale or 1) + config.AI.PatternPause[1]
				assert(window >= TWO_HITS * 2, `{name}: {window}s after a pattern`)
				-- The player's stun from the last hit ends well before the next pattern.
				local lockout = if last.Knockdown then Resist.KnockdownTime else last.Stun
				assert(lockout < window, `{name}: stunned {lockout}s, next attack in {window}s`)
			end
		end
	end)
end)

describe("Balance: Iron Captain (hard but beatable)", function()
	local level = LEVELS.IronCaptain or 3
	local Boss = BossConfig.Attacks

	it("has three phases that differ by patterns, not big multipliers", function()
		expectEqual(#BossConfig.Phases, 3, "phases")
		local previous = 0
		for index, phase in BossConfig.Phases do
			assert(phase.DamageMultiplier <= 1.25, `phase {index} damage x{phase.DamageMultiplier}`)
			assert(phase.WindupScale >= 0.85, `phase {index} windup x{phase.WindupScale}`)
			assert(#phase.Patterns >= previous, `phase {index} should not lose patterns`)
			previous = #phase.Patterns
		end
		local last = BossConfig.Phases[3].Patterns
		assert(table.find(last, "Anchorfall"), "final phase adds a new move")
	end)

	it("the player survives several of the hardest hits in the final phase", function()
		local worst = 0
		for _, attack in Boss do
			worst = math.max(worst, attack.Damage)
		end
		local mult = BossConfig.Phases[3].DamageMultiplier
		local hits = hitsToDie(level, worst * mult)
		local cleaves = hitsToDie(level, Boss.IC_Cleave1.Damage * BossConfig.Phases[1].DamageMultiplier)
		print(
			`  [balance] Boss @Lv{level}: dies after {hits} of its biggest phase-3 hits, {cleaves} phase-1 cleaves`
		)
		assert(hits >= 7, `only {hits} big hits to die`)
		assert(cleaves >= 12, `only {cleaves} cleaves to die`)
	end)

	it("can be worn down in a reasonable fight", function()
		local combos = combosToKill(level, Archetypes.IronCaptain.Rig.MaxHealth)
		print(`  [balance] Boss: {string.format("%.1f", combos)} full combos to defeat`)
		assert(combos > combosToKill(LEVELS.Elite, Archetypes.Elite.Rig.MaxHealth), "harder than the Elite")
		assert(combos <= 40, `takes {combos} combos`)
	end)

	it("leaves a punish window after every attack, even in phase III", function()
		local minPause = math.huge
		for _, phase in BossConfig.Phases do
			minPause = math.min(minPause, phase.PatternPause[1])
		end
		-- Combo enders and specials leave at least a full player combo.
		for _, id in { "IC_Cleave3", "IC_Slam", "IC_Charge", "IC_Anchorfall" } do
			local window = Boss[id].Recovery + minPause
			assert(window >= COMBO_TIME, `{id}: {window}s < {COMBO_TIME}s combo`)
			local lockout = if Boss[id].Knockdown then Resist.KnockdownTime else Boss[id].Stun
			assert(lockout < window, `{id}: player is still down when the boss acts again`)
		end
	end)
end)
