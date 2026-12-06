--[[
	PlayerConfig
	Progression formulas and the persistent data template.
]]

local PlayerConfig = {}

PlayerConfig.DataStoreName = "PGL_PlayerData_v1"
PlayerConfig.DataVersion = 1
PlayerConfig.AutosaveInterval = 120
PlayerConfig.SessionLockTimeout = 600 -- a lock older than this is considered abandoned
PlayerConfig.LoadRetries = 6
PlayerConfig.SaveRetries = 4

PlayerConfig.MaxLevel = 50
PlayerConfig.BaseHealth = 150
PlayerConfig.HealthPerLevel = 15
PlayerConfig.MaxEnergy = 100
PlayerConfig.EnergyRegenPerSecond = 10

--[[
	Level scaling (server-side only: CharacterService writes these onto the
	player's CombatState, CombatService applies them when damage is dealt).
	Each level adds outgoing damage and removes a share of incoming damage, so
	EXP from the Veteran and the Elite makes the boss fight genuinely easier.
]]
PlayerConfig.DamagePerLevel = 0.08 -- +8% outgoing damage per level above 1
PlayerConfig.DefensePerLevel = 0.03 -- 3% less damage taken per level above 1
PlayerConfig.MaxDefense = 0.4 -- incoming damage is never reduced by more than 40%

--[[
	Healing (all server-side). Out-of-combat regeneration replaces Roblox's
	default "Health" script; the rest are rewards for playing well.
]]
PlayerConfig.Healing = {
	-- "Out of combat" = CombatConfig.Movement.CombatTagDuration (5s) after the
	-- player last dealt or took damage.
	OutOfCombatPerSecond = 0.06, -- share of max HP per second while out of combat
	InCombatPerSecond = 0.005, -- trickle while fighting (0.5% max HP / s)
	OnKill = 0.35, -- share of max HP restored for defeating a Veteran or Elite
	OnPerfectBlock = 0.04, -- reward for a perfect block (parry)
	OnBossPhase = 0.2, -- boss phase change heals every participant
	OnLevelUp = 1, -- full heal on level up
}

function PlayerConfig.ExpToNext(level: number): number
	return math.floor(100 * level ^ 1.45)
end

function PlayerConfig.MaxHealthFor(level: number): number
	return PlayerConfig.BaseHealth + (level - 1) * PlayerConfig.HealthPerLevel
end

-- Multiplier on every hit the player deals.
function PlayerConfig.DamageMultiplierFor(level: number): number
	return 1 + (math.max(level, 1) - 1) * PlayerConfig.DamagePerLevel
end

-- Multiplier on every hit the player takes (1 = full damage).
function PlayerConfig.DamageTakenMultiplierFor(level: number): number
	local reduction =
		math.min((math.max(level, 1) - 1) * PlayerConfig.DefensePerLevel, PlayerConfig.MaxDefense)
	return 1 - reduction
end

-- Never mutate this table: PlayerDataService deep-copies it.
PlayerConfig.DataTemplate = {
	Version = PlayerConfig.DataVersion,
	Level = 1,
	Exp = 0,
	Coins = 0,
	Weapon = "Cutlass",
	UnlockedAbilities = {},
	Quests = {}, -- [questId] = { Stage = number, Completed = boolean, Progress = number }
	Stats = { EnemiesDefeated = 0, BossesDefeated = 0 },
}

return PlayerConfig
