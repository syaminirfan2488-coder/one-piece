--[[
	Telegraph
	Ground markers that warn where a shaped attack will land and when.

	Each marker is a flat neon part tagged "Telegraph" with attributes:
	  LandsAt  server time the attack lands (clients animate the fill-in)
	  Shape    "Circle" | "Lane"
	Clients (EncounterController) pulse the outline and grow an inner fill so
	that the fill reaches the edge exactly when damage happens.

	Markers are removed when the attack lands, or immediately if the owner's
	attack is cancelled (stagger, death), so a marker on the ground always
	means a real incoming hit.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ModelUtil = require(ReplicatedStorage.Shared.Utilities.ModelUtil)

local Telegraph = {}

export type Shape = {
	kind: "Circle" | "Lane",
	position: Vector3, -- Circle: centre. Lane: start point
	radius: number?, -- Circle
	direction: Vector3?, -- Lane (flat unit vector)
	length: number?, -- Lane
	width: number?, -- Lane
	delay: number?, -- seconds after the attack starts before this shape's windup begins
}

local TAG = "Telegraph"
local COLOR = Color3.fromRGB(255, 70, 50)

type Active = { part: BasePart, isLive: () -> boolean, removeAt: number }
local active: { Active } = {}
local folder: Folder? = nil
local heartbeat: RBXScriptConnection? = nil

local function getFolder(): Folder
	if folder and folder.Parent then
		return folder
	end
	local existing = workspace:FindFirstChild("Telegraphs")
	if existing and existing:IsA("Folder") then
		folder = existing
	else
		local created = Instance.new("Folder")
		created.Name = "Telegraphs"
		created.Parent = workspace
		folder = created
	end
	return folder :: Folder
end

local function groundY(position: Vector3, ignore: { Instance }): number
	-- Ignore every fighter, not just the attacker: Anchorfall aims circles
	-- straight at players, and hitting their head would float the marker.
	local exclude = table.clone(ignore)
	for _, model in CollectionService:GetTagged(ModelUtil.COMBATANT_TAG) do
		table.insert(exclude, model)
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = exclude
	params.IgnoreWater = false
	local result = workspace:Raycast(position + Vector3.new(0, 6, 0), Vector3.new(0, -40, 0), params)
	return if result then result.Position.Y else position.Y - 3
end

-- Lane hit volume shared with CombatService so marker and hitbox always match.
function Telegraph.LaneCFrame(shape: Shape): CFrame
	local direction = shape.direction or Vector3.new(0, 0, -1)
	local origin = shape.position
	return CFrame.lookAt(origin, origin + direction) * CFrame.new(0, 0, -(shape.length or 0) / 2)
end

local function stepActive()
	local now = os.clock()
	for index = #active, 1, -1 do
		local entry = active[index]
		if now >= entry.removeAt or not entry.isLive() or not entry.part.Parent then
			entry.part:Destroy()
			table.remove(active, index)
		end
	end
	if #active == 0 and heartbeat then
		heartbeat:Disconnect()
		heartbeat = nil
	end
end

-- Shows a marker for `windup` seconds. isLive() returning false removes it early.
function Telegraph.Show(
	shape: Shape,
	windup: number,
	landsAt: number,
	isLive: () -> boolean,
	ignore: { Instance }
)
	local part = Instance.new("Part")
	part.Name = `Telegraph{shape.kind}`
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.Color = COLOR
	part.Transparency = 0.55

	local y = groundY(shape.position, ignore) + 0.08
	if shape.kind == "Circle" then
		local diameter = (shape.radius or 1) * 2
		part.Shape = Enum.PartType.Cylinder
		part.Size = Vector3.new(0.2, diameter, diameter)
		part.CFrame = CFrame.new(shape.position.X, y, shape.position.Z) * CFrame.Angles(0, 0, math.rad(90))
	else
		local cframe = Telegraph.LaneCFrame(shape)
		part.Size = Vector3.new(shape.width or 1, 0.2, shape.length or 1)
		part.CFrame = cframe - Vector3.new(0, cframe.Position.Y - y, 0)
	end

	part:SetAttribute("LandsAt", landsAt)
	part:SetAttribute("Shape", shape.kind)
	CollectionService:AddTag(part, TAG)
	part.Parent = getFolder()

	table.insert(active, { part = part, isLive = isLive, removeAt = os.clock() + windup + 0.05 })
	if not heartbeat then
		heartbeat = RunService.Heartbeat:Connect(stepActive)
	end
end

return Telegraph
