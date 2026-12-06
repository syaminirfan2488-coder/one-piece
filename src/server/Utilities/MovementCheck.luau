--[[
	MovementCheck
	The speed rule AntiExploitService applies to every player twice a second.
	Pure (positions in, verdict out) so tests/MovementCheck.spec covers it.

	Speed is measured from the last position that PASSED, over the time since
	then. A teleport therefore keeps failing on every check (the distance from
	the last valid spot stays large) until StrikesToCorrect is reached and the
	player is put back; standing still after a teleport does not clear it.
]]

export type Record = {
	lastPosition: Vector3?, -- last position that passed the speed check
	lastValidAt: number, -- when lastPosition was recorded
	strikes: number,
	exemptUntil: number,
}

export type Verdict = "ok" | "strike" | "correct"

local MovementCheck = {}

function MovementCheck.newRecord(now: number): Record
	return { lastPosition = nil, lastValidAt = now, strikes = 0, exemptUntil = 0 }
end

-- Clears tracking (death, seat, server teleport): the next position is trusted.
function MovementCheck.reset(record: Record)
	record.lastPosition = nil
	record.strikes = 0
end

-- One check. On "correct" the caller moves the player back to
-- record.lastPosition (which this function leaves unchanged).
function MovementCheck.step(
	record: Record,
	position: Vector3,
	now: number,
	limit: number,
	minElapsed: number,
	strikesToCorrect: number
): (Verdict, number)
	local last = record.lastPosition
	if not last or now < record.exemptUntil then
		record.lastPosition = position
		record.lastValidAt = now
		return "ok", 0
	end

	local elapsed = math.max(now - record.lastValidAt, minElapsed)
	local dx, dz = position.X - last.X, position.Z - last.Z
	local speed = math.sqrt(dx * dx + dz * dz) / elapsed
	if speed <= limit then
		record.lastPosition = position
		record.lastValidAt = now
		record.strikes = math.max(0, record.strikes - 1)
		return "ok", speed
	end

	record.strikes += 1
	if record.strikes >= strikesToCorrect then
		record.strikes = 0
		record.lastValidAt = now
		return "correct", speed
	end
	return "strike", speed
end

return MovementCheck
