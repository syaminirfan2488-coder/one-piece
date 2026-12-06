--[[
	AbilityConfig
	Data for the original elemental power "Tidecaller" (implemented in Step 5
	by AbilityService on the server and AbilityController on the client).

	The server reads every number here; the client only uses them for
	cooldown display and prediction. Nothing here is trusted from a client.

	Fields:
	  Slot           input action ("Skill1".."Skill4")
	  Energy         cost, spent through CharacterService:SpendEnergy
	  Cooldown       seconds
	  Damage         per hit (Ticks > 1 means per tick)
	  Range          max distance (projectile travel / dash length / cone length)
	  Radius         AoE radius or projectile/hitbox radius
	  Windup         delay before the effect starts (interruptible)
	  Lockout        time the caster cannot act (ultimate must stay <= 1.6s)
	  Stun / Knockback / Lift / Knockdown   same meaning as CombatConfig
	  UnlockLevel    minimum level; the power itself is unlocked by the quest
]]

local AbilityConfig = {}

AbilityConfig.PowerId = "Tidecaller"
AbilityConfig.DisplayName = "Tidecaller"
AbilityConfig.UnlockedBy = nil :: string? -- QuestConfig quest id that unlocks the power (none since the tutorial quest was removed)

-- stylua: ignore start
AbilityConfig.Skills = {
	RiptideBolt = {
		DisplayName = "Riptide Bolt", Slot = "Skill1", Kind = "Projectile",
		Energy = 25, Cooldown = 4, Damage = 14, Range = 60, Radius = 2.5, Speed = 120,
		Windup = 0.15, Lockout = 0.35, Stun = 0.5, Knockback = 18, Lift = 0,
		UnlockLevel = 1, Animation = "SkillBolt", Sound = "Swing",
	},
	Maelstrom = {
		DisplayName = "Maelstrom", Slot = "Skill2", Kind = "AreaPulse",
		Energy = 40, Cooldown = 10, Damage = 6, Ticks = 4, TickInterval = 0.25, Range = 0, Radius = 14,
		Pull = 22, Windup = 0.3, Lockout = 1.1, Stun = 0.4, Knockback = 0, Lift = 6,
		UnlockLevel = 1, Animation = "SkillMaelstrom", Sound = "Heavy",
	},
	SurgeStep = {
		DisplayName = "Surge Step", Slot = "Skill3", Kind = "Dash",
		Energy = 20, Cooldown = 6, Damage = 10, Range = 30, Radius = 4, Speed = 110,
		Windup = 0.05, Lockout = 0.4, IFrames = 0.3, Stun = 0.6, Knockback = 10, Lift = 0,
		UnlockLevel = 1, Animation = "SkillSurge", Sound = "Swing",
	},
	LeviathansWake = {
		DisplayName = "Leviathan's Wake", Slot = "Skill4", Kind = "Ultimate",
		Energy = 100, Cooldown = 60, Damage = 60, Range = 40, Radius = 12, ConeDot = 0.5,
		Windup = 0.9, Lockout = 1.6, Stun = 1.2, Knockback = 70, Lift = 30, Knockdown = true,
		UnlockLevel = 1, Animation = "SkillUltimate", Sound = "Finisher",
		Cinematic = { Duration = 1.4, CameraDistance = 18, CameraHeight = 7 },
	},
}
-- stylua: ignore end

AbilityConfig.MaxUltimateLockout = 1.6

-- Slot -> skill id, built once for quick input lookup.
AbilityConfig.BySlot = {}
for skillId, skill in AbilityConfig.Skills do
	AbilityConfig.BySlot[skill.Slot] = skillId
end

return AbilityConfig
