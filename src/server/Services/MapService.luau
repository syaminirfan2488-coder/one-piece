--[[
	MapService
	Builds the playable space at server start when no hand-built map exists.

	STEP 2 SCOPE: a compact island core (beach, grass plateau, harbor spawn
	and a training ring) so combat can be tested. The full starter island
	(village, forest, enemy camp, boss arena, treasure) is Step 9 and will
	extend BuildIsland().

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

local function marker(group: string, position: Vector3, parent: Instance)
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
	CollectionService:AddTag(p, "SpawnMarker:" .. group)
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
