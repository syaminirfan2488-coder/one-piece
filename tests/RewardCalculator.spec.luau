-- Reward eligibility (server/Utilities/RewardCalculator): who gets paid.

local RewardCalculator = require(SERVER.Utilities.RewardCalculator)

-- Fake players are tables tagged as players; NPC attackers are plain strings.
local function P(name, present)
	return { name = name, isPlayer = true, present = present ~= false }
end
local function isPlayer(key)
	return type(key) == "table" and key.isPlayer == true
end
local function isPresent(key)
	return key.present
end
local function names(list)
	local out = {}
	for _, key in list do
		table.insert(out, key.name)
	end
	table.sort(out)
	return table.concat(out, ",")
end

describe("Reward eligibility", function()
	it("pays a solo killer", function()
		local a = P("a")
		expectEqual(names(RewardCalculator.eligible({ [a] = 80 }, 0.05, isPlayer, isPresent)), "a", "solo")
	end)

	it("pays every meaningful contributor in full", function()
		local a, b = P("a"), P("b")
		expectEqual(
			names(RewardCalculator.eligible({ [a] = 50, [b] = 30 }, 0.05, isPlayer, isPresent)),
			"a,b",
			"co-op"
		)
	end)

	it("does not pay a one-hit leech", function()
		local a, leech = P("a"), P("leech")
		local result = RewardCalculator.eligible({ [a] = 1000, [leech] = 10 }, 0.05, isPlayer, isPresent)
		expectEqual(names(result), "a", "leech excluded")
	end)

	it("ignores NPC damage and players who left", function()
		local a, gone = P("a"), P("gone", false)
		local result =
			RewardCalculator.eligible({ [a] = 40, [gone] = 60, npc = 500 }, 0.05, isPlayer, isPresent)
		expectEqual(names(result), "a", "only present players")
	end)

	it("pays nobody when no player did damage", function()
		expectEqual(#RewardCalculator.eligible({ npc = 100 }, 0.05, isPlayer, isPresent), 0, "empty")
		expectEqual(#RewardCalculator.eligible({}, 0.05, isPlayer, isPresent), 0, "nothing")
	end)

	it("rejects junk amounts", function()
		local a, b = P("a"), P("b")
		local result = RewardCalculator.eligible({ [a] = 50, [b] = -20 }, 0.05, isPlayer, isPresent)
		expectEqual(names(result), "a", "negative ignored")
	end)
end)

describe("Reward totals", function()
	local base = { Exp = 600, Coins = 400 }
	local bonus = { Exp = 300, Coins = 200 }

	it("adds the first-clear bonus once", function()
		local first = RewardCalculator.total(base, bonus, true)
		expectEqual(first.Exp, 900, "exp")
		expectEqual(first.Coins, 600, "coins")
		local repeatClear = RewardCalculator.total(base, bonus, false)
		expectEqual(repeatClear.Exp, 600, "repeat exp")
		expectEqual(repeatClear.Coins, 400, "repeat coins")
	end)

	it("floors and never goes negative", function()
		local result = RewardCalculator.total({ Exp = 10.7, Coins = -5 }, nil, true)
		expectEqual(result.Exp, 10, "floored")
		expectEqual(result.Coins, 0, "clamped")
	end)
end)
