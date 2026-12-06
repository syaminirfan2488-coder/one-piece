--[[
	NPCConfig
	Friendly NPCs. NPCService builds them at "SpawnMarker:NPC:<id>" markers,
	anchors them (no physics cost) and gives them a ProximityPrompt.
	Talking first checks QuestService; otherwise a random ambient line plays.
]]

local NPCConfig = {}

-- Harbor Master Wren and the tutorial were removed: players spawn and can
-- explore and fight at once. Add friendly NPCs here (id -> data) if needed:
--   MyNpc = { DisplayName, Title, SkinColor, ShirtColor, PantsColor,
--             PromptDistance, Ambient = { lines }, AmbientAfterQuest = { lines } }
-- and a stand in IslandLayout.Npcs.
NPCConfig.Npcs = {}

return NPCConfig
