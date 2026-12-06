--[[
	MapService
	Builds Saltmere Isle at server start from Map/IslandLayout (pure data),
	unless a hand-built map exists (Workspace.Map), in which case nothing is
	generated and markers are read from it.

	Zones: harbor + pier spawn, village, training ring, pirate camp, forest
	with the hidden treasure, the Iron Captain's arena, plus dirt paths and
	signposts between them.

	Markers are invisible Parts tagged in CollectionService:
	  "SpawnMarker:<group>"   enemy / boss / arena markers (EnemyService, BossService)
	  "SpawnMarker:Quest:<id>" quest waypoints and targets (QuestService)
	  "SpawnMarker:NPC:<id>"  friendly NPC stands (NPCService)
	Attributes: Yaw (radians) for facing, Radius for zones.

	MOBILE BUDGET
	  * Ground, paths, rocks and hills are Terrain (no parts).
	  * Decoration (leaves, signs, lantern heads, crates) has CanCollide,
	    CanQuery and CanTouch off, and small pieces cast no shadow.
	  * Every building is a handful of large blocks; no unions or meshes.
	  * After building, the BasePart and light counts are compared against
	    IslandLayout.PartBudget / LightBudget and a warning names any excess.
]]

local CollectionService = game:GetService("CollectionService")

local IslandLayout = require(script.Parent.Parent.Map.IslandLayout)

local MapService = {}

local L = IslandLayout
local SEA_LEVEL = L.SeaLevel
local GROUND = L.GroundY
local PIER_START = L.PierStart

local WOOD = Color3.fromRGB(118, 84, 56)
local DARK_WOOD = Color3.fromRGB(80, 56, 36)

local mapFolder: Folder

-- Helpers ------------------------------------------------------------------

local function v(point: { x: number, z: number }, y: number?): Vector3
	return Vector3.new(point.x, y or GROUND, point.z)
end

local function part(props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for key, value in props do
		if key ~= "Parent" then
			(p :: any)[key] = value
		end
	end
	p.Parent = props.Parent
	return p
end

-- Decoration: never collides, never hit by queries, no touch events.
local function decor(props: { [string]: any }): Part
	props.CanCollide = false
	props.CanQuery = false
	props.CanTouch = false
	if props.CastShadow == nil then
		props.CastShadow = false
	end
	return part(props)
end

local function wedge(props: { [string]: any }): WedgePart
	local p = Instance.new("WedgePart")
	p.Anchored = true
	for key, value in props do
		if key ~= "Parent" then
			(p :: any)[key] = value
		end
	end
	p.Parent = props.Parent
	return p
end

local function folderIn(parent: Instance, name: string): Folder
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

local function marker(group: string, position: Vector3, parent: Instance, yaw: number?, radius: number?)
	local p = part({
		Name = "Marker_" .. group,
		Size = Vector3.new(1, 1, 1),
		Position = position,
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		Parent = parent,
	})
	if yaw then
		p:SetAttribute("Yaw", yaw) -- facing used by EnemyService/NPCService (radians)
	end
	if radius then
		p:SetAttribute("Radius", radius)
	end
	CollectionService:AddTag(p, "SpawnMarker:" .. group)
end

local function pointLight(parent: Instance, color: Color3, range: number, brightness: number)
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = range
	light.Brightness = brightness
	light.Shadows = false -- shadowed point lights are expensive on phones
	light.Parent = parent
end

local function color(rgb: { number }): Color3
	return Color3.fromRGB(rgb[1], rgb[2], rgb[3])
end

-- Terrain ------------------------------------------------------------------

local function paintDisc(centre: Vector3, radius: number, material: Enum.Material)
	-- Replaces the top layer of the plateau without changing its height.
	workspace.Terrain:FillCylinder(CFrame.new(centre.X, GROUND - 2, centre.Z), 4, radius, material)
end

local function buildTerrain()
	local terrain = workspace.Terrain
	terrain.WaterColor = Color3.fromRGB(28, 110, 140)
	terrain.WaterTransparency = 0.55
	terrain.WaterWaveSize = 0.18
	terrain.WaterWaveSpeed = 9
	terrain.WaterReflectance = 0.6

	-- Ocean (kept modest for memory on mobile) and sea floor.
	terrain:FillBlock(CFrame.new(0, SEA_LEVEL - 14, 0), Vector3.new(1024, 28, 1024), Enum.Material.Water)
	terrain:FillBlock(CFrame.new(0, SEA_LEVEL - 30, 0), Vector3.new(1024, 4, 1024), Enum.Material.Sand)

	-- Island body: underwater shelf, then 1-stud terraces up to the grass plateau
	-- so the beach is walkable from the pier without jumping.
	terrain:FillCylinder(CFrame.new(0, SEA_LEVEL - 13, 0), 30, L.IslandRadius, Enum.Material.Sand)
	local terraces = {
		{ radius = L.IslandRadius - 6, top = SEA_LEVEL + 2, material = Enum.Material.Sand },
		{ radius = L.IslandRadius - 14, top = SEA_LEVEL + 3, material = Enum.Material.Sand },
		{ radius = L.IslandRadius - 22, top = SEA_LEVEL + 4, material = Enum.Material.Grass },
		{ radius = L.PlateauRadius, top = GROUND, material = Enum.Material.Grass },
	}
	for _, terrace in terraces do
		local bottom = SEA_LEVEL - 2
		local height = terrace.top - bottom
		terrain:FillCylinder(CFrame.new(0, bottom + height / 2, 0), height, terrace.radius, terrace.material)
	end
	for _, hill in L.Hills do
		terrain:FillBall(
			Vector3.new(hill.x, SEA_LEVEL + hill.y, hill.z),
			hill.r,
			(Enum.Material :: any)[hill.material]
		)
	end

	-- Ground materials that make each zone readable from a distance.
	paintDisc(v(L.Zones.Forest), L.Zones.Forest.r, Enum.Material.LeafyGrass)
	paintDisc(v(L.Zones.PirateCamp), L.Zones.PirateCamp.r - 4, Enum.Material.Mud)
	paintDisc(v(L.Zones.Village), 12, Enum.Material.Cobblestone)

	for _, path in L.Paths do
		local from, to = v(path.from, GROUND - 2), v(path.to, GROUND - 2)
		local length = (to - from).Magnitude
		terrain:FillBlock(
			CFrame.lookAt(from:Lerp(to, 0.5), to),
			Vector3.new(path.width, 4, length),
			Enum.Material.Ground
		)
	end
	for _, rock in L.Rocks do
		terrain:FillBall(Vector3.new(rock[1], GROUND + rock[3] * 0.3, rock[2]), rock[3], Enum.Material.Rock)
	end
end

-- Harbor -------------------------------------------------------------------

local function buildHarbor(parent: Instance)
	local folder = folderIn(parent, "Harbor")

	part({
		Name = "Pier",
		Size = Vector3.new(14, 1, 50),
		Position = Vector3.new(0, SEA_LEVEL + 2.5, PIER_START + 25),
		Material = Enum.Material.WoodPlanks,
		Color = WOOD,
		Parent = folder,
	})
	for i = 0, 5 do
		for _, x in { -6.5, 6.5 } do
			part({
				Name = "Post",
				Size = Vector3.new(1.2, 10, 1.2),
				Position = Vector3.new(x, SEA_LEVEL - 2, PIER_START + 4 + i * 9),
				Material = Enum.Material.Wood,
				Color = WOOD:Lerp(Color3.new(0, 0, 0), 0.25),
				Parent = folder,
			})
		end
	end

	local spawnLocation = Instance.new("SpawnLocation")
	spawnLocation.Name = "HarborSpawn"
	spawnLocation.Anchored = true
	spawnLocation.Size = Vector3.new(10, 1, 10)
	spawnLocation.Position = Vector3.new(0, SEA_LEVEL + 3.5, PIER_START + 8)
	spawnLocation.Material = Enum.Material.WoodPlanks
	spawnLocation.Color = WOOD
	spawnLocation.Duration = 2
	spawnLocation.Neutral = true
	spawnLocation.TopSurface = Enum.SurfaceType.Smooth
	spawnLocation.Parent = folder

	-- The wrecked ship the player arrived on, moored beside the pier (5 parts).
	local ship = folderIn(folder, "Ship")
	local hullCFrame = CFrame.new(16, SEA_LEVEL + 1, PIER_START + 30)
	part({
		Name = "Hull",
		Size = Vector3.new(10, 5, 26),
		CFrame = hullCFrame,
		Material = Enum.Material.WoodPlanks,
		Color = DARK_WOOD,
		Parent = ship,
	})
	wedge({
		Name = "Bow",
		Size = Vector3.new(10, 5, 8),
		CFrame = hullCFrame * CFrame.new(0, 0, -17),
		Material = Enum.Material.WoodPlanks,
		Color = DARK_WOOD,
		Parent = ship,
	})
	part({
		Name = "Deck",
		Size = Vector3.new(9, 0.6, 25),
		CFrame = hullCFrame * CFrame.new(0, 2.6, 0),
		Material = Enum.Material.WoodPlanks,
		Color = WOOD,
		Parent = ship,
	})
	part({
		Name = "Mast",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(20, 1.2, 1.2),
		CFrame = hullCFrame * CFrame.new(0, 12, -2) * CFrame.Angles(0, 0, math.rad(90)),
		Material = Enum.Material.Wood,
		Color = DARK_WOOD,
		Parent = ship,
	})
	decor({
		Name = "TornSail",
		Size = Vector3.new(9, 8, 0.2),
		CFrame = hullCFrame * CFrame.new(0, 14, -2.2) * CFrame.Angles(0, 0, math.rad(6)),
		Material = Enum.Material.Fabric,
		Color = Color3.fromRGB(222, 210, 180),
		CastShadow = true,
		Parent = ship,
	})

	-- Cargo crates on the beach and pier (6 parts).
	for _, spec in
		{
			{ 5, PIER_START + 2, 3 },
			{ 5.5, PIER_START + 5, 2 },
			{ -5, PIER_START + 18, 3 },
			{ -10, PIER_START - 10, 3 },
			{ -12.5, PIER_START - 8, 2.4 },
			{ 11, PIER_START - 12, 3 },
		}
	do
		local size = spec[3]
		local ground = SEA_LEVEL + 3 -- pier deck and the upper beach terrace are both at 3
		part({
			Name = "Crate",
			Size = Vector3.new(size, size, size),
			CFrame = CFrame.new(spec[1], ground + size / 2, spec[2]) * CFrame.Angles(0, spec[1] * 0.3, 0),
			Material = Enum.Material.WoodPlanks,
			Color = Color3.fromRGB(150, 112, 70),
			Parent = folder,
		})
	end
end

-- Buildings ----------------------------------------------------------------

-- A house: walls, two roof halves, a door (4 parts).
local function buildHouse(spec: any, parent: Instance)
	local base = CFrame.new(spec.x, GROUND, spec.z) * CFrame.Angles(0, spec.yaw, 0)
	local model = Instance.new("Model")
	model.Name = spec.name
	part({
		Name = "Walls",
		Size = Vector3.new(spec.w, spec.h, spec.d),
		CFrame = base * CFrame.new(0, spec.h / 2, 0),
		Material = Enum.Material.Plaster,
		Color = color(spec.color),
		Parent = model,
	})
	local roofHeight = spec.w * 0.4
	for side = -1, 1, 2 do
		wedge({
			Name = "Roof",
			Size = Vector3.new(spec.d + 1, roofHeight, spec.w / 2 + 0.6),
			CFrame = base
				* CFrame.new(side * (spec.w / 4 + 0.3), spec.h + roofHeight / 2, 0)
				* CFrame.Angles(0, side * -math.pi / 2, 0),
			Material = Enum.Material.WoodPlanks,
			Color = Color3.fromRGB(150, 70, 50),
			Parent = model,
		})
	end
	decor({
		Name = "Door",
		Size = Vector3.new(2.4, 4.2, 0.3),
		-- Doors face +Z of the house (towards where yaw points it).
		CFrame = base * CFrame.new(0, 2.1, spec.d / 2 + 0.1),
		Material = Enum.Material.Wood,
		Color = DARK_WOOD,
		Parent = model,
	})
	model.Parent = parent
end

local function buildStall(spec: any, parent: Instance)
	local base = CFrame.new(spec.x, GROUND, spec.z) * CFrame.Angles(0, spec.yaw, 0)
	part({
		Name = "Counter",
		Size = Vector3.new(6, 3, 2.5),
		CFrame = base * CFrame.new(0, 1.5, 0),
		Material = Enum.Material.WoodPlanks,
		Color = WOOD,
		Parent = parent,
	})
	for side = -1, 1, 2 do
		decor({
			Name = "Post",
			Size = Vector3.new(0.4, 6, 0.4),
			CFrame = base * CFrame.new(side * 2.8, 3, -1),
			Material = Enum.Material.Wood,
			Color = DARK_WOOD,
			Parent = parent,
		})
	end
	decor({
		Name = "Awning",
		Size = Vector3.new(7, 0.3, 3.6),
		CFrame = base * CFrame.new(0, 6, 0) * CFrame.Angles(math.rad(-14), 0, 0),
		Material = Enum.Material.Fabric,
		Color = if spec.x > 55 then Color3.fromRGB(190, 60, 60) else Color3.fromRGB(60, 110, 170),
		CastShadow = true,
		Parent = parent,
	})
end

local function buildLantern(point: { x: number, z: number }, parent: Instance)
	decor({
		Name = "LanternPost",
		Size = Vector3.new(0.4, 7, 0.4),
		Position = v(point, GROUND + 3.5),
		Material = Enum.Material.Wood,
		Color = DARK_WOOD,
		Parent = parent,
	})
	local head = decor({
		Name = "LanternHead",
		Size = Vector3.new(1, 1.2, 1),
		Position = v(point, GROUND + 7.4),
		Material = Enum.Material.Neon,
		Color = Color3.fromRGB(255, 200, 120),
		Parent = parent,
	})
	pointLight(head, Color3.fromRGB(255, 190, 120), 16, 1)
end

local function buildSign(spec: any, parent: Instance)
	local base = CFrame.new(spec.x, GROUND, spec.z) * CFrame.Angles(0, spec.yaw, 0)
	decor({
		Name = "SignPost",
		Size = Vector3.new(0.5, 6, 0.5),
		CFrame = base * CFrame.new(0, 3, 0),
		Material = Enum.Material.Wood,
		Color = DARK_WOOD,
		CastShadow = true,
		Parent = parent,
	})
	local board = decor({
		Name = "SignBoard",
		Size = Vector3.new(7, 1.8, 0.3),
		CFrame = base * CFrame.new(0, 5.2, 0),
		Material = Enum.Material.WoodPlanks,
		Color = WOOD,
		CastShadow = true,
		Parent = parent,
	})
	-- Text on both faces; SurfaceGui text is cheap and stays sharp on phones.
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		local gui = Instance.new("SurfaceGui")
		gui.Face = face
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 40
		gui.LightInfluence = 0.6
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Size = UDim2.fromScale(1, 1)
		label.Font = Enum.Font.GothamBlack
		label.TextScaled = true
		label.TextColor3 = Color3.fromRGB(255, 226, 160)
		label.Text = spec.text
		label.Parent = gui
		gui.Parent = board
	end
end

local function buildVillage(parent: Instance)
	local folder = folderIn(parent, "Village")
	for _, house in L.Houses do
		buildHouse(house, folder)
	end
	for _, stall in L.Stalls do
		buildStall(stall, folder)
	end
	part({
		Name = "Well",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(3, 5, 5),
		CFrame = CFrame.new(v(L.Well, GROUND + 1.5)) * CFrame.Angles(0, 0, math.rad(90)),
		Material = Enum.Material.Cobblestone,
		Color = Color3.fromRGB(140, 136, 128),
		Parent = folder,
	})
	decor({
		Name = "WellWater",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.2, 4, 4),
		CFrame = CFrame.new(v(L.Well, GROUND + 2.6)) * CFrame.Angles(0, 0, math.rad(90)),
		Material = Enum.Material.Glass,
		Color = Color3.fromRGB(40, 110, 140),
		Transparency = 0.2,
		Parent = folder,
	})
	for _, lantern in L.Lanterns do
		buildLantern(lantern, folder)
	end
end

-- Forest & treasure ----------------------------------------------------------

local LEAF = { Color3.fromRGB(62, 120, 58), Color3.fromRGB(78, 138, 62), Color3.fromRGB(54, 104, 66) }

local function buildForest(parent: Instance)
	local folder = folderIn(parent, "Forest")
	local elite = L.EliteSpawn
	marker("Elite", Vector3.new(elite.x, GROUND + 3, elite.z), folder, elite.yaw)
	for index, tree in L.ForestTrees do
		local x, z, scale = tree[1], tree[2], tree[3]
		local trunkHeight = 10 * scale
		part({
			Name = "Trunk",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(trunkHeight, 1.6 * scale, 1.6 * scale),
			CFrame = CFrame.new(x, GROUND + trunkHeight / 2 - 0.5, z) * CFrame.Angles(0, 0, math.rad(90)),
			Material = Enum.Material.Wood,
			Color = Color3.fromRGB(96, 70, 48),
			Parent = folder,
		})
		local canopy = 9 * scale
		decor({
			Name = "Canopy",
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(canopy, canopy, canopy),
			Position = Vector3.new(x, GROUND + trunkHeight + canopy * 0.25, z),
			Material = Enum.Material.Grass,
			Color = LEAF[index % #LEAF + 1],
			CastShadow = true, -- big shapes: worth the shadow
			Parent = folder,
		})
	end

	for _, palm in L.Palms do
		local x, z, yaw = palm[1], palm[2], palm[3]
		local ground = math.sqrt(x * x + z * z) <= L.PlateauRadius and GROUND or GROUND - 1
		local base = CFrame.new(x, ground, z) * CFrame.Angles(0, yaw, 0)
		local top = base * CFrame.new(0, 11, -1.5)
		part({
			Name = "PalmTrunk",
			Size = Vector3.new(1, 12, 1),
			CFrame = base * CFrame.new(0, 5.6, -0.75) * CFrame.Angles(math.rad(-7), 0, 0),
			Material = Enum.Material.Wood,
			Color = Color3.fromRGB(140, 110, 72),
			Parent = folder,
		})
		for _, angle in { 0, 90 } do
			decor({
				Name = "Frond",
				Size = Vector3.new(11, 0.3, 2.4),
				CFrame = top * CFrame.Angles(0, math.rad(angle), math.rad(8)),
				Material = Enum.Material.Grass,
				Color = Color3.fromRGB(70, 140, 60),
				CastShadow = true,
				Parent = folder,
			})
		end
	end
end

local function buildTreasure(parent: Instance)
	local spec = L.Treasure
	local model = Instance.new("Model")
	model.Name = "HiddenTreasure"
	local base = CFrame.new(spec.x, GROUND, spec.z) * CFrame.Angles(0, spec.yaw, 0)
	local chest = part({
		Name = "Chest",
		Size = Vector3.new(3.2, 2, 2.2),
		CFrame = base * CFrame.new(0, 1, 0),
		Material = Enum.Material.WoodPlanks,
		Color = Color3.fromRGB(120, 82, 46),
		Parent = model,
	})
	part({
		Name = "Lid",
		Size = Vector3.new(3.3, 0.7, 2.3),
		CFrame = base * CFrame.new(0, 2.35, 0),
		Material = Enum.Material.Wood,
		Color = Color3.fromRGB(150, 112, 50),
		Parent = model,
	})
	-- A faint glimmer: one cheap emitter so the chest can be spotted up close.
	local sparkle = Instance.new("ParticleEmitter")
	sparkle.Name = "Glimmer"
	sparkle.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparkle.Rate = 3
	sparkle.Lifetime = NumberRange.new(0.8, 1.4)
	sparkle.Speed = NumberRange.new(0.5, 1.5)
	sparkle.Size = NumberSequence.new(0.5)
	sparkle.Color = ColorSequence.new(Color3.fromRGB(255, 220, 130))
	sparkle.LightEmission = 1
	sparkle.Parent = chest
	model.PrimaryPart = chest
	model.Parent = parent
	marker("Quest:HiddenTreasure", v(spec, GROUND + 2), parent, spec.yaw)
end

-- Training ring ----------------------------------------------------------------

local function buildTrainingArea(parent: Instance)
	local folder = folderIn(parent, "TrainingArea")
	local zone = L.Zones.TrainingRing
	local center = v(zone, GROUND + 0.5) -- slab top sits 1 stud above the grass
	part({
		Name = "Ring",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1, 56, 56),
		CFrame = CFrame.new(center) * CFrame.Angles(0, 0, math.rad(90)),
		Material = Enum.Material.Slate,
		Color = Color3.fromRGB(96, 92, 88),
		Parent = folder,
	})
	part({
		Name = "RingTrim",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1.1, 58, 58),
		CFrame = CFrame.new(center - Vector3.new(0, 0.1, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Material = Enum.Material.WoodPlanks,
		Color = WOOD,
		Parent = folder,
	})
	for i = 0, 5 do
		local angle = i / 6 * math.pi * 2
		local position = center + Vector3.new(math.cos(angle) * 30, 3, math.sin(angle) * 30)
		local pole = part({
			Name = "Torch",
			Size = Vector3.new(0.6, 6, 0.6),
			Position = position,
			Material = Enum.Material.Wood,
			Color = DARK_WOOD,
			Parent = folder,
		})
		local flame = decor({
			Name = "Flame",
			Size = Vector3.new(0.9, 0.9, 0.9),
			Position = position + Vector3.new(0, 3.4, 0),
			Material = Enum.Material.Neon,
			Color = Color3.fromRGB(255, 170, 70),
			Parent = pole,
		})
		pointLight(flame, Color3.fromRGB(255, 170, 90), 14, 1.2)
	end

	local slots = {
		TrainingDummy = { Vector3.new(-12, 3, -6), Vector3.new(0, 3, -10), Vector3.new(12, 3, -6) },
		GuardDummy = { Vector3.new(-12, 3, 10) },
		SparringDummy = { Vector3.new(12, 3, 10) },
	}
	for group, offsets in slots do
		for _, offset in offsets do
			marker(group, center + offset, folder)
		end
	end
end

-- Pirate camp ---------------------------------------------------------------------

local function buildCamp(parent: Instance)
	local folder = folderIn(parent, "PirateCamp")
	local center = v(L.Zones.PirateCamp)
	local wood = Color3.fromRGB(104, 74, 50)

	-- Palisade arc on the far (west) side, open towards the island centre.
	for i = 0, 10 do
		local angle = math.rad(110 + i * 14)
		local position = center + Vector3.new(math.cos(angle) * 22, 3.5, math.sin(angle) * 22)
		part({
			Name = "Stake",
			Size = Vector3.new(1.4, 8, 1.4),
			CFrame = CFrame.new(position) * CFrame.Angles(0, -angle, math.rad(8)),
			Material = Enum.Material.Wood,
			Color = wood,
			Parent = folder,
		})
	end
	-- Tents and crates: cover that breaks line of sight.
	for _, spec in
		{
			{ Vector3.new(-12, 2.5, -14), Vector3.new(10, 5, 8) },
			{ Vector3.new(10, 2.5, -16), Vector3.new(9, 5, 8) },
			{ Vector3.new(-16, 1, 10), Vector3.new(3, 2, 3) },
			{ Vector3.new(14, 1, 12), Vector3.new(3, 2, 3) },
		}
	do
		part({
			Name = "Cover",
			Size = spec[2],
			Position = center + spec[1],
			Material = Enum.Material.Fabric,
			Color = Color3.fromRGB(150, 128, 96),
			Parent = folder,
		})
	end
	local fire = decor({
		Name = "Campfire",
		Size = Vector3.new(2, 1, 2),
		Position = center + Vector3.new(0, 0.5, 0),
		Material = Enum.Material.Neon,
		Color = Color3.fromRGB(255, 140, 60),
		Parent = folder,
	})
	pointLight(fire, Color3.fromRGB(255, 160, 80), 22, 1.5)

	for group, offsets in L.CampSpawns do
		for _, offset in offsets do
			marker(group, center + Vector3.new(offset[1], 3, offset[2]), folder, L.CampFacing)
		end
	end
end

-- Boss arena ----------------------------------------------------------------------

local function buildArena(parent: Instance)
	local folder = folderIn(parent, "BossArena")
	local point = L.QuestPoints.BossArena
	local radius = point.radius
	local center = v(L.Zones.BossArena, GROUND + 1)

	part({
		Name = "Floor",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1, radius * 2, radius * 2),
		CFrame = CFrame.new(center - Vector3.new(0, 0.5, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Material = Enum.Material.Cobblestone,
		Color = Color3.fromRGB(88, 86, 84),
		Parent = folder,
	})
	-- Ring of broken pillars, with the entrance gap facing the island (south).
	for i = 0, 17 do
		local angle = i / 18 * math.pi * 2
		if math.abs(angle - math.pi / 2) >= 0.4 then
			local height = 7 + (i % 3) * 3
			part({
				Name = "Pillar",
				Size = Vector3.new(3, height, 3),
				Position = center + Vector3.new(
					math.cos(angle) * (radius + 2),
					height / 2 - 0.5,
					math.sin(angle) * (radius + 2)
				),
				Material = Enum.Material.Slate,
				Color = Color3.fromRGB(70, 72, 78),
				Parent = folder,
			})
		end
	end
	part({
		Name = "Anchor",
		Size = Vector3.new(2, 14, 2),
		Position = center + Vector3.new(0, 6.5, -radius + 4),
		Material = Enum.Material.CorrodedMetal,
		Color = Color3.fromRGB(110, 70, 50),
		Parent = folder,
	})

	marker("BossArenaCenter", center + Vector3.new(0, 1, 0), folder, nil, radius)
	marker("IronCaptain", center + Vector3.new(0, 4, -radius + 12), folder, math.pi)
end

-- Quest points, NPC stands, signs -------------------------------------------------

local function buildPointsOfInterest(parent: Instance)
	local folder = folderIn(parent, "PointsOfInterest")
	for id, point in L.QuestPoints do
		if id ~= "HiddenTreasure" then -- the chest places its own marker
			marker("Quest:" .. id, v(point, GROUND + 2), folder, nil, point.radius)
		end
	end
	for id, npc in L.Npcs do
		marker("NPC:" .. id, v(npc, GROUND + 3), folder, npc.yaw)
	end
	for _, sign in L.Signs do
		buildSign(sign, folder)
	end
end

local function reportBudget()
	local parts, lights = 0, 0
	for _, descendant in mapFolder:GetDescendants() do
		if descendant:IsA("BasePart") then
			parts += 1
		elseif descendant:IsA("Light") then
			lights += 1
		end
	end
	if parts > L.PartBudget or lights > L.LightBudget then
		warn(`[MapService] over mobile budget: {parts}/{L.PartBudget} parts, {lights}/{L.LightBudget} lights`)
	else
		print(
			`[MapService] Saltmere Isle built: {parts} parts, {lights} lights (budget {L.PartBudget}/{L.LightBudget})`
		)
	end
end

function MapService:BuildIsland()
	mapFolder = Instance.new("Folder")
	mapFolder.Name = "Map"

	buildTerrain()
	buildHarbor(mapFolder)
	buildVillage(mapFolder)
	buildTrainingArea(mapFolder)
	buildCamp(mapFolder)
	buildForest(mapFolder)
	buildTreasure(mapFolder)
	buildArena(mapFolder)
	buildPointsOfInterest(mapFolder)

	mapFolder.Parent = workspace
	reportBudget()
end

function MapService:GetMarkers(group: string): { BasePart }
	local result = {}
	for _, instance in CollectionService:GetTagged("SpawnMarker:" .. group) do
		if instance:IsA("BasePart") and instance:IsDescendantOf(workspace) then
			table.insert(result, instance)
		end
	end
	return result
end

-- First marker's position for a group (quest waypoints), or nil.
function MapService:GetPoint(group: string): Vector3?
	local markerPart = self:GetMarkers(group)[1]
	return if markerPart then markerPart.Position else nil
end

function MapService:Init()
	local existing = workspace:FindFirstChild("Map")
	if existing then
		print("[MapService] Using hand-built Workspace.Map")
		return
	end
	-- Studio's default Baseplate template would sit over the generated ocean.
	local baseplate = workspace:FindFirstChild("Baseplate")
	if baseplate and baseplate:IsA("BasePart") then
		print("[MapService] Removing default Baseplate in favour of the generated island")
		baseplate:Destroy()
	end
	-- The template's SpawnLocation sits at the origin, inside the island's
	-- terrain (plateau at y = GroundY): players would spawn buried in the
	-- training ring. The island has its own HarborSpawn on the pier.
	for _, child in workspace:GetChildren() do
		if child:IsA("SpawnLocation") then
			print(`[MapService] Removing template {child.Name} (players spawn at the harbor)`)
			child:Destroy()
		end
	end
	self:BuildIsland()
end

function MapService:Start() end

return MapService
