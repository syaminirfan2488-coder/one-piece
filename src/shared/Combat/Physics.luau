--[[
	Physics
	Short, controlled velocity bursts (lunges, dodges, knockback). A temporary
	LinearVelocity in Plane mode drives horizontal motion so Humanoid friction
	cannot eat it, while gravity still acts vertically.

	Whoever owns the assembly must call this: the server for NPCs, the local
	client for its own character (the server sends a Knockback message).
]]

local Debris = game:GetService("Debris")

local Physics = {}

local BURST_NAME = "CombatBurst"

function Physics.Burst(root: BasePart, velocity: Vector3, duration: number)
	local attachment = root:FindFirstChild("RootAttachment") or root:FindFirstChildOfClass("Attachment")
	if not attachment then
		attachment = Instance.new("Attachment")
		attachment.Name = "RootAttachment"
		attachment.Parent = root
	end

	-- Only one burst at a time per root; the newest wins.
	local existing = root:FindFirstChild(BURST_NAME)
	if existing then
		existing:Destroy()
	end

	local horizontal = Vector3.new(velocity.X, 0, velocity.Z)
	if horizontal.Magnitude > 0.01 then
		local mover = Instance.new("LinearVelocity")
		mover.Name = BURST_NAME
		mover.Attachment0 = attachment :: Attachment
		mover.RelativeTo = Enum.ActuatorRelativeTo.World
		mover.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
		mover.PrimaryTangentAxis = Vector3.xAxis
		mover.SecondaryTangentAxis = Vector3.zAxis
		mover.PlaneVelocity = Vector2.new(horizontal.X, horizontal.Z)
		mover.MaxForce = math.max(root.AssemblyMass, 1) * 4000
		mover.Parent = root
		Debris:AddItem(mover, duration)
	end

	if math.abs(velocity.Y) > 0.01 then
		local current = root.AssemblyLinearVelocity
		root.AssemblyLinearVelocity = Vector3.new(current.X, velocity.Y, current.Z)
	end
end

function Physics.Stop(root: BasePart)
	local existing = root:FindFirstChild(BURST_NAME)
	if existing then
		existing:Destroy()
	end
end

return Physics
