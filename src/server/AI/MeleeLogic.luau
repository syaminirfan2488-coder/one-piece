--[[
	MeleeLogic
	The pure decision rules of the "Melee" enemy brain (Veteran, Elite). No
	instances, no engine calls: EnemyBrain measures the world, builds a
	snapshot and applies the action this module returns. That keeps the state
	machine unit-testable (tests/MeleeLogic.spec.luau).

	State machine:

	  Idle ──(player seen in DetectRange or heard in HearRange, inside leash)──▶ Chase
	  Chase ──(distance <= AttackRange)──▶ Attack (one input of a pattern)
	  Attack ──(swing committed: busy)──▶ Recover
	  Recover ──(free again)──▶ Reassess ──(pause over)──▶ Attack again
	  any ──(target out of range for long, dead, or left the leash)──▶ Return
	  Return ──(home)──▶ Idle (full heal, attribution cleared)

	  Also: Stunned (staggered / knocked down: stand still), Wait (another
	  enemy already has this player: circle at range), Dodge (back-step after
	  DodgeAfterHits), Blocking (guard raised by OnThreat: hold position).

	Being hit always gives the enemy a target (see EnemyBrain.OnDamaged), so
	an enemy never ignores a player who attacks it, line of sight or not.
]]

local MeleeLogic = {}

MeleeLogic.ReturnDoneDistance = 3 -- studs from home that count as "home"
MeleeLogic.LoseSightTime = 4 -- seconds a target may be out of sight AND out of detect range
MeleeLogic.ChaseSlack = 2 -- a pattern in progress continues while the target is this close past AttackRange
-- A player this close is noticed even without line of sight ("heard"): a
-- terrain bump, crate edge or slope between two eye lines must never leave
-- an enemy ignoring someone standing right next to it.
MeleeLogic.HearRange = 12

export type TargetSnapshot = {
	now: number,
	alive: boolean, -- target character alive
	distance: number, -- flat distance enemy -> target
	targetFromHome: number, -- flat distance home -> target
	visible: boolean, -- line of sight this tick
	lastSeenAt: number, -- last time it was visible (or hit us)
}

export type AI = {
	DetectRange: number,
	LeashRange: number,
	AttackRange: number,
	PatternPause: { number },
	[string]: any,
}

-- Should the enemy give up on its current target?
function MeleeLogic.shouldDropTarget(t: TargetSnapshot, ai: AI): (boolean, string?)
	if not t.alive then
		return true, "dead"
	end
	if t.targetFromHome > ai.LeashRange then
		return true, "leash"
	end
	if not t.visible and t.distance > ai.DetectRange and t.now - t.lastSeenAt > MeleeLogic.LoseSightTime then
		return true, "lost"
	end
	return false, nil
end

-- May this player be acquired as a new target? Seen inside DetectRange, or
-- heard inside HearRange, and in both cases inside the leash.
function MeleeLogic.canAcquire(distance: number, targetFromHome: number, visible: boolean, ai: AI): boolean
	if targetFromHome > ai.LeashRange then
		return false
	end
	if visible then
		return distance <= ai.DetectRange
	end
	return distance <= math.min(MeleeLogic.HearRange, ai.DetectRange)
end

export type EngageSnapshot = {
	now: number,
	distance: number,
	hasSlot: boolean, -- engagement limiter allows this enemy to attack
	canAct: boolean, -- CombatState.CanAct (not busy, stunned or knocked down)
	stunned: boolean, -- stunned or knocked down (as opposed to merely busy)
	blocking: boolean,
	patternActive: boolean, -- in the middle of an attack pattern
	pendingDodge: boolean,
	nextPatternAt: number,
}

export type Action = "Stunned" | "Wait" | "Chase" | "Blocking" | "Recover" | "Dodge" | "Reassess" | "Attack"

-- What to do this tick while engaged with a target.
function MeleeLogic.decideEngage(s: EngageSnapshot, ai: AI): Action
	if s.stunned then
		return "Stunned"
	end
	if not s.hasSlot then
		return "Wait"
	end
	local reach = ai.AttackRange + (if s.patternActive then MeleeLogic.ChaseSlack else 0)
	if s.distance > reach then
		return "Chase"
	end
	if s.blocking then
		return "Blocking"
	end
	if not s.canAct then
		return "Recover" -- swinging or in recovery: the punish window
	end
	if s.pendingDodge then
		return "Dodge"
	end
	if not s.patternActive and s.now < s.nextPatternAt then
		return "Reassess" -- pause between patterns: face the target, hold ground
	end
	return "Attack"
end

-- Is the enemy back home after a Return?
function MeleeLogic.isHome(distanceFromHome: number): boolean
	return distanceFromHome <= MeleeLogic.ReturnDoneDistance
end

return MeleeLogic
