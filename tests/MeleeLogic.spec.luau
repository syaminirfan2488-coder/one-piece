--[[
	The enemy state machine (Veteran / Elite) and the distance maths it relies
	on. Pure logic: this does not prove Roblox physics, pathing or raycasts
	work in a live server (see docs/TEST_PLAN.md §2f for the Studio checks).
]]

local MeleeLogic = require(SERVER.AI.MeleeLogic)
local ModelUtil = require(SHARED.Utilities.ModelUtil)
local EnemyConfig = require(SHARED.Config.EnemyConfig)
local CombatConfig = require(SHARED.Config.CombatConfig)

local Veteran = EnemyConfig.Archetypes.Veteran.AI
local Elite = EnemyConfig.Archetypes.Elite.AI

local function engage(overrides)
	local s = {
		now = 100,
		distance = 4,
		hasSlot = true,
		canAct = true,
		stunned = false,
		blocking = false,
		patternActive = false,
		pendingDodge = false,
		nextPatternAt = 0,
	}
	for key, value in overrides or {} do
		s[key] = value
	end
	return s
end

describe("Distance maths (regression)", function()
	it("measures real horizontal studs, ignoring height", function()
		-- Before the fix AI distance was flat(a - b).Magnitude, a UNIT vector:
		-- always 0 or 1, so enemies thought every player was in attack range.
		local a, b = Vector3.new(0, 0, 0), Vector3.new(30, 50, 40)
		expectEqual(ModelUtil.flatDistance(a, b), 50, "3-4-5 triangle")
		expectEqual(ModelUtil.flatDistance(b, a), 50, "symmetric")
		expectEqual(ModelUtil.flatDistance(a, Vector3.new(0, 9, 0)), 0, "height ignored")
		assert(ModelUtil.flatDistance(a, Vector3.new(3, 0, 0)) > 1, "can exceed 1 stud")
	end)
end)

describe("MeleeLogic: detection", function()
	it("notices a visible player inside its detect range and leash", function()
		assert(MeleeLogic.canAcquire(Veteran.DetectRange - 1, 10, true, Veteran), "visible, close")
	end)
	it("ignores players behind walls, too far away, or outside its leash", function()
		assert(not MeleeLogic.canAcquire(10, 10, false, Veteran), "behind a wall")
		assert(not MeleeLogic.canAcquire(Veteran.DetectRange + 1, 10, true, Veteran), "too far")
		assert(not MeleeLogic.canAcquire(10, Veteran.LeashRange + 1, true, Veteran), "outside leash")
	end)
	it("drops a target that died, left the leash, or stayed hidden and far", function()
		local base =
			{ now = 100, alive = true, distance = 10, targetFromHome = 10, visible = true, lastSeenAt = 100 }
		local function with(overrides)
			local t = table.clone(base)
			for key, value in overrides do
				t[key] = value
			end
			return t
		end
		expectEqual(MeleeLogic.shouldDropTarget(base, Elite), false, "keeps a visible target")
		expectEqual(select(2, MeleeLogic.shouldDropTarget(with({ alive = false }), Elite)), "dead", "dead")
		expectEqual(
			select(2, MeleeLogic.shouldDropTarget(with({ targetFromHome = Elite.LeashRange + 1 }), Elite)),
			"leash",
			"leash"
		)
		local hidden = with({ visible = false, distance = Elite.DetectRange + 5, lastSeenAt = 99 })
		expectEqual(MeleeLogic.shouldDropTarget(hidden, Elite), false, "brief loss of sight is tolerated")
		hidden.lastSeenAt = 100 - MeleeLogic.LoseSightTime - 0.1
		expectEqual(select(2, MeleeLogic.shouldDropTarget(hidden, Elite)), "lost", "lost after LoseSightTime")
		-- Hidden but still close: keep chasing (it knows where you are).
		local closeHidden = with({ visible = false, distance = 5, lastSeenAt = 0 })
		expectEqual(MeleeLogic.shouldDropTarget(closeHidden, Elite), false, "close but hidden")
	end)
end)

describe("MeleeLogic: engage decisions", function()
	it("chases when out of attack range, attacks when in range", function()
		expectEqual(MeleeLogic.decideEngage(engage({ distance = 20 }), Veteran), "Chase", "far")
		expectEqual(
			MeleeLogic.decideEngage(engage({ distance = Veteran.AttackRange }), Veteran),
			"Attack",
			"in range"
		)
	end)
	it("recovers while busy, then waits out the pause, then attacks again", function()
		expectEqual(MeleeLogic.decideEngage(engage({ canAct = false }), Veteran), "Recover", "busy")
		expectEqual(MeleeLogic.decideEngage(engage({ nextPatternAt = 101 }), Veteran), "Reassess", "pause")
		expectEqual(MeleeLogic.decideEngage(engage({ nextPatternAt = 99 }), Veteran), "Attack", "pause over")
	end)
	it("finishes a pattern if the target steps just out of range, but chases if it runs", function()
		local edge = Veteran.AttackRange + MeleeLogic.ChaseSlack * 0.5
		expectEqual(
			MeleeLogic.decideEngage(engage({ distance = edge, patternActive = true }), Veteran),
			"Attack",
			"mid-pattern"
		)
		expectEqual(MeleeLogic.decideEngage(engage({ distance = edge }), Veteran), "Chase", "new pattern")
		expectEqual(
			MeleeLogic.decideEngage(engage({ distance = 30, patternActive = true }), Veteran),
			"Chase",
			"ran away"
		)
	end)
	it("handles stun, block, dodge and the attacker limit", function()
		expectEqual(
			MeleeLogic.decideEngage(engage({ stunned = true, canAct = false }), Elite),
			"Stunned",
			"stun"
		)
		expectEqual(MeleeLogic.decideEngage(engage({ blocking = true }), Elite), "Blocking", "block")
		expectEqual(MeleeLogic.decideEngage(engage({ pendingDodge = true }), Elite), "Dodge", "dodge")
		expectEqual(MeleeLogic.decideEngage(engage({ hasSlot = false }), Elite), "Wait", "slot taken")
	end)

	it("walks the full loop: idle -> detect -> chase -> attack -> recover -> reassess -> attack", function()
		-- Toy simulation: a player walks straight at the enemy and stops 3 studs away.
		local ai = Veteran
		local now, distance, busyUntil, nextPatternAt = 0, 40, 0, 0
		local seen = {}
		local acquired = false
		for _ = 1, 200 do
			now += 0.15
			distance = math.max(3, distance - 1.5) -- player approaches
			if not acquired then
				acquired = MeleeLogic.canAcquire(distance, distance, true, ai)
				if acquired then
					table.insert(seen, "Detect")
				end
			else
				local action = MeleeLogic.decideEngage(
					engage({
						now = now,
						distance = distance,
						canAct = now >= busyUntil,
						nextPatternAt = nextPatternAt,
					}),
					ai
				)
				if seen[#seen] ~= action then
					table.insert(seen, action)
				end
				if action == "Chase" then
					distance -= ai.ChaseSpeed * 0.15
				elseif action == "Attack" then
					busyUntil = now + 0.6
					nextPatternAt = now + 0.6 + ai.PatternPause[1]
				end
			end
		end
		local path = table.concat(seen, ",")
		assert(string.find(path, "Detect,Chase,Attack,Recover,Reassess,Attack", 1, true), path)
	end)
end)

describe("Enemy reach", function()
	it("every enemy's attack range is inside its swing's hitbox reach", function()
		for name, config in EnemyConfig.Archetypes do
			if config.Brain == "Melee" then
				for _, id in { "M1_1", "Heavy" } do
					local attack = CombatConfig.Attacks[id]
					local reach = attack.HitboxOffset + attack.HitboxSize.Z / 2
					assert(
						config.AI.AttackRange <= reach,
						`{name} attacks from {config.AI.AttackRange} > {id} reach {reach}`
					)
				end
			end
		end
	end)
end)
