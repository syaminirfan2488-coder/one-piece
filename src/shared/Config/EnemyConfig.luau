--[[
	EnemyConfig
	Data for every enemy archetype. EnemyService builds and runs enemies from
	this table; brains are chosen by name (see EnemyService / server/AI).

	Enemies attack through the same CombatService as players ("M1", "Heavy"
	inputs resolved by AttackResolver), so every combat rule applies to them.
	WindupScale slows their windups into readable telegraphs; any NPC windup
	>= VFX glint threshold also flashes a warning glint on clients.

	AI fields (Brain = "Melee"):
	  DetectRange     aggro radius around the enemy
	  LeashRange      max distance from home before giving up and resetting
	  AttackRange     distance at which it stops and attacks
	  PatrolRadius    wander radius around home (0 = stand guard)
	  PatrolSpeed / ChaseSpeed
	  Patterns        list of input sequences, picked at random
	  PatternPause    {min, max} seconds between sequences
	  BlockChance     chance per player swing to raise a normal guard
	  ReactiveBlockChance  chance to time a PERFECT block on a player's swing
	  DodgeAfterHits  dodge back after taking this many hits in 2s (0 = never)
	  MaxAttackers    engagement limit: at most N enemies attack one player at once

	Top-level fields: DamageMultiplier, WindupScale, RecoveryScale (>1 = longer
	punish window after each attack), Poise/StaggerTime, Rewards, QuestTag,
	HealOnKill (killers get PlayerConfig.Healing.OnKill).
	Enemies notice players only with line of sight (AIUtil.hasLineOfSight).
]]

local EnemyConfig = {}

-- Studio debugging: print AI decisions (target acquired / dropped, mode changes)
-- to Output. The current action is always visible as the AIState attribute.
EnemyConfig.Debug = {
	LogAI = false,
}

EnemyConfig.GlintThreshold = 0.25 -- NPC windups at least this long flash a warning glint
EnemyConfig.DefaultCorpseTime = 1.5
EnemyConfig.MinContributionShare = 0.05 -- share of player damage needed to be paid for a kill

-- stylua: ignore start
EnemyConfig.Archetypes = {
	-- Training ---------------------------------------------------------------
	TrainingDummy = {
		Rig = { Name = "Training Dummy", Title = "Lv. 1", ShirtColor = Color3.fromRGB(160, 130, 90),
			PantsColor = Color3.fromRGB(120, 95, 65), SkinColor = Color3.fromRGB(190, 160, 115), MaxHealth = 600, WalkSpeed = 0 },
		Brain = "Passive", RespawnTime = 4,
	},
	GuardDummy = {
		Rig = { Name = "Guard Dummy", Title = "Blocks", ShirtColor = Color3.fromRGB(70, 90, 130),
			PantsColor = Color3.fromRGB(50, 60, 80), SkinColor = Color3.fromRGB(190, 160, 115), MaxHealth = 600, WalkSpeed = 0 },
		Weapon = "Cutlass", Brain = "Guard", RespawnTime = 4,
	},
	SparringDummy = {
		Rig = { Name = "Sparring Dummy", Title = "Attacks", ShirtColor = Color3.fromRGB(140, 50, 50),
			PantsColor = Color3.fromRGB(60, 30, 30), SkinColor = Color3.fromRGB(190, 160, 115), MaxHealth = 600, WalkSpeed = 0 },
		Weapon = "Cutlass", Brain = "Sparring", RespawnTime = 4,
		DamageMultiplier = 0.5, WindupScale = 3.5, -- ~0.42s swings: reactable
	},

	-- Opponents -------------------------------------------------------------
	--[[
		The island has exactly three opponents, in difficulty order:
		  WEST  Veteran     (pirate camp)   easy: slow, readable, long punish windows
		  EAST  Elite       (forest edge)   medium: mixes guard-breaking heavies, blocks a little
		  NORTH Iron Captain (boss arena)   hard: three phases, see BossConfig
		RecoveryScale lengthens the recovery after each enemy attack (a >1 value
		is a punish window); WindupScale lengthens the telegraph.
	]]
	Veteran = {
		Rig = { Name = "Pirate Veteran", Title = "Lv. 2", TemplateName = "Veteran", Scale = 1.1,
			ShirtColor = Color3.fromRGB(150, 60, 50), PantsColor = Color3.fromRGB(60, 50, 40), MaxHealth = 170, WalkSpeed = 12 },
		Weapon = "Cutlass", Brain = "Melee", RespawnTime = 30,
		DamageMultiplier = 0.8, WindupScale = 3.0, RecoveryScale = 3.0,
		Rewards = { Exp = 150, Coins = 50 }, QuestTag = "Veteran", HealOnKill = true,
		AI = {
			DetectRange = 26, LeashRange = 50, AttackRange = 6.5, PatrolRadius = 6, PatrolSpeed = 6, ChaseSpeed = 12,
			Patterns = { { "M1", "M1" }, { "M1" }, { "M1", "M1", "M1" }, { "Heavy" } }, PatternPause = { 2.2, 3.2 },
			BlockChance = 0.08, ReactiveBlockChance = 0, DodgeAfterHits = 0, MaxAttackers = 1,
		},
	},
	Elite = {
		Rig = { Name = "Elite Bosun", Title = "Lv. 5 Elite", TemplateName = "Elite", Scale = 1.3,
			ShirtColor = Color3.fromRGB(40, 40, 60), PantsColor = Color3.fromRGB(25, 25, 35), MaxHealth = 420, WalkSpeed = 13 },
		Weapon = "Cutlass", Brain = "Melee", RespawnTime = 45,
		DamageMultiplier = 1.0, WindupScale = 2.2, RecoveryScale = 2.0,
		Poise = 40, StaggerTime = 2.0, -- shrugs off light hits until 40 damage lands, then staggers
		Rewards = { Exp = 450, Coins = 150 }, QuestTag = "Elite", HealOnKill = true,
		AI = {
			DetectRange = 28, LeashRange = 55, AttackRange = 7, PatrolRadius = 4, PatrolSpeed = 5, ChaseSpeed = 13,
			Patterns = { { "M1", "M1", "M1" }, { "M1", "Heavy" }, { "Heavy" }, { "M1", "M1" } }, PatternPause = { 1.4, 2.2 },
			BlockChance = 0.15, ReactiveBlockChance = 0.12, DodgeAfterHits = 3, MaxAttackers = 1,
		},
	},

	-- Boss (driven by BossService through the same framework) ---------------
	IronCaptain = {
		Rig = { Name = "The Iron Captain", Title = "Boss", TemplateName = "IronCaptain", Scale = 1.9,
			SkinColor = Color3.fromRGB(150, 110, 90), ShirtColor = Color3.fromRGB(70, 74, 82),
			PantsColor = Color3.fromRGB(35, 35, 40), MaxHealth = 1400, WalkSpeed = 12, ShowNameplate = false },
		Weapon = "IronCleaver", Brain = "IronCaptain", RespawnTime = 60, CorpseTime = 6,
		Poise = 70, StaggerTime = 2.5, Boss = true,
	},
}
-- stylua: ignore end

return EnemyConfig
