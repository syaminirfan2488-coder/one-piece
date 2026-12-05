--[[
	RateLimiter
	Token bucket keyed by any value (usually a Player). Used by the server to
	bound RemoteEvent traffic per player and per action.
]]

local RateLimiter = {}
RateLimiter.__index = RateLimiter

-- ratePerSecond: sustained allowance. burst: maximum tokens held at once.
function RateLimiter.new(ratePerSecond: number, burst: number)
	return setmetatable({
		_rate = ratePerSecond,
		_burst = burst,
		_buckets = {},
	}, RateLimiter)
end

function RateLimiter:Allow(key: any, cost: number?): boolean
	local now = os.clock()
	local bucket = self._buckets[key]
	if not bucket then
		bucket = { tokens = self._burst, updated = now }
		self._buckets[key] = bucket
	end

	bucket.tokens = math.min(self._burst, bucket.tokens + (now - bucket.updated) * self._rate)
	bucket.updated = now

	local price = cost or 1
	if bucket.tokens < price then
		return false
	end
	bucket.tokens -= price
	return true
end

function RateLimiter:Remove(key: any)
	self._buckets[key] = nil
end

return RateLimiter
