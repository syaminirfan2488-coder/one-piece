--[[
	VFXConfig
	Effect budgets. Mobile/low quality scales particle counts down so dense
	fights stay readable and cheap. Textures are Roblox built-in client content.
]]

local VFXConfig = {
	SparkTexture = "rbxasset://textures/particles/sparkles_main.dds",
	SmokeTexture = "rbxasset://textures/particles/smoke_main.dds",

	SlashColor = Color3.fromRGB(255, 236, 190),
	HeavySlashColor = Color3.fromRGB(255, 190, 90),
	BlockColor = Color3.fromRGB(150, 190, 255),
	PerfectBlockColor = Color3.fromRGB(120, 240, 255),

	ImpactPoolSize = 10,
	DamageNumberPoolSize = 14,
	SlashPoolSize = 8,

	Quality = {
		High = { ParticleScale = 1.0, Shake = 1.0 },
		Low = { ParticleScale = 0.45, Shake = 0.8 },
	},

	MaxTrauma = 1,
	ShakeMaxAngle = math.rad(2.2),
	ShakeMaxOffset = 0.35,
	TraumaDecay = 2.4, -- per second
}

return VFXConfig
