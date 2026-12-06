--[[
	CombatConfig
	Every combat number in one place. Logic reads these; nothing is hard-coded
	in services or controllers. Times are seconds, distances are studs.

	Attack fields:
	  Damage        base damage before scaling
	  Windup        delay before the hitbox is tested (interruptible)
	  Recovery      time after the hit before the attacker can act again
	  HitboxSize    box size (X width, Y height, Z depth)
	  HitboxOffset  distance in front of the root where the box is centred
	  Stun          hit-stun applied to the victim
	  Knockback     horizontal push speed
	  Lift          vertical launch speed
	  Knockdown     victim is knocked down (gets get-up protection afterwards)
	  GuardBreak    breaks a normal (non-perfect) block instantly
	  Lunge         forward speed applied to the attacker on use
	  HitStop       freeze-frame duration on hit
	  Shake         camera trauma (0..1) for attacker/victim clients
	  Cooldown      per-attack cooldown (specials only)
	  EndsCombo     resets the M1 chain and applies ComboEndLag
	  Animation     key into AnimationConfig
	  Sound         key into SoundConfig
]]

local CombatConfig = {}

CombatConfig.Debug = {
	ShowHitboxes = false, -- server draws hitboxes for 0.15s
	LogRejections = false, -- print why the server rejected an action
	LogHits = false, -- print every resolved hit: attacker, victim, result, damage, victim health
}

-- Every melee box also reaches this far BEHIND the attacker's centre, so a
-- target hugging the attacker (or pushed through it by a lunge) is still hit.
CombatConfig.HitboxBehindReach = 1.5

CombatConfig.PvPEnabled = false -- co-op prototype: players only damage NPCs (and vice versa)

CombatConfig.ComboResetTime = 1.1 -- idle time after an M1 before the chain restarts at hit 1
CombatConfig.ComboEndLag = 0.75 -- extra lockout after a chain ender (finisher, launcher)
CombatConfig.InputBuffer = 0.25 -- client keeps one pressed attack this long while busy
CombatConfig.DashAttackWindow = 0.4 -- M1 within this time after a dodge becomes DashStrike
CombatConfig.MaxAttackDirectionDeviation = 0.5 -- dot product: client aim may differ from facing by ~60°

-- stylua: ignore start
CombatConfig.Attacks = {
	M1_1 = {
		Damage = 7, Windup = 0.12, Recovery = 0.22,
		HitboxSize = Vector3.new(7, 6, 7), HitboxOffset = 3.5,
		Stun = 0.55, Knockback = 3, Lift = 0, Lunge = 14,
		HitStop = 0.045, Shake = 0.12,
		Animation = "M1_1", Sound = "Swing",
	},
	M1_2 = {
		Damage = 7, Windup = 0.12, Recovery = 0.22,
		HitboxSize = Vector3.new(7, 6, 7), HitboxOffset = 3.5,
		Stun = 0.55, Knockback = 3, Lift = 0, Lunge = 14,
		HitStop = 0.045, Shake = 0.12,
		Animation = "M1_2", Sound = "Swing",
	},
	M1_3 = {
		Damage = 8, Windup = 0.14, Recovery = 0.24,
		HitboxSize = Vector3.new(7, 6, 7.5), HitboxOffset = 3.75,
		Stun = 0.6, Knockback = 4, Lift = 0, Lunge = 16,
		HitStop = 0.05, Shake = 0.15,
		Animation = "M1_3", Sound = "Swing",
	},
	M1_4 = { -- Finisher
		Damage = 14, Windup = 0.18, Recovery = 0.4,
		HitboxSize = Vector3.new(9, 6, 8), HitboxOffset = 4,
		Stun = 1.0, Knockback = 62, Lift = 18, Knockdown = true, Lunge = 22,
		HitStop = 0.11, Shake = 0.45, EndsCombo = true,
		Animation = "Finisher", Sound = "Finisher",
	},
	Launcher = { -- Heavy pressed mid-chain: sends the target upward for air follow-ups
		Damage = 10, Windup = 0.16, Recovery = 0.3,
		HitboxSize = Vector3.new(7, 7, 7), HitboxOffset = 3.5,
		Stun = 1.1, Knockback = 4, Lift = 62, Lunge = 8,
		HitStop = 0.08, Shake = 0.3, EndsCombo = true,
		Animation = "Launcher", Sound = "Heavy",
	},
	AirSlam = { -- Any attack input while airborne
		Damage = 12, Windup = 0.14, Recovery = 0.35,
		HitboxSize = Vector3.new(8, 10, 8), HitboxOffset = 3,
		Stun = 0.9, Knockback = 20, Lift = -70, Knockdown = true, Lunge = 6,
		HitStop = 0.09, Shake = 0.4, EndsCombo = true, Cooldown = 1.2,
		Animation = "AirSlam", Sound = "Heavy",
	},
	DashStrike = { -- M1 right after a dodge
		Damage = 11, Windup = 0.1, Recovery = 0.3,
		HitboxSize = Vector3.new(6, 6, 10), HitboxOffset = 5,
		Stun = 0.7, Knockback = 18, Lift = 0, Lunge = 55,
		HitStop = 0.06, Shake = 0.2, Cooldown = 2.0,
		Animation = "DashStrike", Sound = "Swing",
	},
	Heavy = { -- Standalone heavy: slow, breaks guard
		Damage = 18, Windup = 0.42, Recovery = 0.45,
		HitboxSize = Vector3.new(9, 7, 8), HitboxOffset = 4,
		Stun = 1.0, Knockback = 45, Lift = 10, Knockdown = true, GuardBreak = true, Lunge = 18,
		HitStop = 0.12, Shake = 0.5, Cooldown = 3.5, EndsCombo = true,
		Animation = "Heavy", Sound = "Heavy",
	},
	Counter = { -- First attack input inside the window after a perfect block
		Damage = 20, Windup = 0.06, Recovery = 0.3,
		HitboxSize = Vector3.new(8, 7, 8), HitboxOffset = 3.5,
		Stun = 1.2, Knockback = 40, Lift = 12, Knockdown = true, Lunge = 20,
		HitStop = 0.14, Shake = 0.45, EndsCombo = true,
		Animation = "Counter", Sound = "Finisher",
	},
}
-- stylua: ignore end

CombatConfig.Network = {
	-- Favour the defender: hits on PLAYERS resolve this much later (their ping,
	-- capped) so a block/dodge pressed in time on their screen still counts.
	MaxLatencyCompensation = 0.15,
	-- An attack that arrives this close to the end of the server's busy window
	-- is queued instead of rejected, so network jitter never drops a combo input.
	ServerInputGrace = 0.12,
}

CombatConfig.Block = {
	MaxGuard = 100,
	GuardRegenPerSecond = 22, -- only while not blocking
	GuardRegenDelay = 1.0,
	GuardDamageMultiplier = 1.6, -- guard lost = attack damage * this
	ChipDamage = 0.1, -- fraction of damage that still goes through a block
	BlockedKnockbackScale = 0.25,
	PerfectWindow = 0.22, -- seconds after block start that count as a perfect block
	PerfectAttackerStun = 1.1,
	CounterWindow = 0.7,
	GuardBreakStun = 1.4,
	FrontAngleDot = 0.0, -- attacker must be in front (dot > this) for a block to apply
	MinHoldBetweenTaps = 0.35, -- block spam protection: re-raising sooner gives no perfect window
	WalkSpeed = 7,
}

CombatConfig.Dodge = {
	Cooldown = 1.1,
	IFrames = 0.35,
	Speed = 72,
	Duration = 0.2,
	AirDodgeAllowed = false,
}

CombatConfig.StunResistance = {
	-- Prevents infinite loops: after this many hits inside ChainWindow the
	-- victim gains brief stun immunity (still takes damage).
	ChainWindow = 2.4,
	MaxChainHits = 7,
	ImmunityDuration = 1.1,
	KnockdownTime = 1.0, -- time on the ground after a knockdown
	GetUpProtection = 0.7, -- stun immunity after standing up
}

CombatConfig.Movement = {
	WalkSpeed = 10,
	RunSpeed = 18,
	SprintSpeed = 28,
	AttackWalkSpeed = 6,
	JumpHeight = 7.2,
	CombatTagDuration = 5, -- "in combat" after dealing or taking damage
	HardLandingVelocity = 55,
}

return CombatConfig
