--[[
	NPCConfig
	Friendly NPCs. NPCService builds them at "SpawnMarker:NPC:<id>" markers,
	anchors them (no physics cost) and gives them a ProximityPrompt.
	Talking first checks QuestService; otherwise a random ambient line plays.
]]

local NPCConfig = {}

-- stylua: ignore start
NPCConfig.Npcs = {
	HarborMasterWren = {
		DisplayName = "Harbor Master Wren",
		Title = "Harbor Master",
		SkinColor = Color3.fromRGB(198, 150, 112),
		ShirtColor = Color3.fromRGB(40, 70, 110),
		PantsColor = Color3.fromRGB(60, 52, 44),
		PromptDistance = 10,
		Ambient = {
			"A pirate Veteran holds the camp west of the training ring. Beat the Veteran first, then the Elite to the east.",
			"The tide's been strange since the Iron Captain came.",
			"Saltmere was a quiet harbor once. It will be again.",
		},
		AmbientAfterQuest = {
			"Saltmere sleeps easier with you around, sailor.",
			"That shell still humming? Listen to it.",
		},
	},
}
-- stylua: ignore end

return NPCConfig
