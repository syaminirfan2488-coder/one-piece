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
PlayerConfig.BaseHealth = 100
PlayerConfig.HealthPerLevel = 6
PlayerConfig.MaxEnergy = 100
PlayerConfig.EnergyRegenPerSecond = 8

function PlayerConfig.ExpToNext(level: number): number
	return math.floor(100 * level ^ 1.45)
end

function PlayerConfig.MaxHealthFor(level: number): number
	return PlayerConfig.BaseHealth + (level - 1) * PlayerConfig.HealthPerLevel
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
