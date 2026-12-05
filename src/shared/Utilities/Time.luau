--[[
	Time
	Server-synchronised clock. Cooldowns, stun and i-frame deadlines are stored
	as absolute server timestamps in attributes so both sides read the same value.
]]

local Time = {}

function Time.now(): number
	return workspace:GetServerTimeNow()
end

function Time.remaining(deadline: number?): number
	if not deadline then
		return 0
	end
	return math.max(0, deadline - workspace:GetServerTimeNow())
end

return Time
