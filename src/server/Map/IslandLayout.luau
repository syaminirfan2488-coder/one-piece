--[[
	IslandLayout
	Saltmere Isle as pure data: every zone, building, tree, path, sign, NPC
	and quest point. MapService builds the island from this table; the unit
	tests (tests/IslandLayout.spec.luau) check it without Roblox:
	  * everything sits on the flat plateau and inside the island,
	  * zones do not overlap, props stay off paths and out of other zones,
	  * pirates cannot notice players in the harbor, village or training ring,
	  * the generated part count stays inside the mobile budget.

	Coordinates are studs on the X/Z plane; the plateau surface is at GroundY.
	"yaw" is the rotation about Y in radians. Characters and markers face their
	LookVector (yaw 0 = north/-Z, pi = south/+Z); house doors and stall counters
	are on their local +Z side (yaw 0 = door faces south).

	Map overview (north is -Z):

	                 BossArena (0,-80)
	   hill                                hill
	PirateCamp (-95,-5)   TrainingRing (0,40)   Forest (85,-15)
	                                 Village (55,75)
	       hill              Harbor (0,125) + pier -> sea (south)
]]

local IslandLayout = {}

IslandLayout.SeaLevel = 0
IslandLayout.IslandRadius = 150
IslandLayout.PlateauRadius = 120 -- flat top ends here, then terraces down to the beach
IslandLayout.GroundY = 5 -- plateau surface height
IslandLayout.PierStart = 142 -- z where the pier meets the beach

-- Mobile budget: generated BaseParts (excluding characters). Checked by tests
-- (estimate) and at runtime by MapService (actual count, warning if over).
IslandLayout.PartBudget = 700
IslandLayout.LightBudget = 16

-- stylua: ignore start
IslandLayout.Zones = {
	Harbor       = { x = 0,   z = 125, r = 22 },
	Village      = { x = 55,  z = 75,  r = 26 },
	TrainingRing = { x = 0,   z = 40,  r = 30 },
	PirateCamp   = { x = -95, z = -5,  r = 24 },
	Forest       = { x = 85,  z = -15, r = 30 },
	BossArena    = { x = 0,   z = -80, r = 37 },
}

-- Terrain hills (balls of terrain; y is the ball centre).
IslandLayout.Hills = {
	{ x = -70, z = -60, y = -4,  r = 34, material = "Grass" },
	{ x = 80,  z = -75, y = -10, r = 32, material = "LeafyGrass" },
	{ x = -90, z = 70,  y = -14, r = 30, material = "Rock" },
}

-- Dirt paths between zones (terrain, no parts).
IslandLayout.Paths = {
	{ from = { x = 0,   z = 118 }, to = { x = 0,   z = 72 },  width = 8 }, -- harbor -> ring
	{ from = { x = 0,   z = 8 },   to = { x = 0,   z = -44 }, width = 8 }, -- ring -> arena
	{ from = { x = 8,   z = 112 }, to = { x = 42,  z = 86 },  width = 7 }, -- harbor -> village
	{ from = { x = 38,  z = 62 },  to = { x = 25,  z = 50 },  width = 6 }, -- village -> ring
	{ from = { x = -30, z = 36 },  to = { x = -70, z = 4 },   width = 7 }, -- ring -> camp
	{ from = { x = 29,  z = 32 },  to = { x = 57,  z = -5 },  width = 6 }, -- ring -> forest
}

-- Friendly NPC stands (id -> { x, z, yaw }). Empty: Harbor Master Wren and
-- the tutorial were removed. The harbor hut below stays as scenery.
IslandLayout.Npcs = {}

-- Houses: footprint w x d, wall height h, facing yaw. Each = 4 parts.
IslandLayout.Houses = {
	{ name = "HarborMasterHut", x = -20, z = 106, w = 10, d = 8, h = 8, yaw = 0, color = { 176, 138, 96 } },
	-- Village: a ring of houses around the well, doors facing the plaza.
	{ name = "House", x = 74.0, z = 75.0, w = 9, d = 8, h = 7, yaw = math.rad(-90),  color = { 226, 214, 188 } },
	{ name = "House", x = 68.4, z = 88.4, w = 9, d = 8, h = 7, yaw = math.rad(-135), color = { 200, 168, 128 } },
	{ name = "House", x = 55.0, z = 94.0, w = 9, d = 8, h = 7, yaw = math.rad(180),  color = { 236, 226, 204 } },
	{ name = "House", x = 36.0, z = 75.0, w = 9, d = 8, h = 7, yaw = math.rad(90),   color = { 214, 190, 150 } },
	{ name = "House", x = 50.1, z = 56.6, w = 9, d = 8, h = 7, yaw = math.rad(15),   color = { 226, 214, 188 } },
	{ name = "House", x = 63.0, z = 57.8, w = 9, d = 8, h = 7, yaw = math.rad(-25),  color = { 200, 168, 128 } },
}

IslandLayout.Stalls = { -- market stalls, 4 parts each
	{ x = 48, z = 79, yaw = math.rad(120) }, -- counter (+Z side) faces the well
	{ x = 62, z = 71, yaw = math.rad(-60) },
}
IslandLayout.Well = { x = 55, z = 75 }
IslandLayout.Lanterns = { -- 2 parts + 1 light each
	{ x = 62, z = 82 }, { x = 48, z = 68 }, { x = 47, z = 84 }, { x = 64, z = 67 },
	{ x = -5, z = 117 }, { x = 5, z = 117 },
}

-- Forest: broadleaf trees (2 parts each). Positions generated once, then fixed.
IslandLayout.ForestTrees = {
	{ 80, -5, 1.18 }, { 104, -6, 1.03 }, { 93, -11, 1.06 }, { 90, -24, 0.96 }, { 65, -35, 1.14 },
	{ 62, 2, 0.87 }, { 76, 9, 0.94 }, { 65, -26, 1.04 }, { 78, -17, 0.88 }, { 92, 8, 1.06 },
	{ 70, -10, 1.25 }, { 80, -29, 1.14 }, { 58, -19, 1.21 }, { 73, -37, 1.14 }, { 62, -11, 0.88 },
	{ 111, -16, 0.99 }, { 96, -39, 0.99 }, { 87, -1, 1.09 }, { 72, -23, 0.85 }, { 90, -32, 1.05 },
	{ 100, -12, 0.98 }, { 108, -23, 0.94 }, { 101, 6, 1.34 }, { 100, -24, 1.08 }, { 82, -36, 1.01 },
	{ 87, -43, 1.07 }, { 69, -3, 1.34 }, { 98, -1, 1.31 }, { 110, -3, 1.17 }, { 84, 10, 1.0 },
	{ 95, -18, 1.26 }, { 87, -15, 1.1 }, { 109, -31, 1.07 }, { 67, -18, 1.02 },
}
-- Palms around the coast (3 parts each): { x, z, yaw }.
IslandLayout.Palms = {
	{ 96, 39, 6.08 }, { 108, 22, 5.62 }, { -47, -103, 4.53 }, { -104, 29, 0.25 }, { -34, 96, 1.58 },
	{ -56, 90, 4.29 }, { 36, 105, 4.64 }, { 44, -93, 1.39 }, { 36, -104, 5.17 }, { 88, 51, 3.13 },
}
-- Terrain boulders (no parts): { x, z, radius }.
IslandLayout.Rocks = {
	{ 104, -36, 2.6 }, { 95, -29, 2.0 }, { 106, -28, 1.8 }, { 75, 2, 2.2 }, { 92, -20, 1.6 },
	{ -78, -22, 2.4 }, { -112, 8, 2.8 }, { 30, -60, 2.2 }, { -30, -62, 2.6 },
}

-- The hidden treasure: a chest tucked between boulders in the forest.
IslandLayout.Treasure = { x = 100, z = -32, yaw = math.rad(-120) }

-- Pirate camp spawn markers (offsets from the camp centre) and its yaw.
-- WEST: exactly one opponent, the Veteran (the easy first fight).
IslandLayout.CampFacing = -math.pi / 2 -- towards the island centre (+X)
IslandLayout.CampSpawns = {
	Veteran = { { 6, -6 } },
}

-- EAST: exactly one Elite, standing guard at the west edge of the forest,
-- facing the island centre (yaw +pi/2 = facing -X). Absolute x, z.
IslandLayout.EliteSpawn = { x = 52, z = -6, yaw = math.pi / 2 }

IslandLayout.Signs = { -- 2 parts each
	{ x = 12,  z = 119, yaw = math.pi,           text = "SALTMERE HARBOR" },
	{ x = 40,  z = 94,  yaw = math.rad(150),     text = "SALTMERE VILLAGE" },
	{ x = -34, z = 30,  yaw = math.rad(-90),     text = "PIRATE CAMP - DANGER" },
	{ x = 34,  z = 24,  yaw = math.rad(90),      text = "WHISPERING FOREST" },
	{ x = 7,   z = -36, yaw = math.pi,           text = "THE IRON CAPTAIN'S ARENA" },
}

-- Quest waypoints (QuestConfig stages name these; MapService places markers).
IslandLayout.QuestPoints = {
	TrainingRing     = { x = 0, z = 40 },
	PirateCamp       = { x = -80, z = -2 },
	ForestEdge       = { x = 60, z = -6 },
	EliteGround      = { x = 52, z = -6 },
	BossArena        = { x = 0, z = -80, radius = 34 },
	HiddenTreasure   = { x = 100, z = -32 },
}

-- Parts each builder creates (MapService must keep to these; the runtime
-- count in MapService is the real check).
IslandLayout.PartsPer = {
	House = 4, Stall = 4, Lantern = 2, Tree = 2, Palm = 3, Sign = 2,
	Well = 2, Treasure = 2,
	FixedHarbor = 26, -- pier, 12 posts, spawn, ship (5), 6 crates
	FixedTraining = 14, -- ring, trim, 6 torches x 2
	FixedCamp = 16, -- 11 stakes, 4 covers, fire
	FixedArena = 17, -- floor, 15 pillars, anchor
	Markers = 40, -- invisible spawn / quest markers (upper bound)
}
-- stylua: ignore end

function IslandLayout.estimateParts(): number
	local per = IslandLayout.PartsPer
	return #IslandLayout.Houses * per.House
		+ #IslandLayout.Stalls * per.Stall
		+ #IslandLayout.Lanterns * per.Lantern
		+ #IslandLayout.ForestTrees * per.Tree
		+ #IslandLayout.Palms * per.Palm
		+ #IslandLayout.Signs * per.Sign
		+ per.Well
		+ per.Treasure
		+ per.FixedHarbor
		+ per.FixedTraining
		+ per.FixedCamp
		+ per.FixedArena
		+ per.Markers
end

function IslandLayout.estimateLights(): number
	return #IslandLayout.Lanterns + 6 + 1 -- lanterns, ring torches, campfire
end

return IslandLayout
