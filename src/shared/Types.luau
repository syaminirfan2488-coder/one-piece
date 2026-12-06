--[[
	Types
	Shared type definitions. Import with:
	  local Types = require(ReplicatedStorage.Shared.Types)
	  type AttackData = Types.AttackData
]]

export type AttackData = {
	Damage: number,
	Windup: number,
	Recovery: number,
	HitboxSize: Vector3,
	HitboxOffset: number,
	Stun: number,
	Knockback: number,
	Lift: number,
	Lunge: number,
	HitStop: number,
	Shake: number,
	Knockdown: boolean?,
	GuardBreak: boolean?,
	EndsCombo: boolean?,
	Cooldown: number?,
	Animation: string,
	Sound: string,
}

export type AttackInput = "M1" | "Heavy"

-- Snapshot the resolver needs to pick an attack. Built from server state on the
-- server and from predicted local state on the client.
export type ResolveContext = {
	now: number,
	comboIndex: number, -- last M1 index performed in the current chain (0 = none)
	lastM1Time: number,
	lastDodgeTime: number,
	airborne: boolean,
	counterReady: boolean,
	isReady: (attackId: string) -> boolean, -- per-attack cooldown check
}

export type HitResult = "Hit" | "Block" | "PerfectBlock" | "GuardBreak" | "Dodged"

export type AbilityKind = "Projectile" | "AreaPulse" | "Dash" | "Ultimate"

export type AbilityData = {
	DisplayName: string,
	Slot: string,
	Kind: AbilityKind,
	Energy: number,
	Cooldown: number,
	Damage: number,
	Range: number,
	Radius: number,
	Windup: number,
	Lockout: number,
	Stun: number,
	Knockback: number,
	Lift: number,
	UnlockLevel: number,
	Animation: string,
	Sound: string,
	Speed: number?,
	Ticks: number?,
	TickInterval: number?,
	Pull: number?,
	IFrames: number?,
	ConeDot: number?,
	Knockdown: boolean?,
}

export type QuestStageKind = "Talk" | "Train" | "Defeat" | "Discover" | "Enter" | "DefeatBoss"

export type QuestStage = {
	Kind: QuestStageKind,
	Text: string,
	NpcId: string?,
	EnemyType: string?,
	Count: number?,
	Target: string?,
	BossId: string?,
	AttackId: string?,
	Waypoint: string?,
	Dialogue: { string }?,
	Reward: { Exp: number?, Coins: number? }?,
	Done: string?,
}

export type PlayerData = {
	Version: number,
	Level: number,
	Exp: number,
	Coins: number,
	Weapon: string,
	UnlockedAbilities: { [string]: boolean },
	Quests: { [string]: { Stage: number, Completed: boolean, Progress: number? } },
	Stats: { EnemiesDefeated: number, BossesDefeated: number },
}

return {}
