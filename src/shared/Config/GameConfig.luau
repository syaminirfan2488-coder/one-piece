--[[
	GameConfig
	Game-wide identity, version and feature flags. Bump Version on every
	release; both bootstraps print it so bug reports say which build they hit.
]]

local RunService = game:GetService("RunService")

local GameConfig = {
	Codename = "Project Grand Line", -- internal codename; choose an original public title before release
	Chapter = "The First Voyage",
	Version = "0.6.0",

	IsStudio = RunService:IsStudio(),

	-- Feature flags: systems not yet built stay off so nothing half-finished
	-- reaches players.
	Features = {
		Abilities = false, -- Step 5
		Quests = true, -- Stage 4: The First Voyage
		Boss = true, -- Step 8 (Stage 3): Iron Captain encounter
	},

	Debug = {
		VerboseBoot = RunService:IsStudio(), -- per-service Init timings in the output
	},

	ClientReadyTimeout = 20, -- seconds the client waits for the server before warning
}

return GameConfig
