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

function AIUtil.face(state: CombatState.State, target: Vector3)
	local root = state.root
	local flat = Vector3.new(target.X, root.Position.Y, target.Z)
	if (flat - root.Position).Magnitude > 0.1 then
		root.CFrame = CFrame.lookAt(root.Position, flat)
	end
end

function AIUtil.flatDistance(a: Vector3, b: Vector3): number
	return ModelUtil.flat(a - b).Magnitude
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
