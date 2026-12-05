--[[
	Hitbox
	Server-side spatial queries. Returns each combatant model at most once.
	Weapons and VFX must have CanQuery = false so they are never returned.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatConfig = require(ReplicatedStorage.Shared.Config.CombatConfig)
local ModelUtil = require(ReplicatedStorage.Shared.Utilities.ModelUtil)

local Hitbox = {}

local function debugDraw(cframe: CFrame, size: Vector3)
	local part = Instance.new("Part")
	part.Name = "HitboxDebug"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Transparency = 0.7
	part.Color = Color3.fromRGB(255, 60, 60)
	part.Material = Enum.Material.ForceField
	part.Size = size
	part.CFrame = cframe
	part.Parent = workspace
	task.delay(0.15, part.Destroy, part)
end

function Hitbox.QueryBox(cframe: CFrame, size: Vector3, exclude: { Instance }): { Model }
	if CombatConfig.Debug.ShowHitboxes then
		debugDraw(cframe, size)
	end

	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = exclude
	params.RespectCanCollide = false

	local results: { Model } = {}
	local seen: { [Model]: boolean } = {}
	for _, part in workspace:GetPartBoundsInBox(cframe, size, params) do
		local model = ModelUtil.combatantFromPart(part)
		if model and not seen[model] and ModelUtil.isAlive(model) then
			seen[model] = true
			table.insert(results, model)
		end
	end
	return results
end

function Hitbox.QueryRadius(position: Vector3, radius: number, exclude: { Instance }): { Model }
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = exclude

	local results: { Model } = {}
	local seen: { [Model]: boolean } = {}
	for _, part in workspace:GetPartBoundsInRadius(position, radius, params) do
		local model = ModelUtil.combatantFromPart(part)
		if model and not seen[model] and ModelUtil.isAlive(model) then
			seen[model] = true
			table.insert(results, model)
		end
	end
	return results
end

-- True if the model is standing on something (server-side check; never trusts the client).
function Hitbox.IsGrounded(model: Model): boolean
	local root = ModelUtil.getRoot(model)
	local humanoid = ModelUtil.getHumanoid(model)
	if not root or not humanoid then
		return true
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { model }
	local reach = root.Size.Y / 2 + humanoid.HipHeight + 1.5
	return workspace:Raycast(root.Position, Vector3.new(0, -reach, 0), params) ~= nil
end

return Hitbox
