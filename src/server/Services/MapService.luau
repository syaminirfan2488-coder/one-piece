--[[
	MapService
	Builds the playable space at server start when no hand-built map exists.

	STAGE 3 SCOPE: a compact island core (beach, grass plateau, harbor spawn,
	training ring), a pirate camp (west) and the Iron Captain's arena (north)
	so enemies and the boss can be tested. The full starter island (village,
	forest, treasure) is Step 9 and will extend BuildIsland().

	If Workspace already contains a Model/Folder named "Map" (e.g. a map built
	by hand in Studio), nothing is generated and markers are read from it.

	Markers are Parts tagged in CollectionService:
	  "SpawnMarker:<group>" -> used by EnemyService etc. via GetMarkers(group)
]]

local CollectionService = game:GetService("CollectionService")

local MapService = {}

local SEA_LEVEL = 0
local ISLAND_RADIUS = 150
local PLATEAU_HEIGHT = 6
local PIER_START = ISLAND_RADIUS - 8 -- z where the pier meets the beach (top y = 2)

local mapFolder: Folder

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

local function marker(group: string, position: Vector3, parent: Instance, yaw: number?)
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
		p:SetAttribute("Yaw", yaw) -- facing used by EnemyService (radians)
	end
	CollectionService:AddTag(p, "SpawnMarker:" .. group)
end

-- Pirate camp (west): Deckhands, a Duelist and a Bosun Brute. Far enough from
-- the training ring that nothing there can aggro on players practising.
local CAMP_CENTER = Vector3.new(-85, SEA_LEVEL + PLATEAU_HEIGHT - 1, 0)

local function buildCamp(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "PirateCamp"
	folder.Parent = parent
	local wood = Color3.fromRGB(104, 74, 50)

	-- Palisade arc on the far (west) side, open towards the island centre.
	for i = 0, 10 do
		local angle = math.rad(110 + i * 14)
		local position = CAMP_CENTER + Vector3.new(math.cos(angle) * 26, 3.5, math.sin(angle) * 26)
		part({
			Name = "Stake",
			Size = Vector3.new(1.4, 8, 1.4),
			CFrame = CFrame.new(position) * CFrame.Angles(0, -angle, math.rad(8)),
			Material = Enum.Material.Wood,
			Color = wood,
			Parent = folder,
		})
	end
	-- Tents and crates (simple blocks: cover to break line of sight).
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
			Position = CAMP_CENTER + spec[1],
			Material = Enum.Material.Fabric,
			Color = Color3.fromRGB(150, 128, 96),
			Parent = folder,
		})
	end
	local fire = part({
		Name = "Campfire",
		Size = Vector3.new(2, 1, 2),
		Position = CAMP_CENTER + Vector3.new(0, 0.5, 0),
		Material = Enum.Material.Neon,
		Color = Color3.fromRGB(255, 140, 60),
		CanCollide = false,
		CastShadow = false,
		Parent = folder,
	})
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 160, 80)
	light.Range = 22
	light.Brightness = 1.5
	light.Parent = fire

	local faceEast = -math.pi / 2 -- towards the island centre
	for _, offset in
		{
			Vector3.new(10, 3, 8),
			Vector3.new(-6, 3, 14),
			Vector3.new(-10, 3, -2),
			Vector3.new(6, 3, -6),
			Vector3.new(16, 3, 0),
		}
	do
		marker("Deckhand", CAMP_CENTER + offset, folder, faceEast)
	end
	marker("Duelist", CAMP_CENTER + Vector3.new(-2, 3, -18), folder, faceEast)
	marker("BosunBrute", CAMP_CENTER + Vector3.new(-18, 3, -6), folder, faceEast)
end

-- The Iron Captain's arena (north). BossService reads the two markers.
local ARENA_CENTER = Vector3.new(0, SEA_LEVEL + PLATEAU_HEIGHT, -80)
local ARENA_RADIUS = 34

local function buildArena(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "BossArena"
	folder.Parent = parent

	part({
		Name = "Floor",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1, ARENA_RADIUS * 2, ARENA_RADIUS * 2),
		CFrame = CFrame.new(ARENA_CENTER - Vector3.new(0, 0.5, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Material = Enum.Material.Cobblestone,
		Color = Color3.fromRGB(88, 86, 84),
		Parent = folder,
	})
	-- Ring of broken pillars, with the entrance gap facing the island (south).
	for i = 0, 17 do
		local angle = i / 18 * math.pi * 2
		local towardsSouth = math.abs(angle - math.pi / 2) < 0.4
		if not towardsSouth then
			local height = 7 + (i % 3) * 3
			part({
				Name = "Pillar",
				Size = Vector3.new(3, height, 3),
				Position = ARENA_CENTER + Vector3.new(
					math.cos(angle) * (ARENA_RADIUS + 2),
					height / 2 - 0.5,
					math.sin(angle) * (ARENA_RADIUS + 2)
				),
				Material = Enum.Material.Slate,
				Color = Color3.fromRGB(70, 72, 78),
				Parent = folder,
			})
		end
	end
	-- Rusted anchor centrepiece behind the captain's start point.
	part({
		Name = "Anchor",
		Size = Vector3.new(2, 14, 2),
		Position = ARENA_CENTER + Vector3.new(0, 6.5, -ARENA_RADIUS + 4),
		Material = Enum.Material.CorrodedMetal,
		Color = Color3.fromRGB(110, 70, 50),
		Parent = folder,
	})

	marker("BossArenaCenter", ARENA_CENTER + Vector3.new(0, 1, 0), folder)
	marker("IronCaptain", ARENA_CENTER + Vector3.new(0, 4, -ARENA_RADIUS + 12), folder, math.pi)
end

local function buildTerrain()
	local terrain = workspace.Terrain
	terrain.WaterColor = Color3.fromRGB(28, 110, 140)
	terrain.WaterTransparency = 0.55
	terrain.WaterWaveSize = 0.18
	terrain.WaterWaveSpeed = 9
	terrain.WaterReflectance = 0.6

	-- Ocean (kept modest for memory on mobile).
	terrain:FillBlock(CFrame.new(0, SEA_LEVEL - 14, 0), Vector3.new(1024, 28, 1024), Enum.Material.Water)
	-- Sea floor under the island shelf.
	terrain:FillBlock(CFrame.new(0, SEA_LEVEL - 30, 0), Vector3.new(1024, 4, 1024), Enum.Material.Sand)

	-- Island body: underwater shelf, then 1-stud terraces up to the grass plateau
	-- so the beach is walkable from the pier without jumping.
	terrain:FillCylinder(CFrame.new(0, SEA_LEVEL - 13, 0), 30, ISLAND_RADIUS, Enum.Material.Sand)
	local terraces = {
		{ radius = ISLAND_RADIUS - 6, top = SEA_LEVEL + 2, material = Enum.Material.Sand },
		{ radius = ISLAND_RADIUS - 14, top = SEA_LEVEL + 3, material = Enum.Material.Sand },
		{ radius = ISLAND_RADIUS - 22, top = SEA_LEVEL + 4, material = Enum.Material.Grass },
		{ radius = ISLAND_RADIUS - 30, top = SEA_LEVEL + PLATEAU_HEIGHT - 1, material = Enum.Material.Grass },
	}
	for _, terrace in terraces do
		local bottom = SEA_LEVEL - 2
		local height = terrace.top - bottom
		terrain:FillCylinder(CFrame.new(0, bottom + height / 2, 0), height, terrace.radius, terrace.material)
	end
	terrain:FillBall(Vector3.new(-70, SEA_LEVEL - 4, -60), 34, Enum.Material.Grass)
	terrain:FillBall(Vector3.new(80, SEA_LEVEL - 10, -75), 32, Enum.Material.LeafyGrass)
	terrain:FillBall(Vector3.new(-90, SEA_LEVEL - 14, 70), 30, Enum.Material.Rock)
end

local function buildHarbor(parent: Instance)
	local wood = Color3.fromRGB(118, 84, 56)
	local folder = Instance.new("Folder")
	folder.Name = "Harbor"
	folder.Parent = parent

	-- Pier running from the beach into the sea on the south side.
	part({
		Name = "Pier",
		Size = Vector3.new(14, 1, 50),
		Position = Vector3.new(0, SEA_LEVEL + 2.5, PIER_START + 25),
		Material = Enum.Material.WoodPlanks,
		Color = wood,
		Parent = folder,
	})
	for i = 0, 5 do
		for _, x in { -6.5, 6.5 } do
			part({
				Name = "Post",
				Size = Vector3.new(1.2, 10, 1.2),
				Position = Vector3.new(x, SEA_LEVEL - 2, PIER_START + 4 + i * 9),
				Material = Enum.Material.Wood,
				Color = wood:Lerp(Color3.new(0, 0, 0), 0.25),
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
	spawnLocation.Color = wood
	spawnLocation.Duration = 2
	spawnLocation.Neutral = true
	spawnLocation.TopSurface = Enum.SurfaceType.Smooth
	spawnLocation.Parent = folder
end

local function buildTrainingArea(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "TrainingArea"
	folder.Parent = parent

	local center = Vector3.new(0, SEA_LEVEL + PLATEAU_HEIGHT - 0.5, 40)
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
		Color = Color3.fromRGB(118, 84, 56),
		Parent = folder,
	})

	-- Torches around the ring (light sources, cheap point lights).
	for i = 0, 5 do
		local angle = i / 6 * math.pi * 2
		local position = center + Vector3.new(math.cos(angle) * 30, 3, math.sin(angle) * 30)
		local pole = part({
			Name = "Torch",
			Size = Vector3.new(0.6, 6, 0.6),
			Position = position,
			Material = Enum.Material.Wood,
			Color = Color3.fromRGB(80, 56, 36),
			Parent = folder,
		})
		local flame = part({
			Name = "Flame",
			Size = Vector3.new(0.9, 0.9, 0.9),
			Position = position + Vector3.new(0, 3.4, 0),
			Material = Enum.Material.Neon,
			Color = Color3.fromRGB(255, 170, 70),
			CanCollide = false,
			CanQuery = false,
			CastShadow = false,
			Parent = pole,
		})
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(255, 170, 90)
		light.Range = 14
		light.Brightness = 1.2
		light.Parent = flame
	end

	-- Dummy spawn markers: [group] = offsets from ring centre.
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

function MapService:BuildIsland()
	mapFolder = Instance.new("Folder")
	mapFolder.Name = "Map"

	buildTerrain()
	buildHarbor(mapFolder)
	buildTrainingArea(mapFolder)
	buildCamp(mapFolder)
	buildArena(mapFolder)

	mapFolder.Parent = workspace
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
	self:BuildIsland()
end

function MapService:Start() end

return MapService
