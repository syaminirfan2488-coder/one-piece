--[[
	DefenseResolver
	The pure rules for what happens when an attack reaches a defender. No
	instances, no side effects: CombatService gathers a snapshot, asks this
	module for a verdict, then applies it. That keeps the rules unit-testable
	(tests/DefenseResolver.spec.luau) and identical wherever they are used.

	Order of precedence:
	  1. Dodged        defender has i-frames
	  2. PerfectBlock  blocking, facing the attacker, inside the perfect window
	  3. GuardBreak    blocking + GuardBreak attack, or guard emptied by this hit
	  4. Block         blocking and facing the attacker
	  5. Hit           everything else (blocking from behind does nothing)
]]

local CombatConfig = require(script.Parent.Parent.Config.CombatConfig)
local Types = require(script.Parent.Parent.Types)

local DefenseResolver = {}

local Block = CombatConfig.Block
local Resist = CombatConfig.StunResistance

export type DefenderSnapshot = {
	now: number,
	iframesUntil: number,
	blocking: boolean,
	blockStart: number,
	guard: number,
	facingDot: number, -- defender look · direction to attacker (1 = facing them)
}

export type Verdict = {
	result: Types.HitResult,
	guardAfter: number, -- guard value after the hit
	damageScale: number, -- fraction of the attack's damage that lands
}

function DefenseResolver.resolve(attack: Types.AttackData, d: DefenderSnapshot): Verdict
	if d.now < d.iframesUntil then -- also true for a dodge that started just after the hit (see above)
		return { result = "Dodged", guardAfter = d.guard, damageScale = 0 }
	end

	local facing = d.facingDot > Block.FrontAngleDot
	if d.blocking and facing then
		-- blockStart may be slightly AFTER now: CombatService resolves hits on
		-- players a ping later so a block pressed in time on their screen counts.
		if d.now - d.blockStart <= Block.PerfectWindow then
			return { result = "PerfectBlock", guardAfter = d.guard, damageScale = 0 }
		end
		if attack.GuardBreak then
			return { result = "GuardBreak", guardAfter = 0, damageScale = 0.5 }
		end
		local guardAfter = d.guard - attack.Damage * Block.GuardDamageMultiplier
		if guardAfter <= 0 then
			return { result = "GuardBreak", guardAfter = 0, damageScale = 0.5 }
		end
		return { result = "Block", guardAfter = guardAfter, damageScale = Block.ChipDamage }
	end

	return { result = "Hit", guardAfter = d.guard, damageScale = 1 }
end

export type StunSnapshot = {
	now: number,
	chainHits: number,
	lastHitTaken: number,
	stunImmuneUntil: number,
	poise: number?, -- nil = no hyper-armour
	maxPoise: number?,
}

export type StunVerdict = {
	stunned: boolean, -- apply attack.Stun / knockback / knockdown
	immune: boolean, -- stun resistance kicked in
	armoured: boolean, -- poise absorbed the stun
	poiseBroken: boolean, -- this hit broke poise: caller applies a stagger
	chainHits: number,
	stunImmuneUntil: number,
	poise: number?,
}

-- Stun resistance (anti-infinite) and poise (hyper-armour) after a clean hit.
function DefenseResolver.resolveStun(damage: number, s: StunSnapshot): StunVerdict
	local chainHits = if s.now - s.lastHitTaken > Resist.ChainWindow then 1 else s.chainHits + 1
	local stunImmuneUntil = s.stunImmuneUntil
	local immune = s.now < stunImmuneUntil
	if not immune and chainHits >= Resist.MaxChainHits then
		stunImmuneUntil = s.now + Resist.ImmunityDuration
		chainHits = 0
		immune = true
	end

	local poise = s.poise
	local armoured = false
	local poiseBroken = false
	if poise ~= nil then
		poise -= damage
		if poise > 0 then
			armoured = true
		else
			poise = s.maxPoise or 0 -- broken: this hit staggers, poise refills
			poiseBroken = true
		end
	end

	return {
		stunned = not immune and not armoured,
		immune = immune,
		armoured = armoured,
		poiseBroken = poiseBroken,
		chainHits = chainHits,
		stunImmuneUntil = stunImmuneUntil,
		poise = poise,
	}
end

return DefenseResolver
