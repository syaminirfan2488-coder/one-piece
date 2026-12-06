--[[
	AnimationConfig
	Animation asset IDs. NONE of these are filled in: no real IDs are invented.

	Until an ID is supplied the client uses the procedural pose for that key
	(src/client/Animation/ProceduralPoses.luau), so combat stays readable.

	To add a real animation (see docs/ASSETS.md for the full walkthrough):
	  1. Animate on an R15 rig in Studio's Animation Editor.
	  2. Publish to Roblox (owned by the same user/group that owns the experience).
	  3. Paste the number here as "rbxassetid://1234567890".

	Priority: Movement keys use Core/Movement, combat keys use Action, hit
	reactions use Action2 so they override an interrupted swing.
]]

local AnimationConfig = {
	-- Locomotion is handled by Roblox's default Animate script (Idle, Walk,
	-- Run, Jump, Fall). Override these to replace them.
	Idle = { Id = "", Priority = Enum.AnimationPriority.Idle },
	CombatIdle = { Id = "", Priority = Enum.AnimationPriority.Idle },
	Sprint = { Id = "", Priority = Enum.AnimationPriority.Movement },
	Land = { Id = "", Priority = Enum.AnimationPriority.Action },
	Dodge = { Id = "", Priority = Enum.AnimationPriority.Action },
	Block = { Id = "", Priority = Enum.AnimationPriority.Action, Looped = true },

	M1_1 = { Id = "", Priority = Enum.AnimationPriority.Action },
	M1_2 = { Id = "", Priority = Enum.AnimationPriority.Action },
	M1_3 = { Id = "", Priority = Enum.AnimationPriority.Action },
	Finisher = { Id = "", Priority = Enum.AnimationPriority.Action },
	Heavy = { Id = "", Priority = Enum.AnimationPriority.Action },
	Launcher = { Id = "", Priority = Enum.AnimationPriority.Action },
	AirSlam = { Id = "", Priority = Enum.AnimationPriority.Action },
	DashStrike = { Id = "", Priority = Enum.AnimationPriority.Action },
	Counter = { Id = "", Priority = Enum.AnimationPriority.Action },

	HitReact = { Id = "", Priority = Enum.AnimationPriority.Action2 },
	HitReactBack = { Id = "", Priority = Enum.AnimationPriority.Action2 },
	BlockImpact = { Id = "", Priority = Enum.AnimationPriority.Action2 },
	Stagger = { Id = "", Priority = Enum.AnimationPriority.Action2 },
	Roar = { Id = "", Priority = Enum.AnimationPriority.Action }, -- boss intro / phase change
	Death = { Id = "", Priority = Enum.AnimationPriority.Action4 },
}

return AnimationConfig
