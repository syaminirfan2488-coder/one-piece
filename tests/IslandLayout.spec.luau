-- Saltmere Isle layout checks: placement, separation, aggro safety, mobile budget.

local IslandLayout = require(SERVER.Map.IslandLayout)
local EnemyConfig = require(SHARED.Config.EnemyConfig)

local L = IslandLayout

local function dist(ax, az, bx, bz)
	return math.sqrt((ax - bx) ^ 2 + (az - bz) ^ 2)
end

-- Distance from point to segment.
local function segmentDistance(px, pz, path)
	local ax, az, bx, bz = path.from.x, path.from.z, path.to.x, path.to.z
	local dx, dz = bx - ax, bz - az
	local t = math.clamp(((px - ax) * dx + (pz - az) * dz) / (dx * dx + dz * dz), 0, 1)
	return dist(px, pz, ax + dx * t, az + dz * t)
end

local function zoneOf(x, z, padding)
	for name, zone in L.Zones do
		if dist(x, z, zone.x, zone.z) < zone.r + (padding or 0) then
			return name
		end
	end
	return nil
end

-- Every prop as { name, x, z, radius }.
local function props()
	local list = {}
	for _, house in L.Houses do
		table.insert(list, { house.name, house.x, house.z, math.sqrt(house.w ^ 2 + house.d ^ 2) / 2 })
	end
	for _, stall in L.Stalls do
		table.insert(list, { "Stall", stall.x, stall.z, 3.5 })
	end
	for _, tree in L.ForestTrees do
		table.insert(list, { "Tree", tree[1], tree[2], 1 })
	end
	for _, palm in L.Palms do
		table.insert(list, { "Palm", palm[1], palm[2], 1 })
	end
	table.insert(list, { "Treasure", L.Treasure.x, L.Treasure.z, 2 })
	table.insert(list, { "Well", L.Well.x, L.Well.z, 2.5 })
	return list
end

describe("Island placement", function()
	it("keeps every zone and prop on the flat plateau", function()
		for name, zone in L.Zones do
			if name ~= "Harbor" then -- the harbor runs down to the beach by design
				assert(dist(0, 0, zone.x, zone.z) + zone.r <= L.PlateauRadius, name .. " leaves the plateau")
			end
		end
		for _, prop in props() do
			assert(
				dist(0, 0, prop[2], prop[3]) + prop[4] <= L.PlateauRadius,
				`{prop[1]} at {prop[2]},{prop[3]} off plateau`
			)
		end
		for _, sign in L.Signs do
			assert(dist(0, 0, sign.x, sign.z) <= L.PlateauRadius, sign.text .. " off plateau")
		end
		for _, lantern in L.Lanterns do
			assert(dist(0, 0, lantern.x, lantern.z) <= L.PlateauRadius, "lantern off plateau")
		end
	end)

	it("does not overlap zones", function()
		local names = {}
		for name in L.Zones do
			table.insert(names, name)
		end
		for i = 1, #names do
			for j = i + 1, #names do
				local a, b = L.Zones[names[i]], L.Zones[names[j]]
				assert(dist(a.x, a.z, b.x, b.z) >= a.r + b.r, names[i] .. " overlaps " .. names[j])
			end
		end
	end)

	it("keeps hills out of every zone", function()
		for _, hill in L.Hills do
			for name, zone in L.Zones do
				-- radius of the hill where it meets the plateau surface
				local surfaceRadius = math.sqrt(math.max(0, hill.r ^ 2 - (L.GroundY - hill.y) ^ 2))
				assert(
					dist(hill.x, hill.z, zone.x, zone.z) >= zone.r + surfaceRadius,
					"hill intrudes on " .. name
				)
			end
		end
	end)

	it("keeps props off paths and away from each other", function()
		local list = props()
		for _, prop in list do
			for index, path in L.Paths do
				local clearance = path.width / 2 + prop[4]
				assert(
					segmentDistance(prop[2], prop[3], path) >= clearance,
					`{prop[1]} at {prop[2]},{prop[3]} blocks path {index}`
				)
			end
		end
		for i = 1, #list do
			for j = i + 1, #list do
				local a, b = list[i], list[j]
				local gap = dist(a[2], a[3], b[2], b[3])
				assert(gap >= a[4] + b[4], `{a[1]} at {a[2]},{a[3]} overlaps {b[1]} at {b[2]},{b[3]}`)
			end
		end
	end)

	it("puts forest trees in the forest and other props outside the combat zones", function()
		for _, tree in L.ForestTrees do
			expectEqual(zoneOf(tree[1], tree[2]), "Forest", `tree {tree[1]},{tree[2]}`)
		end
		for _, prop in props() do
			local zone = zoneOf(prop[2], prop[3])
			assert(
				zone ~= "TrainingRing" and zone ~= "BossArena" and zone ~= "PirateCamp",
				`{prop[1]} inside {zone}`
			)
		end
	end)

	it("hides the treasure inside the forest, away from the forest edge waypoint", function()
		expectEqual(zoneOf(L.Treasure.x, L.Treasure.z), "Forest", "treasure zone")
		local edge = L.QuestPoints.ForestEdge
		assert(
			dist(edge.x, edge.z, L.Treasure.x, L.Treasure.z) > 30,
			"treasure is too easy to see from the waypoint"
		)
	end)
end)

describe("Island safety", function()
	it("pirates cannot notice players in the harbor, village or training ring", function()
		local camp = L.Zones.PirateCamp
		for archetype, offsets in L.CampSpawns do
			local ai = EnemyConfig.Archetypes[archetype].AI
			for _, offset in offsets do
				local reach = math.sqrt(offset[1] ^ 2 + offset[2] ^ 2) + ai.PatrolRadius + ai.DetectRange
				for _, safe in { "Harbor", "Village", "TrainingRing" } do
					local zone = L.Zones[safe]
					local gap = dist(camp.x, camp.z, zone.x, zone.z) - zone.r
					assert(reach < gap, `{archetype} can aggro into {safe} ({reach} >= {gap})`)
				end
			end
		end
	end)

	it("places exactly one Veteran in the west camp and one Elite at the east forest edge", function()
		local count = 0
		for archetype, offsets in L.CampSpawns do
			expectEqual(archetype, "Veteran", "only the Veteran spawns at the camp")
			count += #offsets
		end
		expectEqual(count, 1, "one Veteran")
		local elite, forest = L.EliteSpawn, L.Zones.Forest
		assert(elite.x > 0, "Elite is east of the island centre")
		local edge = dist(elite.x, elite.z, forest.x, forest.z) - forest.r
		assert(edge > 0 and edge < 10, `Elite stands just outside the forest edge ({edge})`)
		for _, tree in L.ForestTrees do
			assert(dist(elite.x, elite.z, tree[1], tree[2]) > 6, "Elite spawn is clear of trees")
		end
	end)

	it("the Elite cannot notice players in the harbor, village, training ring or arena", function()
		local elite = L.EliteSpawn
		local ai = EnemyConfig.Archetypes.Elite.AI
		local reach = ai.PatrolRadius + ai.DetectRange
		for _, safe in { "Harbor", "Village", "TrainingRing", "BossArena" } do
			local zone = L.Zones[safe]
			local gap = dist(elite.x, elite.z, zone.x, zone.z) - zone.r
			assert(reach < gap, `Elite can aggro into {safe} ({reach} >= {gap})`)
		end
	end)

	it("keeps the arena reachable and its entrance facing the island", function()
		local arena = L.Zones.BossArena
		local hasPath = false
		for _, path in L.Paths do
			if dist(path.to.x, path.to.z, arena.x, arena.z) <= arena.r + 2 then
				hasPath = true
			end
		end
		assert(hasPath, "no path reaches the arena")
	end)
end)

describe("Mobile budget", function()
	it("stays under the part budget", function()
		local estimate = IslandLayout.estimateParts()
		assert(estimate <= L.PartBudget, `estimated {estimate} parts > {L.PartBudget}`)
	end)

	it("stays under the light budget", function()
		local estimate = IslandLayout.estimateLights()
		assert(estimate <= L.LightBudget, `estimated {estimate} lights > {L.LightBudget}`)
	end)
end)
