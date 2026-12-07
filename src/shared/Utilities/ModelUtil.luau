--[[
	ModelUtil
	Helpers for finding combatants and their key parts.
]]

local CollectionService = game:GetService("CollectionService")

local ModelUtil = {}

ModelUtil.COMBATANT_TAG = "Combatant"

function ModelUtil.getHumanoid(model: Instance?): Humanoid?
	if not model then
		return nil
	end
	return model:FindFirstChildOfClass("Humanoid")
end

function ModelUtil.getRoot(model: Instance?): BasePart?
	if not model then
		return nil
	end
	local root = model:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root
	end
	return nil
end

function ModelUtil.isAlive(model: Instance?): boolean
	local humanoid = ModelUtil.getHumanoid(model)
	return humanoid ~= nil and humanoid.Health > 0 and humanoid:GetState() ~= Enum.HumanoidStateType.Dead
end

-- Walks up from any part (limb, accessory handle, weapon) to the tagged combatant model.
function ModelUtil.combatantFromPart(part: Instance): Model?
	local current = part.Parent
	while current and current ~= workspace do
		if current:IsA("Model") and CollectionService:HasTag(current, ModelUtil.COMBATANT_TAG) then
			return current
		end
		current = current.Parent
	end
	return nil
end

-- Horizontal UNIT direction of `vector` (Y dropped, then normalised), or zero.
-- This is a direction, not a distance: use flatDistance for distances.
function ModelUtil.flat(vector: Vector3): Vector3
	local flat = Vector3.new(vector.X, 0, vector.Z)
	if flat.Magnitude < 1e-4 then
		return Vector3.zero
	end
	return flat.Unit
end

-- Horizontal (X/Z) distance between two points, ignoring height.
function ModelUtil.flatDistance(a: Vector3, b: Vector3): number
	local dx, dz = a.X - b.X, a.Z - b.Z
	return math.sqrt(dx * dx + dz * dz)
end

function ModelUtil.isFiniteVector(value: any): boolean
	if typeof(value) ~= "Vector3" then
		return false
	end
	for _, component in { value.X, value.Y, value.Z } do
		if component ~= component or component == math.huge or component == -math.huge then
			return false
		end
	end
	return true
end

return ModelUtil
