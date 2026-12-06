--[[
	BossHUD/Kit
	Small building blocks shared by the boss HUD components: an Instance
	builder, strokes, gradients, serif fonts, ornaments (diamonds, corner
	brackets, separators) and a Fader that fades a whole subtree in and out
	while remembering every element's designed transparency.

	Everything is plain Frames/TextLabels/UIStrokes/UIGradients: no image
	assets are required, so the HUD works in a fresh place.
]]

local TweenService = game:GetService("TweenService")

local Style = require(game:GetService("ReplicatedStorage").Shared.Config.BossHUDConfig)

local Kit = {}

local C = Style.Colors

function Kit.create(className: string, props: { [string]: any }, children: { Instance }?): any
	local instance = Instance.new(className)
	for key, value in props do
		if key ~= "Parent" then
			(instance :: any)[key] = value
		end
	end
	for _, child in children or {} do
		child.Parent = instance
	end
	if props.Parent then
		instance.Parent = props.Parent
	end
	return instance
end
local create = Kit.create

function Kit.corner(radius: number?): UICorner
	return create("UICorner", { CornerRadius = UDim.new(0, radius or 4) })
end

function Kit.round(): UICorner
	return create("UICorner", { CornerRadius = UDim.new(1, 0) })
end

function Kit.stroke(color: Color3, thickness: number?, transparency: number?, contextual: boolean?): UIStroke
	return create("UIStroke", {
		Color = color,
		Thickness = thickness or 1,
		Transparency = transparency or 0,
		ApplyStrokeMode = if contextual then Enum.ApplyStrokeMode.Contextual else Enum.ApplyStrokeMode.Border,
		LineJoinMode = Enum.LineJoinMode.Miter,
	})
end

-- Colour gradient from a list of { t, Color3 }.
function Kit.gradient(stops: { { any } }, rotation: number?, transparency: NumberSequence?): UIGradient
	local keys = {}
	for _, stop in stops do
		table.insert(keys, ColorSequenceKeypoint.new(stop[1], stop[2]))
	end
	return create("UIGradient", {
		Color = ColorSequence.new(keys),
		Rotation = rotation or 0,
		Transparency = transparency or NumberSequence.new(0),
	})
end

-- Transparency ramp from a list of { t, transparency }.
function Kit.fade(stops: { { number } }): NumberSequence
	local keys = {}
	for _, stop in stops do
		table.insert(keys, NumberSequenceKeypoint.new(stop[1], stop[2]))
	end
	return NumberSequence.new(keys)
end

-- Metallic sheens used on ornaments.
function Kit.goldGradient(rotation: number?): UIGradient
	return Kit.gradient({ { 0, C.GoldBright }, { 0.45, C.Gold }, { 1, C.GoldDark } }, rotation or 90)
end

function Kit.silverGradient(rotation: number?): UIGradient
	return Kit.gradient(
		{ { 0, Color3.new(1, 1, 1) }, { 0.5, C.Silver }, { 1, C.SilverDark } },
		rotation or 90
	)
end

function Kit.steelGradient(rotation: number?): UIGradient
	return Kit.gradient({ { 0, C.Steel }, { 0.55, C.PanelLight }, { 1, C.SteelDark } }, rotation or 90)
end

function Kit.label(props: { [string]: any }, children: { Instance }?): TextLabel
	props.BackgroundTransparency = 1
	props.TextColor3 = props.TextColor3 or C.Text
	props.Font = props.Font or Style.Fonts.Label
	props.TextXAlignment = props.TextXAlignment or Enum.TextXAlignment.Left
	props.TextYAlignment = props.TextYAlignment or Enum.TextYAlignment.Center
	return create("TextLabel", props, children)
end

-- Applies a weight/style to a legacy font's family (e.g. bold Bodoni).
-- Falls back silently to the plain font if the family lacks that face.
function Kit.face(label: TextLabel, font: Enum.Font, weight: Enum.FontWeight?, style: Enum.FontStyle?)
	label.Font = font
	pcall(function()
		label.FontFace =
			Font.new(label.FontFace.Family, weight or Enum.FontWeight.Regular, style or Enum.FontStyle.Normal)
	end)
end

-- A square turned 45 degrees: the basic ornament.
function Kit.diamond(props: { [string]: any }, fill: Color3?, edge: Color3?): Frame
	local size = props.Size or 8
	props.Size = UDim2.fromOffset(size, size)
	props.Rotation = 45
	props.AnchorPoint = props.AnchorPoint or Vector2.new(0.5, 0.5)
	props.BackgroundColor3 = fill or C.Gold
	props.BorderSizePixel = 0
	local frame = create("Frame", props, {
		Kit.stroke(edge or C.GoldDark, 1, 0),
		Kit.gradient({ { 0, Color3.new(1, 1, 1) }, { 1, Color3.fromRGB(170, 150, 120) } }, 45),
	})
	return frame
end

-- Gold L-shaped brackets on the four corners of `parent`.
function Kit.cornerBrackets(
	parent: GuiObject,
	length: number,
	thickness: number,
	inset: number,
	color: Color3?
)
	local holder = create("Frame", {
		Name = "CornerBrackets",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 6,
		Parent = parent,
	})
	for _, corner in { { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } } do
		local ax, ay = corner[1], corner[2]
		local px = if ax == 0 then -inset else inset
		local py = if ay == 0 then -inset else inset
		for _, horizontal in { true, false } do
			create("Frame", {
				Name = "Bracket",
				AnchorPoint = Vector2.new(ax, ay),
				Position = UDim2.new(ax, px, ay, py),
				Size = if horizontal
					then UDim2.fromOffset(length, thickness)
					else UDim2.fromOffset(thickness, length),
				BackgroundColor3 = color or C.Gold,
				BorderSizePixel = 0,
				ZIndex = 6,
				Parent = holder,
			}, { Kit.goldGradient(if horizontal then 90 else 0) })
		end
	end
	return holder
end

-- Horizontal separator: two gold lines fading outward from a centre diamond.
-- Returns the holder; its "Left"/"Right" lines can be animated by Size.
function Kit.separator(parent: Instance, name: string): Frame
	local holder = create("Frame", {
		Name = name,
		BackgroundTransparency = 1,
		Parent = parent,
	})
	for _, side in { "Left", "Right" } do
		local left = side == "Left"
		create("Frame", {
			Name = side,
			AnchorPoint = Vector2.new(if left then 1 else 0, 0.5),
			Position = UDim2.new(0.5, if left then -8 else 8, 0.5, 0),
			Size = UDim2.new(0.5, -8, 0, 2),
			BackgroundColor3 = C.Gold,
			BorderSizePixel = 0,
			Parent = holder,
		}, {
			Kit.gradient(
				{ { 0, C.GoldBright }, { 1, C.Gold } },
				if left then 180 else 0,
				Kit.fade({ { 0, 0 }, { 0.7, 0.35 }, { 1, 1 } })
			),
		})
		Kit.diamond({
			Name = side .. "Dot",
			Size = 4,
			Position = UDim2.new(if left then 0.18 else 0.82, 0, 0.5, 0),
			Parent = holder,
		}, C.GoldBright)
	end
	Kit.diamond(
		{ Name = "Centre", Size = 7, Position = UDim2.fromScale(0.5, 0.5), Parent = holder },
		C.GoldBright
	)
	return holder
end

function Kit.tween(instance: Instance, info: TweenInfo, goal: { [string]: any }): Tween
	local tween = TweenService:Create(instance, info, goal)
	tween:Play()
	return tween
end

function Kit.info(
	time: number,
	style: Enum.EasingStyle?,
	direction: Enum.EasingDirection?,
	delay: number?
): TweenInfo
	return TweenInfo.new(
		time,
		style or Enum.EasingStyle.Quad,
		direction or Enum.EasingDirection.Out,
		0,
		false,
		delay or 0
	)
end

--[[
	Fader: fades every element under a root. Capture() records each element's
	designed transparency the first time it sees it (call it again after
	adding elements); Set(alpha) moves everything towards invisible (alpha 1)
	or back to the design (alpha 0). Elements with the attribute NoFade (and
	their descendants) are left alone: they animate themselves.
]]
local FADE_PROPS: { [string]: { string } } = {
	Frame = { "BackgroundTransparency" },
	TextLabel = { "BackgroundTransparency", "TextTransparency", "TextStrokeTransparency" },
	TextButton = { "BackgroundTransparency", "TextTransparency" },
	ImageLabel = { "BackgroundTransparency", "ImageTransparency" },
	ViewportFrame = { "BackgroundTransparency", "ImageTransparency" },
	UIStroke = { "Transparency" },
}

export type Fader = {
	root: Instance,
	original: { [Instance]: { [string]: number } },
	Capture: (self: Fader) -> (),
	Set: (self: Fader, alpha: number, info: TweenInfo?) -> (),
}

local Fader = {}
Fader.__index = Fader

function Kit.fader(root: Instance): Fader
	local self = setmetatable({
		root = root,
		original = setmetatable({}, { __mode = "k" }),
	}, Fader)
	return (self :: any) :: Fader
end

local function skipped(instance: Instance, root: Instance): boolean
	local node: Instance? = instance
	while node and node ~= root do
		if node:GetAttribute("NoFade") then
			return true
		end
		node = node.Parent
	end
	return false
end

function Fader.Capture(self: Fader)
	for _, instance in self.root:GetDescendants() do
		local props = FADE_PROPS[instance.ClassName]
		if props and not self.original[instance] and not skipped(instance, self.root) then
			local values = {}
			for _, prop in props do
				values[prop] = (instance :: any)[prop]
			end
			self.original[instance] = values
		end
	end
end

function Fader.Set(self: Fader, alpha: number, info: TweenInfo?)
	for instance, values in self.original do
		if not instance:IsDescendantOf(self.root) then
			continue
		end
		local goal = {}
		for prop, value in values do
			goal[prop] = value + (1 - value) * alpha
		end
		if info then
			TweenService:Create(instance, info, goal):Play()
		else
			for prop, value in goal do
				(instance :: any)[prop] = value
			end
		end
	end
end

return Kit
