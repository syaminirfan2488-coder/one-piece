-- Unit tests for the defence rules (dodge, block, perfect block, guard break,
-- stun resistance, poise). Uses the real CombatConfig values.

local CombatConfig = require(SHARED.Config.CombatConfig)
local DefenseResolver = require(SHARED.Combat.DefenseResolver)

local Block = CombatConfig.Block
local Resist = CombatConfig.StunResistance
local M1 = CombatConfig.Attacks.M1_1
local Heavy = CombatConfig.Attacks.Heavy

local function defender(overrides)
	local d = {
		now = 100,
		iframesUntil = 0,
		blocking = false,
		blockStart = 0,
		guard = Block.MaxGuard,
		facingDot = 1,
	}
	for k, v in overrides or {} do
		d[k] = v
	end
	return d
end

describe("DefenseResolver.resolve", function()
	it("undefended hit lands in full", function()
		local v = DefenseResolver.resolve(M1, defender())
		expectEqual(v.result, "Hit", "result")
		expectEqual(v.damageScale, 1, "damage")
	end)

	it("i-frames dodge everything, even heavies", function()
		expectEqual(
			DefenseResolver.resolve(Heavy, defender({ iframesUntil = 100.1 })).result,
			"Dodged",
			"heavy"
		)
	end)

	it("a dodge pressed just after the hit still counts (favour-the-defender resolution)", function()
		-- Hit connected at t=100; the dodge request arrived at t=100.08.
		local d = defender({ iframesUntil = 100.08 + CombatConfig.Dodge.IFrames })
		expectEqual(DefenseResolver.resolve(M1, d).result, "Dodged", "late dodge")
	end)

	it("expired i-frames do not dodge", function()
		expectEqual(DefenseResolver.resolve(M1, defender({ iframesUntil = 99.99 })).result, "Hit", "result")
	end)

	it("block raised inside the window is perfect", function()
		local v = DefenseResolver.resolve(
			M1,
			defender({ blocking = true, blockStart = 100 - Block.PerfectWindow + 0.01 })
		)
		expectEqual(v.result, "PerfectBlock", "result")
		expectEqual(v.damageScale, 0, "no damage")
	end)

	it("block raised just after the hit (ping) is still perfect", function()
		expectEqual(
			DefenseResolver.resolve(M1, defender({ blocking = true, blockStart = 100.1 })).result,
			"PerfectBlock",
			"late block"
		)
	end)

	it("perfect block beats GuardBreak attacks too", function()
		expectEqual(
			DefenseResolver.resolve(Heavy, defender({ blocking = true, blockStart = 100 })).result,
			"PerfectBlock",
			"heavy"
		)
	end)

	it("held block is a normal block with chip damage and guard loss", function()
		local v = DefenseResolver.resolve(M1, defender({ blocking = true, blockStart = 90 }))
		expectEqual(v.result, "Block", "result")
		expectEqual(v.damageScale, Block.ChipDamage, "chip")
		expectEqual(v.guardAfter, Block.MaxGuard - M1.Damage * Block.GuardDamageMultiplier, "guard")
	end)

	it("spam-protected block (blockStart = -inf) never perfects", function()
		expectEqual(
			DefenseResolver.resolve(M1, defender({ blocking = true, blockStart = -math.huge })).result,
			"Block",
			"result"
		)
	end)

	it("GuardBreak attack breaks a held block", function()
		local v = DefenseResolver.resolve(Heavy, defender({ blocking = true, blockStart = 90 }))
		expectEqual(v.result, "GuardBreak", "result")
		expectEqual(v.guardAfter, 0, "guard emptied")
		expectEqual(v.damageScale, 0.5, "half damage")
	end)

	it("emptying the guard meter breaks guard", function()
		local v = DefenseResolver.resolve(M1, defender({ blocking = true, blockStart = 90, guard = 5 }))
		expectEqual(v.result, "GuardBreak", "result")
	end)

	it("blocking does nothing against hits from behind", function()
		expectEqual(
			DefenseResolver.resolve(M1, defender({ blocking = true, blockStart = 100, facingDot = -0.8 })).result,
			"Hit",
			"result"
		)
	end)

	it("repeated M1s on a full guard take several hits to break", function()
		local guard, hits = Block.MaxGuard, 0
		repeat
			local v =
				DefenseResolver.resolve(M1, defender({ blocking = true, blockStart = 0, guard = guard }))
			guard = v.guardAfter
			hits += 1
		until v.result == "GuardBreak" or hits > 50
		if hits < 5 then
			error("guard breaks too fast: " .. hits .. " M1s")
		end
	end)
end)

local function stunSnap(overrides)
	local s = { now = 100, chainHits = 0, lastHitTaken = 0, stunImmuneUntil = 0, poise = nil, maxPoise = nil }
	for k, v in overrides or {} do
		s[k] = v
	end
	return s
end

describe("DefenseResolver.resolveStun", function()
	it("a fresh hit stuns and starts the chain at 1", function()
		local v = DefenseResolver.resolveStun(6, stunSnap())
		expectEqual(v.stunned, true, "stunned")
		expectEqual(v.chainHits, 1, "chain")
	end)

	it("the MaxChainHits-th hit inside the window grants immunity", function()
		local v = DefenseResolver.resolveStun(
			6,
			stunSnap({ chainHits = Resist.MaxChainHits - 1, lastHitTaken = 99.5 })
		)
		expectEqual(v.immune, true, "immune")
		expectEqual(v.stunned, false, "not stunned")
		expectEqual(v.chainHits, 0, "chain reset")
		expectEqual(v.stunImmuneUntil, 100 + Resist.ImmunityDuration, "immunity end")
	end)

	it("the chain resets after ChainWindow", function()
		local v = DefenseResolver.resolveStun(
			6,
			stunSnap({ chainHits = Resist.MaxChainHits - 1, lastHitTaken = 100 - Resist.ChainWindow - 0.1 })
		)
		expectEqual(v.chainHits, 1, "chain")
		expectEqual(v.stunned, true, "stunned")
	end)

	it("existing immunity blocks stun", function()
		expectEqual(
			DefenseResolver.resolveStun(6, stunSnap({ stunImmuneUntil = 101 })).stunned,
			false,
			"stunned"
		)
	end)

	it("poise absorbs stun until broken, then refills", function()
		local v1 = DefenseResolver.resolveStun(20, stunSnap({ poise = 50, maxPoise = 50 }))
		expectEqual(v1.armoured, true, "armoured")
		expectEqual(v1.poise, 30, "poise left")
		local v2 = DefenseResolver.resolveStun(40, stunSnap({ poise = 30, maxPoise = 50 }))
		expectEqual(v2.armoured, false, "broken")
		expectEqual(v2.stunned, true, "staggered")
		expectEqual(v2.poise, 50, "refilled")
	end)

	it("a full 4-hit chain is never cut short by stun resistance", function()
		local s = stunSnap()
		for hit = 1, 4 do
			local v = DefenseResolver.resolveStun(6, s)
			if not v.stunned then
				error("hit " .. hit .. " did not stun")
			end
			s.chainHits, s.lastHitTaken, s.now = v.chainHits, s.now, s.now + 0.35
		end
	end)
end)
