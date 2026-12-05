--[[
	SoundConfig
	Sound keys used by combat. The only filled-in values are Roblox's built-in
	client content (rbxasset://sounds/...), which ships with every Roblox install
	and needs no upload. Replace them with your own or properly licensed audio
	("rbxassetid://<id>") before release. Empty Id = silent, never an error.
]]

local SoundConfig = {
	Swing = { Id = "rbxasset://sounds/swordslash.wav", Volume = 0.45, PitchRange = { 0.95, 1.1 } },
	Finisher = { Id = "rbxasset://sounds/swordlunge.wav", Volume = 0.6, PitchRange = { 0.85, 0.95 } },
	Heavy = { Id = "rbxasset://sounds/swordlunge.wav", Volume = 0.65, PitchRange = { 0.7, 0.8 } },
	Unsheath = { Id = "rbxasset://sounds/unsheath.wav", Volume = 0.4, PitchRange = { 1, 1 } },
	Impact = { Id = "", Volume = 0.6, PitchRange = { 0.9, 1.1 } }, -- TODO: licensed flesh/metal impact
	Block = { Id = "", Volume = 0.6, PitchRange = { 0.95, 1.05 } }, -- TODO: metal clang
	PerfectBlock = { Id = "", Volume = 0.8, PitchRange = { 1.1, 1.15 } }, -- TODO: bright parry ring
	GuardBreak = { Id = "", Volume = 0.8, PitchRange = { 0.8, 0.9 } },
	Dodge = { Id = "", Volume = 0.4, PitchRange = { 1, 1.1 } }, -- TODO: whoosh
	Land = { Id = "", Volume = 0.5, PitchRange = { 0.9, 1 } },
}

return SoundConfig
