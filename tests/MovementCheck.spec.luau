-- Anti-exploit speed rule: legit movement passes, teleports are corrected.

local MovementCheck = require(SERVER.Utilities.MovementCheck)

local LIMIT = 90 -- studs/s
local TICK = 0.5
local STRIKES = 3

local function run(record, positions, startTime)
	local verdicts = {}
	for i, position in positions do
		local verdict = MovementCheck.step(record, position, startTime + i * TICK, LIMIT, TICK * 0.5, STRIKES)
		table.insert(verdicts, verdict)
	end
	return verdicts
end

describe("MovementCheck", function()
	it("accepts sprinting and dodging speeds", function()
		local record = MovementCheck.newRecord(0)
		local positions = {}
		for i = 0, 10 do
			table.insert(positions, Vector3.new(i * 30, 0, 0)) -- 60 studs/s
		end
		for _, verdict in run(record, positions, 0) do
			expectEqual(verdict, "ok", "verdict")
		end
		expectEqual(record.strikes, 0, "strikes")
	end)

	it("ignores vertical movement (falling off cliffs)", function()
		local record = MovementCheck.newRecord(0)
		local verdicts = run(record, { Vector3.new(0, 0, 0), Vector3.new(0, -400, 0) }, 0)
		expectEqual(verdicts[2], "ok", "fall")
	end)

	it("corrects a one-off teleport even if the player then stands still", function()
		local record = MovementCheck.newRecord(0)
		local start = Vector3.new(0, 0, 0)
		local far = Vector3.new(500, 0, 0)
		local verdicts = run(record, { start, far, far, far }, 0)
		expectEqual(verdicts[1], "ok", "first sample")
		expectEqual(verdicts[2], "strike", "teleport")
		expectEqual(verdicts[3], "strike", "still far from the last valid spot")
		expectEqual(verdicts[4], "correct", "put back")
		expectEqual(record.lastPosition, start, "corrected to the last valid position")
	end)

	it("lets a single lag spike recover without correction", function()
		local record = MovementCheck.newRecord(0)
		-- One fast sample (packet burst), then normal movement that is
		-- plausible from the last valid spot over the elapsed time.
		local verdicts = run(record, {
			Vector3.new(0, 0, 0),
			Vector3.new(60, 0, 0), -- 120 studs/s over one tick: strike
			Vector3.new(80, 0, 0), -- 80 studs over 1 s from the last valid spot: ok
		}, 0)
		expectEqual(verdicts[2], "strike", "spike")
		expectEqual(verdicts[3], "ok", "recovered")
		expectEqual(record.strikes, 0, "strike cleared")
	end)

	it("trusts the first position after an exemption or reset", function()
		local record = MovementCheck.newRecord(0)
		run(record, { Vector3.new(0, 0, 0) }, 0)
		record.exemptUntil = 2
		MovementCheck.reset(record)
		local verdict = MovementCheck.step(record, Vector3.new(800, 0, 0), 1, LIMIT, TICK * 0.5, STRIKES)
		expectEqual(verdict, "ok", "exempt")
		verdict = MovementCheck.step(record, Vector3.new(820, 0, 0), 2.5, LIMIT, TICK * 0.5, STRIKES)
		expectEqual(verdict, "ok", "after exemption, measured from the new spot")
	end)
end)
