--[[
	AIUtil
	Small helpers shared by every brain: target search, facing, movement and
	the engagement limiter that stops a crowd of enemies attacking one player
	at the same time (at most MaxAttackers each; the rest circle and wait).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ModelUtil = require(ReplicatedStorage.Shared.Utilities.ModelUtil)

local CombatState = require(script.Parent.Parent.Combat.CombatState)

local AIUtil = {}

-- Nearest living player character within maxDistance of position.
-- `filter` (optional) can reject candidates, e.g. players outside a leash.
function AIUtil.nearestPlayer(
	position: Vector3,
	maxDistance: number,
	filter: ((CombatState.State) -> boolean)?
): CombatState.State?
	local best, bestDistance = nil, maxDistance
	for _, state in CombatState.All() do
		if state.isPlayer and CombatState.IsAlive(state) and (not filter or filter(state)) then
			local distance = (state.root.Position - position).Magnitude
			if distance < bestDistance then
				best, bestDistance = state, distance
			end
		end
	end
	return best
end

--[[
	True when nothing solid stands between the two models (eye height to eye
	height). Enemies use it before noticing a player, so they never aggro
	through walls, rocks or buildings. Non-collidable parts (foliage, VFX,
	hitbox helpers) do not block sight.
]]
AIUtil.EyeHeight = 1.5
function AIUtil.hasLineOfSight(from: CombatState.State, to: CombatState.State): boolean
	local origin = from.root.Position + Vector3.new(0, AIUtil.EyeHeight, 0)
	local target = to.root.Position + Vector3.new(0, AIUtil.EyeHeight, 0)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { from.model, to.model }
	params.RespectCanCollide = true
	params.IgnoreWater = true
	local hit = workspace:Raycast(origin, target - origin, params)
	if not hit then
		return true
	end
	-- Another combatant (e.g. a second enemy) is not a wall.
	return ModelUtil.combatantFromPart(hit.Instance) ~= nil
end

function AIUtil.face(state: CombatState.State, target: Vector3)
	local root = state.root
	local flat = Vector3.new(target.X, root.Position.Y, target.Z)
	if (flat - root.Position).Magnitude > 0.1 then
		root.CFrame = CFrame.lookAt(root.Position, flat)
	end
end

-- Horizontal distance in studs. (This used to return ModelUtil.flat(a - b).Magnitude:
-- flat() normalises, so every AI distance came out as 0 or 1 and enemies
-- believed they were always in attack range, never chased, and the boss arena
-- treated every player on the island as "inside".)
function AIUtil.flatDistance(a: Vector3, b: Vector3): number
	return ModelUtil.flatDistance(a, b)
end

function AIUtil.directionTo(from: Vector3, to: Vector3): Vector3
	local flat = ModelUtil.flat(to - from)
	return if flat.Magnitude > 0.01 then flat.Unit else Vector3.new(0, 0, -1)
end

function AIUtil.moveTo(state: CombatState.State, position: Vector3, speed: number)
	state.humanoid.WalkSpeed = speed
	state.humanoid:MoveTo(position)
end

function AIUtil.stop(state: CombatState.State)
	state.humanoid:Move(Vector3.zero)
	state.humanoid:MoveTo(state.root.Position)
end

-- Engagement tokens --------------------------------------------------------

local engaged: { [Model]: { [Model]: boolean } } = setmetatable({}, { __mode = "k" }) :: any

local function count(set: { [Model]: boolean }): number
	local n = 0
	for enemyModel in set do
		if enemyModel.Parent then
			n += 1
		else
			set[enemyModel] = nil
		end
	end
	return n
end

-- True if this enemy may attack the target now (takes a slot if one is free).
function AIUtil.engage(enemyModel: Model, targetModel: Model, maxAttackers: number): boolean
	local set = engaged[targetModel]
	if not set then
		set = {}
		engaged[targetModel] = set
	end
	if set[enemyModel] then
		return true
	end
	if count(set) >= maxAttackers then
		return false
	end
	set[enemyModel] = true
	return true
end

function AIUtil.disengage(enemyModel: Model, targetModel: Model?)
	if targetModel then
		local set = engaged[targetModel]
		if set then
			set[enemyModel] = nil
		end
		return
	end
	for _, set in engaged do
		set[enemyModel] = nil
	end
end

return AIUtil
