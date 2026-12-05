-- Unit tests for the token bucket used to bound remote traffic.

local RateLimiter = require(SHARED.Utilities.RateLimiter)

describe("RateLimiter", function()
	it("allows a burst then blocks", function()
		local limiter = RateLimiter.new(2, 3)
		expectEqual(limiter:Allow("p"), true, "1")
		expectEqual(limiter:Allow("p"), true, "2")
		expectEqual(limiter:Allow("p"), true, "3")
		expectEqual(limiter:Allow("p"), false, "4th inside the same instant")
	end)

	it("refills at the configured rate", function()
		local limiter = RateLimiter.new(2, 1)
		expectEqual(limiter:Allow("p"), true, "first")
		expectEqual(limiter:Allow("p"), false, "drained")
		__advance(0.5) -- 2 tokens/sec * 0.5s = 1 token
		expectEqual(limiter:Allow("p"), true, "refilled")
	end)

	it("never exceeds the burst size after idling", function()
		local limiter = RateLimiter.new(10, 2)
		__advance(60)
		expectEqual(limiter:Allow("p"), true, "1")
		expectEqual(limiter:Allow("p"), true, "2")
		expectEqual(limiter:Allow("p"), false, "3")
	end)

	it("keys are independent", function()
		local limiter = RateLimiter.new(1, 1)
		expectEqual(limiter:Allow("a"), true, "a")
		expectEqual(limiter:Allow("b"), true, "b")
		expectEqual(limiter:Allow("a"), false, "a again")
	end)
end)
