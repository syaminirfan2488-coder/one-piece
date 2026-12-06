--[[
	WeaponBuilder
	Builds weapons from primitives so the prototype needs no uploaded meshes.
	To use a real model, put it in ServerStorage.Assets.Weapons with the same
	name, a part named "Handle" and a part named "Blade" (with Attachments
	"TrailTop"/"TrailBottom"); the builder will clone it instead.

	All weapon parts are Massless, CanCollide/CanQuery/CanTouch = false so they
	never affect physics or hit detection.
]]

local ServerStorage = game:GetService("ServerStorage")

local WeaponBuilder = {}

type Spec = {
	HandleLength: number,
	BladeLength: number,
	BladeWidth: number,
	BladeColor: Color3,
	HiltColor: Color3,
	GuardColor: Color3,
}

-- stylua: ignore start
local SPECS: { [string]: Spec } = {
	Cutlass = {
		HandleLength = 1.1, BladeLength = 3.6, BladeWidth = 0.45,
		BladeColor = Color3.fromRGB(205, 212, 222),
		HiltColor = Color3.fromRGB(70, 45, 30),
		GuardColor = Color3.fromRGB(212, 168, 75),
	},
	IronCleaver = { -- reserved for the Iron Captain (Step 8)
		HandleLength = 1.8, BladeLength = 6.5, BladeWidth = 1.4,
		BladeColor = Color3.fromRGB(120, 124, 132),
		HiltColor = Color3.fromRGB(40, 32, 28),
		GuardColor = Color3.fromRGB(90, 90, 96),
	},
}
-- stylua: ignore end

local function makePart(name: string, size: Vector3, color: Color3, material: Enum.Material): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Color = color
	part.Material = material
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Massless = true
	part.CastShadow = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	return part
end

local function weld(a: BasePart, b: BasePart, c0: CFrame)
	local w = Instance.new("Weld")
	w.Part0 = a
	w.Part1 = b
	w.C0 = c0
	w.Parent = b
end

local function addTrail(blade: BasePart, length: number, color: Color3)
	local top = Instance.new("Attachment")
	top.Name = "TrailTop"
	top.Position = Vector3.new(0, length / 2, 0)
	top.Parent = blade
	local bottom = Instance.new("Attachment")
	bottom.Name = "TrailBottom"
	bottom.Position = Vector3.new(0, -length / 2 + 0.3, 0)
	bottom.Parent = blade

	local trail = Instance.new("Trail")
	trail.Name = "SwingTrail"
	trail.Attachment0 = top
	trail.Attachment1 = bottom
	trail.Lifetime = 0.16
	trail.MinLength = 0.05
	trail.FaceCamera = true
	trail.LightEmission = 0.8
	trail.Color = ColorSequence.new(color)
	trail.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.25),
		NumberSequenceKeypoint.new(1, 1),
	})
	trail.Enabled = false -- clients enable it only during swings
	trail.Parent = blade
end

local function build(name: string): Model
	local template = ServerStorage:FindFirstChild("Assets")
	template = template and template:FindFirstChild("Weapons")
	template = template and template:FindFirstChild(name)
	if template and template:IsA("Model") and template:FindFirstChild("Handle") then
		return template:Clone()
	end

	local spec = SPECS[name] or SPECS.Cutlass
	local model = Instance.new("Model")
	model.Name = name

	local handle =
		makePart("Handle", Vector3.new(0.28, spec.HandleLength, 0.28), spec.HiltColor, Enum.Material.Wood)
	handle.Parent = model

	local guard =
		makePart("Guard", Vector3.new(spec.BladeWidth + 0.5, 0.18, 0.5), spec.GuardColor, Enum.Material.Metal)
	weld(handle, guard, CFrame.new(0, spec.HandleLength / 2, 0))
	guard.Parent = model

	local blade = makePart(
		"Blade",
		Vector3.new(spec.BladeWidth, spec.BladeLength, 0.08),
		spec.BladeColor,
		Enum.Material.Metal
	)
	blade.Reflectance = 0.15
	weld(handle, blade, CFrame.new(0, spec.HandleLength / 2 + spec.BladeLength / 2 + 0.05, 0))
	blade.Parent = model
	addTrail(blade, spec.BladeLength, Color3.fromRGB(255, 240, 210))

	model.PrimaryPart = handle
	return model
end

-- Builds the weapon and welds it into the model's right hand.
function WeaponBuilder.Equip(character: Model, weaponName: string): Model?
	local existing = character:FindFirstChild("Weapon")
	if existing then
		existing:Destroy()
	end

	local hand = character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm")
	if not hand or not hand:IsA("BasePart") then
		warn(`[WeaponBuilder] {character.Name} has no right hand to hold a weapon`)
		return nil
	end

	local weapon = build(weaponName)
	weapon.Name = "Weapon"
	weapon:SetAttribute("WeaponId", weaponName)
	-- Scaled rigs (Bosun Brute, Iron Captain) hold a weapon scaled to match.
	local scale = character:GetScale()
	if scale ~= 1 then
		weapon:ScaleTo(scale)
	end

	local grip = hand:FindFirstChild("RightGripAttachment")
	local gripCFrame = if grip and grip:IsA("Attachment")
		then grip.CFrame
		else CFrame.new(0, -hand.Size.Y / 2, 0)
	-- Rotate so the blade points forward out of the fist.
	local handle = weapon:FindFirstChild("Handle") :: BasePart
	local joint = Instance.new("Weld")
	joint.Name = "WeaponGrip"
	joint.Part0 = hand
	joint.Part1 = handle
	joint.C0 = gripCFrame * CFrame.Angles(-math.pi / 2, 0, 0)
	joint.Parent = handle

	weapon.Parent = character
	return weapon
end

return WeaponBuilder
