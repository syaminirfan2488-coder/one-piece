--[[
	BossConfig
	THE IRON CAPTAIN - original boss for Saltmere Isle.

	Attacks below are ordinary attack definitions (same fields as
	CombatConfig.Attacks) registered through AttackRegistry, so the existing
	hit resolution, defence rules, VFX and damage numbers all apply.
	Shaped attacks (Slam, Charge, Anchorfall) add a telegraphed area;
	their HitboxSize/HitboxOffset are unused.

	Fairness rules (enforced by tests/Boss.spec.luau):
	  * every special telegraph lasts >= 0.5s in every phase
	  * every melee windup lasts >= 0.4s in every phase
	  * phase transitions and the intro never lock the player's controls
]]

local BossConfig = {}

BossConfig.Id = "IronCaptain"
BossConfig.DisplayName = "The Iron Captain"
BossConfig.Title = "Scourge of the Saltmere Shallows"

-- Boss HUD presentation (read by BossService and copied onto the boss model
-- as attributes, so the client HUD never hardcodes a particular boss).
BossConfig.Presentation = {
	Level = 18,
	Type = "Island Warlord",
	-- Portrait image, e.g. "rbxassetid://1234567890". Leave empty to render a
	-- live 3D portrait of the boss rig itself (see docs/BOSS_HUD.md).
	Portrait = "",
	-- Threat shown on the HUD per phase (1 = Low ... 5 = Extreme).
	ThreatByPhase = { 3, 4, 5 },
}

BossConfig.Arena = {
	Radius = 34, -- players inside this radius of the arena centre are "in the fight"
	ResetGrace = 6, -- seconds with no living participant in the arena before the boss resets
	LeashPadding = 8, -- boss is returned if it ends up farther than Radius + this
}

BossConfig.IntroDuration = 3.2 -- boss invulnerable, roars; players keep control
BossConfig.TransitionDuration = { [2] = 2.0, [3] = 3.0 }

BossConfig.Rewards = { Exp = 600, Coins = 400 }
BossConfig.FirstClearBonus = { Exp = 300, Coins = 200 }
BossConfig.MinContributionShare = 0.05 -- share of player damage needed for rewards

-- stylua: ignore start
BossConfig.Attacks = {
	IC_Cleave1 = {
		Damage = 14, Windup = 0.55, Recovery = 0.3, HitboxSize = Vector3.new(13, 11, 12), HitboxOffset = 7,
		Stun = 0.6, Knockback = 18, Lift = 0, Lunge = 22, HitStop = 0.08, Shake = 0.3,
		Animation = "M1_1", Sound = "Heavy",
	},
	IC_Cleave2 = {
		Damage = 14, Windup = 0.5, Recovery = 0.3, HitboxSize = Vector3.new(13, 11, 12), HitboxOffset = 7,
		Stun = 0.6, Knockback = 18, Lift = 0, Lunge = 22, HitStop = 0.08, Shake = 0.3,
		Animation = "M1_2", Sound = "Heavy",
	},
	IC_Cleave3 = {
		Damage = 22, Windup = 0.75, Recovery = 0.6, HitboxSize = Vector3.new(14, 12, 13), HitboxOffset = 7.5,
		Stun = 0.9, Knockback = 55, Lift = 14, Knockdown = true, Lunge = 26, HitStop = 0.12, Shake = 0.5,
		Animation = "Heavy", Sound = "Finisher",
	},
	IC_Slam = {
		Damage = 22, Windup = 1.0, Recovery = 0.7, HitboxSize = Vector3.one, HitboxOffset = 0,
		Stun = 0.8, Knockback = 38, Lift = 26, Knockdown = true, GuardBreak = true, Lunge = 0,
		HitStop = 0.12, Shake = 0.6, Animation = "Heavy", Sound = "Heavy",
	},
	IC_Charge = {
		Damage = 18, Windup = 0.9, Recovery = 0.8, HitboxSize = Vector3.one, HitboxOffset = 0,
		Stun = 0.9, Knockback = 60, Lift = 18, Knockdown = true, Lunge = 0,
		HitStop = 0.1, Shake = 0.5, Animation = "DashStrike", Sound = "Finisher",
	},
	IC_Anchorfall = {
		Damage = 26, Windup = 1.1, Recovery = 0.15, HitboxSize = Vector3.one, HitboxOffset = 0,
		Stun = 1.0, Knockback = 45, Lift = 30, Knockdown = true, GuardBreak = true, Lunge = 0,
		HitStop = 0.14, Shake = 0.7, Animation = "AirSlam", Sound = "Heavy",
	},
}

BossConfig.Shapes = {
	SlamRadius = 14,
	ChargeLength = 38, ChargeWidth = 8, ChargeSpeed = 85,
	AnchorfallRadius = 11, AnchorfallImpacts = 3,
}

-- Patterns: what the boss can choose, with distance band, weight and cooldown.
BossConfig.Patterns = {
	CleaveCombo = { MinRange = 0, MaxRange = 12, Weight = 3, Cooldown = 0 },
	Slam = { MinRange = 0, MaxRange = 16, Weight = 2, Cooldown = 5 },
	Charge = { MinRange = 14, MaxRange = 48, Weight = 2, Cooldown = 6 },
	DoubleSlam = { MinRange = 0, MaxRange = 18, Weight = 2, Cooldown = 7 },
	ChargeSlam = { MinRange = 14, MaxRange = 48, Weight = 2, Cooldown = 8 },
	Anchorfall = { MinRange = 0, MaxRange = 60, Weight = 4, Cooldown = 15 },
}

-- Phases, checked from 1 upward: a phase applies while health ratio > HealthAbove.
BossConfig.Phases = {
	{
		Name = "Phase I", HealthAbove = 0.66, WindupScale = 1.0, WalkSpeed = 12, DamageMultiplier = 1.0,
		Poise = 90, PatternPause = { 1.4, 2.0 }, SlamRadiusScale = 1.0,
		Patterns = { "CleaveCombo", "Slam", "Charge" },
	},
	{
		Name = "Phase II", HealthAbove = 0.33, WindupScale = 0.85, WalkSpeed = 14, DamageMultiplier = 1.15,
		Poise = 120, PatternPause = { 1.0, 1.6 }, SlamRadiusScale = 1.3,
		Patterns = { "CleaveCombo", "DoubleSlam", "ChargeSlam" },
	},
	{
		Name = "Phase III", HealthAbove = 0, WindupScale = 0.8, WalkSpeed = 16, DamageMultiplier = 1.3,
		Poise = 150, PatternPause = { 0.8, 1.3 }, SlamRadiusScale = 1.4,
		Patterns = { "CleaveCombo", "DoubleSlam", "ChargeSlam", "Anchorfall" },
	},
}
-- stylua: ignore end

return BossConfig
