-- Unit tests for the shared attack resolver (the same code the server uses
-- for authority and the client uses for prediction).

local AttackResolver = require(SHARED.Combat.AttackResolver)
local CombatConfig = require(SHARED.Config.CombatConfig)

local function ctx(overrides)
	local base = {
		now = 100,
		comboIndex = 0,
		lastM1Time = 0,
		lastDodgeTime = 0,
		airborne = false,
		counterReady = false,
		isReady = function()
			return true
		end,
	}
	for k, v in overrides or {} do
		base[k] = v
	end
	return base
end

describe("M1 chain", function()
	it("starts at M1_1", function()
		local id, index = AttackResolver.resolve("M1", ctx())
		expectEqual(id, "M1_1", "attack")
		expectEqual(index, 1, "index")
	end)

	it("runs M1_1 -> M1_4 then resets", function()
		local c = ctx()
		local expected = { "M1_1", "M1_2", "M1_3", "M1_4" }
		for step = 1, 4 do
			local id, index = AttackResolver.resolve("M1", c)
			expectEqual(id, expected[step], "step " .. step)
			c.comboIndex = index
			c.lastM1Time = c.now
			c.now += 0.4
		end
		expectEqual(c.comboIndex, 0, "finisher ends the chain")
		local id = AttackResolver.resolve("M1", c)
		expectEqual(id, "M1_1", "chain restarts after finisher")
	end)

	it("resets after ComboResetTime of inactivity", function()
		local id = AttackResolver.resolve(
			"M1",
			ctx({
				comboIndex = 2,
				lastM1Time = 100 - CombatConfig.ComboResetTime - 0.01,
			})
		)
		expectEqual(id, "M1_1", "attack")
	end)

	it("continues inside the reset window", function()
		local id = AttackResolver.resolve("M1", ctx({ comboIndex = 2, lastM1Time = 99.5 }))
		expectEqual(id, "M1_3", "attack")
	end)

	it("only the finisher is flagged EndsCombo", function()
		expectEqual(CombatConfig.Attacks.M1_4.EndsCombo, true, "M1_4")
		expectEqual(CombatConfig.Attacks.M1_3.EndsCombo, nil, "M1_3")
	end)
end)

describe("Heavy / Launcher", function()
	it("Heavy with no chain is a standalone Heavy", function()
		expectEqual(AttackResolver.resolve("Heavy", ctx()), "Heavy", "attack")
	end)

	it("Heavy during a live chain becomes Launcher", function()
		local id, index = AttackResolver.resolve("Heavy", ctx({ comboIndex = 2, lastM1Time = 99.8 }))
		expectEqual(id, "Launcher", "attack")
		expectEqual(index, 0, "chain ends")
	end)

	it("Heavy after the chain expired is a normal Heavy", function()
		expectEqual(
			AttackResolver.resolve("Heavy", ctx({ comboIndex = 2, lastM1Time = 90 })),
			"Heavy",
			"attack"
		)
	end)

	it("Heavy on cooldown resolves to nothing", function()
		local id = AttackResolver.resolve(
			"Heavy",
			ctx({
				isReady = function(attackId)
					return attackId ~= "Heavy"
				end,
			})
		)
		expectEqual(id, nil, "attack")
	end)
end)

describe("Contextual attacks", function()
	it("airborne input is AirSlam", function()
		expectEqual(AttackResolver.resolve("M1", ctx({ airborne = true })), "AirSlam", "M1")
		expectEqual(AttackResolver.resolve("Heavy", ctx({ airborne = true })), "AirSlam", "Heavy")
	end)

	it("AirSlam on cooldown resolves to nothing and keeps the chain", function()
		local id, index = AttackResolver.resolve(
			"M1",
			ctx({
				airborne = true,
				comboIndex = 2,
				isReady = function()
					return false
				end,
			})
		)
		expectEqual(id, nil, "attack")
		expectEqual(index, 2, "chain index untouched")
	end)

	it("M1 right after a dodge is DashStrike", function()
		local id =
			AttackResolver.resolve("M1", ctx({ lastDodgeTime = 100 - CombatConfig.DashAttackWindow + 0.05 }))
		expectEqual(id, "DashStrike", "attack")
	end)

	it("DashStrike on cooldown falls back to the M1 chain", function()
		local id = AttackResolver.resolve(
			"M1",
			ctx({
				lastDodgeTime = 99.9,
				isReady = function(attackId)
					return attackId ~= "DashStrike"
				end,
			})
		)
		expectEqual(id, "M1_1", "attack")
	end)

	it("counter window overrides everything", function()
		expectEqual(
			AttackResolver.resolve("M1", ctx({ counterReady = true, airborne = true })),
			"Counter",
			"M1"
		)
		expectEqual(AttackResolver.resolve("Heavy", ctx({ counterReady = true })), "Counter", "Heavy")
	end)
end)

describe("Config sanity", function()
	it("every attack has the fields combat code reads", function()
		local required = {
			"Damage",
			"Windup",
			"Recovery",
			"HitboxSize",
			"HitboxOffset",
			"Stun",
			"Knockback",
			"Lift",
			"Lunge",
			"HitStop",
			"Shake",
			"Animation",
			"Sound",
		}
		for attackId, attack in CombatConfig.Attacks do
			for _, field in required do
				if attack[field] == nil then
					error(attackId .. " is missing " .. field)
				end
			end
			if attack.Windup <= 0 or attack.Damage <= 0 then
				error(attackId .. " has non-positive windup or damage")
			end
		end
	end)

	it("perfect block window is shorter than the counter window", function()
		-- Guards against tuning that makes perfect block trivially easy.
		if CombatConfig.Block.PerfectWindow >= CombatConfig.Block.CounterWindow then
			error("PerfectWindow should be shorter than CounterWindow")
		end
	end)
end)
