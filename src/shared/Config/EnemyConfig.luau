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
]]

local EnemyConfig = {}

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

	-- Pirates --------------------------------------------------------------
	Deckhand = {
		Rig = { Name = "Deckhand", Title = "Lv. 3", TemplateName = "Deckhand", ShirtColor = Color3.fromRGB(150, 60, 50),
			PantsColor = Color3.fromRGB(60, 50, 40), MaxHealth = 80, WalkSpeed = 13 },
		Weapon = "Cutlass", Brain = "Melee", RespawnTime = 20,
		DamageMultiplier = 0.7, WindupScale = 2.4,
		Rewards = { Exp = 35, Coins = 12 }, QuestTag = "Deckhand",
		AI = {
			DetectRange = 40, LeashRange = 75, AttackRange = 6.5, PatrolRadius = 12, PatrolSpeed = 7, ChaseSpeed = 14,
			Patterns = { { "M1", "M1", "M1" }, { "M1", "M1" } }, PatternPause = { 1.4, 2.2 },
			BlockChance = 0.15, ReactiveBlockChance = 0, DodgeAfterHits = 0, MaxAttackers = 2,
		},
	},
	Duelist = {
		Rig = { Name = "Duelist", Title = "Lv. 6", TemplateName = "Duelist", ShirtColor = Color3.fromRGB(40, 40, 60),
			PantsColor = Color3.fromRGB(25, 25, 35), MaxHealth = 160, WalkSpeed = 15 },
		Weapon = "Cutlass", Brain = "Melee", RespawnTime = 30,
		DamageMultiplier = 0.9, WindupScale = 2.2,
		Rewards = { Exp = 70, Coins = 25 },
		AI = {
			DetectRange = 45, LeashRange = 80, AttackRange = 6.5, PatrolRadius = 0, PatrolSpeed = 0, ChaseSpeed = 16,
			Patterns = { { "M1", "M1", "M1", "M1" }, { "M1", "Heavy" }, { "Heavy" } }, PatternPause = { 0.9, 1.6 },
			BlockChance = 0.2, ReactiveBlockChance = 0.35, DodgeAfterHits = 2, MaxAttackers = 2,
		},
	},
	BosunBrute = {
		Rig = { Name = "Bosun Brute", Title = "Elite", TemplateName = "BosunBrute", Scale = 1.35,
			ShirtColor = Color3.fromRGB(90, 70, 50), PantsColor = Color3.fromRGB(40, 35, 30), MaxHealth = 400, WalkSpeed = 11 },
		Weapon = "Cutlass", Brain = "Melee", RespawnTime = 45,
		DamageMultiplier = 1.3, WindupScale = 2.2,
		Poise = 60, StaggerTime = 1.8, -- hyper-armour: shrugs off stun until 60 damage lands
		Rewards = { Exp = 150, Coins = 60 },
		AI = {
			DetectRange = 40, LeashRange = 70, AttackRange = 7.5, PatrolRadius = 6, PatrolSpeed = 5, ChaseSpeed = 12,
			Patterns = { { "Heavy" }, { "M1", "M1" }, { "M1", "M1", "Heavy" } }, PatternPause = { 1.6, 2.4 },
			BlockChance = 0, ReactiveBlockChance = 0, DodgeAfterHits = 0, MaxAttackers = 2,
		},
	},

	-- Boss (driven by BossService through the same framework) ---------------
	IronCaptain = {
		Rig = { Name = "The Iron Captain", Title = "Boss", TemplateName = "IronCaptain", Scale = 1.9,
			SkinColor = Color3.fromRGB(150, 110, 90), ShirtColor = Color3.fromRGB(70, 74, 82),
			PantsColor = Color3.fromRGB(35, 35, 40), MaxHealth = 2400, WalkSpeed = 12, ShowNameplate = false },
		Weapon = "IronCleaver", Brain = "IronCaptain", RespawnTime = 60, CorpseTime = 6,
		Poise = 90, StaggerTime = 2.5, Boss = true,
	},
}
-- stylua: ignore end

return EnemyConfig
