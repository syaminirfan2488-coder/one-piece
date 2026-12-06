-- Iron Captain: phase selection, pattern choice and fairness rules
-- (telegraph lengths) checked against the real BossConfig.

local BossConfig = require(SHARED.Config.BossConfig)
local AttackRegistry = require(SHARED.Combat.AttackRegistry)
local BossLogic = require(SERVER.AI.BossLogic)

local SHAPED = { IC_Slam = true, IC_Charge = true, IC_Anchorfall = true }

describe("Boss phases", function()
	it("has exactly three phases", function()
		expectEqual(#BossConfig.Phases, 3, "phases")
	end)

	it("maps health to phases at the thresholds", function()
		expectEqual(BossLogic.phaseFor(1), 1, "full")
		expectEqual(BossLogic.phaseFor(0.67), 1, "just above 66%")
		expectEqual(BossLogic.phaseFor(0.66), 2, "at 66%")
		expectEqual(BossLogic.phaseFor(0.34), 2, "just above 33%")
		expectEqual(BossLogic.phaseFor(0.33), 3, "at 33%")
		expectEqual(BossLogic.phaseFor(0.01), 3, "nearly dead")
		expectEqual(BossLogic.phaseFor(0), 3, "zero")
	end)

	it("never goes back a phase", function()
		expectEqual(BossLogic.nextPhase(2, 0.9), 2, "healed above threshold")
		expectEqual(BossLogic.nextPhase(1, 0.5), 2, "advances")
		expectEqual(BossLogic.nextPhase(3, 1), 3, "stays final")
	end)

	it("gets harder every phase (faster windups, more poise)", function()
		for i = 2, #BossConfig.Phases do
			local previous, current = BossConfig.Phases[i - 1], BossConfig.Phases[i]
			assert(current.WindupScale <= previous.WindupScale, "windup scale should not grow")
			assert(current.Poise >= previous.Poise, "poise should not shrink")
		end
	end)

	it("only references patterns that exist", function()
		for index, phase in BossConfig.Phases do
			for _, name in phase.Patterns do
				assert(BossConfig.Patterns[name], `phase {index}: unknown pattern {name}`)
			end
		end
	end)

	it("unlocks Anchorfall only in the final phase", function()
		expectEqual(table.find(BossConfig.Phases[1].Patterns, "Anchorfall"), nil, "phase 1")
		expectEqual(table.find(BossConfig.Phases[2].Patterns, "Anchorfall"), nil, "phase 2")
		assert(table.find(BossConfig.Phases[3].Patterns, "Anchorfall"), "phase 3 has Anchorfall")
	end)
end)

describe("Boss pattern choice", function()
	local function first()
		return 0
	end

	it("respects distance bands", function()
		-- Far away in phase 1: only Charge reaches.
		expectEqual(BossLogic.choosePattern(1, 30, 0, {}, first), "Charge", "far")
		-- Close in phase 1: never Charge (MinRange 14).
		for roll = 0, 6.9, 0.5 do
			local pick = BossLogic.choosePattern(1, 5, 0, {}, function()
				return roll
			end)
			assert(pick ~= "Charge", "charge picked at melee range")
		end
	end)

	it("skips patterns on cooldown and returns nil when nothing fits", function()
		local readyAt = { Charge = 50 }
		expectEqual(BossLogic.choosePattern(1, 30, 10, readyAt, first), nil, "charge cooling down")
		expectEqual(BossLogic.choosePattern(1, 30, 60, readyAt, first), "Charge", "cooldown over")
	end)

	it("weights the roll", function()
		-- Phase 1 at 5 studs: CleaveCombo (3) then Slam (2).
		expectEqual(
			BossLogic.choosePattern(1, 5, 0, {}, function()
				return 2.9
			end),
			"CleaveCombo",
			"low roll"
		)
		expectEqual(
			BossLogic.choosePattern(1, 5, 0, {}, function()
				return 3.1
			end),
			"Slam",
			"high roll"
		)
	end)
end)

describe("Boss fairness", function()
	it("registers all boss attacks without clashing with player attacks", function()
		for id in BossConfig.Attacks do
			assert(AttackRegistry.get(id) == BossConfig.Attacks[id], `{id} not registered`)
		end
		assert(AttackRegistry.get("M1_1"), "player attacks still registered")
	end)

	it("telegraphs every special attack for at least 0.5s in every phase", function()
		for id in SHAPED do
			for phase = 1, #BossConfig.Phases do
				local windup = BossLogic.effectiveWindup(id, phase)
				assert(windup >= 0.5, `{id} phase {phase}: {windup}s telegraph is too short`)
			end
		end
	end)

	it("gives every melee swing at least a 0.4s windup in every phase", function()
		for id in BossConfig.Attacks do
			if not SHAPED[id] then
				for phase = 1, #BossConfig.Phases do
					local windup = BossLogic.effectiveWindup(id, phase)
					assert(windup >= 0.4, `{id} phase {phase}: {windup}s windup is too short`)
				end
			end
		end
	end)

	it("makes every guard-breaking attack a shaped (marked) attack", function()
		for id, attack in BossConfig.Attacks do
			if attack.GuardBreak then
				assert(SHAPED[id], `{id} breaks guard without a ground marker`)
			end
		end
	end)

	it("keeps the charge lane short enough to sidestep", function()
		assert(BossConfig.Shapes.ChargeWidth <= 10, "lane too wide")
	end)
end)
