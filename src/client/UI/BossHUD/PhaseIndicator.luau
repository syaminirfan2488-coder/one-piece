--[[
	BossHUD/PhaseIndicator
	BossPhase
	  PhaseBar        ornamented track
	    PhaseSegments one segment per phase (any count), widths follow each
	                  phase's real share of health; cleared / current /
	                  upcoming states; "PHASE II" labels where they fit
	  CurrentPhase    large central medallion with the phase number;
	                  burst + number roll on a phase change
	  ThreatLevel     "THREAT" + pips + name (Low ... Extreme)
]]

local Kit = require(script.Parent.Kit)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Style = require(ReplicatedStorage.Shared.Config.BossHUDConfig)
local BossHUDModel = require(ReplicatedStorage.Shared.UI.BossHUDModel)

local C = Style.Colors
local create = Kit.create

local THREAT_COLORS = {
	Color3.fromRGB(170, 200, 220),
	Color3.fromRGB(200, 210, 150),
	Color3.fromRGB(255, 200, 100),
	Color3.fromRGB(255, 130, 60),
	Color3.fromRGB(240, 50, 50),
}

local PhaseIndicator = {}
PhaseIndicator.__index = PhaseIndicator

type SegmentWidgets = {
	frame: Frame,
	fill: Frame,
	label: TextLabel,
	stroke: UIStroke,
	from: number,
	to: number,
}

export type PhaseIndicator = typeof(setmetatable(
	{} :: {
		Root: Frame,
		bar: Frame,
		segmentsHolder: Frame,
		medallion: Frame,
		medallionScale: UIScale,
		number: TextLabel,
		numberOut: TextLabel,
		burst: UIStroke,
		threat: Frame,
		threatLabel: TextLabel,
		threatName: TextLabel,
		pips: { Frame },
		segments: { SegmentWidgets },
		segmentData: { BossHUDModel.Segment },
		phase: number,
		threatLevel: number,
		variant: any,
		width: number,
	},
	PhaseIndicator
))

function PhaseIndicator.new(parent: Instance): PhaseIndicator
	local root = create("Frame", { Name = "BossPhase", BackgroundTransparency = 1, Parent = parent })

	local bar = create("Frame", {
		Name = "PhaseBar",
		AnchorPoint = Vector2.new(0, 0.5),
		BackgroundColor3 = C.SteelDark,
		BorderSizePixel = 0,
		Parent = root,
	}, { Kit.corner(2), Kit.steelGradient() })
	local barStroke = Kit.stroke(C.Gold, 1, 0.1)
	barStroke.Parent = bar
	Kit.goldGradient().Parent = barStroke
	for _, side in { 0, 1 } do
		Kit.diamond({
			Name = "End",
			Size = 7,
			Position = UDim2.fromScale(side, 0.5),
			ZIndex = 4,
			Parent = bar,
		}, C.Silver, C.SilverDark)
	end
	local segmentsHolder = create("Frame", {
		Name = "PhaseSegments",
		Position = UDim2.fromOffset(2, 2),
		Size = UDim2.new(1, -4, 1, -4),
		BackgroundTransparency = 1,
		ZIndex = 2,
		Parent = bar,
	})

	-- Medallion ----------------------------------------------------------------
	local medallion = create("Frame", {
		Name = "CurrentPhase",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = C.Panel,
		BorderSizePixel = 0,
		ZIndex = 6,
		Parent = root,
	}, {
		Kit.round(),
		Kit.gradient({ { 0, C.PanelLight }, { 1, Color3.new(0, 0, 0) } }, 90),
	})
	local medallionScale = create("UIScale", { Parent = medallion })
	local ring = Kit.stroke(C.Gold, 2.5, 0)
	ring.Parent = medallion
	Kit.goldGradient(45).Parent = ring
	create("Frame", {
		Name = "InnerRing",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -7, 1, -7),
		BackgroundTransparency = 1,
		ZIndex = 6,
		Parent = medallion,
	}, { Kit.round(), Kit.stroke(C.Silver, 1, 0.35) })
	for _, side in { 0, 1 } do
		Kit.diamond({
			Name = "Wing",
			Size = 9,
			Position = UDim2.new(side, if side == 0 then -4 else 4, 0.5, 0),
			ZIndex = 5,
			Parent = medallion,
		}, C.Gold)
	end
	local burstHolder = create("Frame", {
		Name = "Burst",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 5,
		Parent = medallion,
	}, { Kit.round() })
	burstHolder:SetAttribute("NoFade", true)
	local burst = Kit.stroke(C.GoldBright, 3, 1)
	burst.Parent = burstHolder

	local function numberLabel(name: string): TextLabel
		local text = Kit.label({
			Name = name,
			Size = UDim2.fromScale(1, 1),
			Text = "1",
			TextScaled = true,
			TextColor3 = C.GoldBright,
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 7,
			Parent = medallion,
		}, { Kit.goldGradient() })
		Kit.face(text, Style.Fonts.Numeral, Enum.FontWeight.Bold)
		create("UIPadding", {
			PaddingTop = UDim.new(0.14, 0),
			PaddingBottom = UDim.new(0.1, 0),
			Parent = text,
		})
		return text
	end
	local number = numberLabel("PhaseNumber")
	local numberOut = numberLabel("PhaseNumberOut")
	numberOut.Visible = false
	numberOut:SetAttribute("NoFade", true)

	-- Threat ----------------------------------------------------------------
	local threat = create("Frame", {
		Name = "ThreatLevel",
		AnchorPoint = Vector2.new(1, 0.5),
		BackgroundTransparency = 1,
		Parent = root,
	})
	local threatLabel = Kit.label({
		Name = "ThreatLabel",
		Size = UDim2.fromScale(1, 0.5),
		Text = "THREAT",
		TextScaled = true,
		TextColor3 = C.Gold,
		Parent = threat,
	})
	local threatName = Kit.label({
		Name = "ThreatName",
		Size = UDim2.fromScale(1, 0.5),
		Text = "",
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Right,
		Parent = threat,
	})
	Kit.face(threatName, Style.Fonts.Label, Enum.FontWeight.Bold)
	local pipRow = create("Frame", {
		Name = "Pips",
		Position = UDim2.fromScale(0, 0.55),
		Size = UDim2.fromScale(1, 0.45),
		BackgroundTransparency = 1,
		Parent = threat,
	})
	local pips = {}
	local count = #Style.ThreatNames
	for i = 1, count do
		local pip = Kit.diamond({
			Name = `Pip{i}`,
			Size = 9,
			Position = UDim2.fromScale((i - 0.5) / count, 0.5),
			Parent = pipRow,
		}, C.SteelDark, C.SilverDark)
		table.insert(pips, pip)
	end

	local self = setmetatable({
		Root = root,
		bar = bar,
		segmentsHolder = segmentsHolder,
		medallion = medallion,
		medallionScale = medallionScale,
		number = number,
		numberOut = numberOut,
		burst = burst,
		threat = threat,
		threatLabel = threatLabel,
		threatName = threatName,
		pips = pips,
		segments = {},
		segmentData = {},
		phase = 1,
		threatLevel = 1,
		variant = nil,
		width = 0,
	}, PhaseIndicator)
	return self
end

function PhaseIndicator.SetVariant(self: PhaseIndicator, v: any, width: number)
	self.variant, self.width = v, width
	local centreY, trackH, size = v.Phase[1], v.Phase[2], v.Phase[3]
	self.Root.Position = UDim2.fromOffset(0, centreY - size / 2)
	self.Root.Size = UDim2.fromOffset(width, size)
	local threatW = if v.ShowThreatName then 132 else 70
	local barW = width - threatW - 22
	self.bar.Position = UDim2.new(0, 6, 0.5, 0)
	self.bar.Size = UDim2.fromOffset(barW, trackH)
	self.medallion.Position = UDim2.new(0, 6 + barW / 2, 0.5, 0)
	self.medallion.Size = UDim2.fromOffset(size, size)
	self.threat.Position = UDim2.new(1, 0, 0.5, 0)
	self.threat.Size = UDim2.fromOffset(threatW, math.min(size - 4, 30))
	self.threatName.Visible = v.ShowThreatName
	self:_layoutSegments()
end

-- Builds one segment per phase. thresholds: health ratios where phases 2..N begin.
function PhaseIndicator.Configure(self: PhaseIndicator, count: number, thresholds: { number }?)
	self.segmentsHolder:ClearAllChildren()
	self.segments = {}
	self.segmentData = BossHUDModel.phaseSegments(count, thresholds)
	for _, data in self.segmentData do
		local frame = create("Frame", {
			Name = `Segment{data.index}`,
			BackgroundColor3 = C.Panel,
			BackgroundTransparency = 0.2,
			BorderSizePixel = 0,
			ZIndex = 2,
			Parent = self.segmentsHolder,
		}, { Kit.corner(1) })
		local fill = create("Frame", {
			Name = "Fill",
			Size = UDim2.fromScale(0, 1),
			BackgroundColor3 = Color3.new(1, 1, 1),
			BorderSizePixel = 0,
			ZIndex = 3,
			Parent = frame,
		}, { Kit.corner(1), Kit.goldGradient() })
		local stroke = Kit.stroke(C.GoldBright, 1, 1)
		stroke.Parent = frame
		local label = Kit.label({
			Name = "Label",
			Size = UDim2.fromScale(1, 1),
			Text = "",
			TextColor3 = C.TextDim,
			ZIndex = 4,
			Parent = frame,
		})
		Kit.face(label, Style.Fonts.Label, Enum.FontWeight.Bold)
		create("UIPadding", { PaddingLeft = UDim.new(0, 5), PaddingRight = UDim.new(0, 5), Parent = label })
		table.insert(
			self.segments,
			{ frame = frame, fill = fill, label = label, stroke = stroke, from = data.from, to = data.to }
		)
	end
	self:_layoutSegments()
	self:SetPhase(math.clamp(self.phase, 1, math.max(1, count)), false)
end

function PhaseIndicator._layoutSegments(self: PhaseIndicator)
	local v = self.variant
	if not v then
		return
	end
	local barW = self.bar.Size.X.Offset - 4
	local medallionHalf = v.Phase[3] / 2 + 6
	local middle = barW / 2
	local textSize = math.max(8, v.Phase[2] - 2)
	for _, segment in self.segments do
		local x0, x1 = segment.from * barW, segment.to * barW
		segment.frame.Position = UDim2.fromOffset(x0 + 1, 0)
		segment.frame.Size = UDim2.new(0, math.max(0, x1 - x0 - 2), 1, 0)
		-- Labels stay clear of the medallion in the middle of the bar.
		local index = table.find(self.segments, segment) or 1
		local numeral = BossHUDModel.roman(index)
		local leftFree = x0 < middle - medallionHalf or x0 > middle + medallionHalf
		local rightFree = x1 < middle - medallionHalf or x1 > middle + medallionHalf
		local room = x1 - x0
		segment.label.TextSize = textSize
		segment.label.Visible = room >= 22 and (leftFree or rightFree)
		segment.label.TextXAlignment = if leftFree
			then Enum.TextXAlignment.Left
			else Enum.TextXAlignment.Right
		-- Room the label really has: up to the medallion if the segment runs under it.
		local covered = x0 < middle + medallionHalf and x1 > middle - medallionHalf
		local free = room
		if covered then
			free = if leftFree then (middle - medallionHalf) - x0 else x1 - (middle + medallionHalf)
		end
		free = math.clamp(free, 0, room)
		segment.label.Size = UDim2.new(0, free, 1, 0)
		segment.label.Position = UDim2.fromOffset(if leftFree then 0 else room - free, 0)
		segment.label.Visible = segment.label.Visible and free >= 16
		segment.label.Text = if v.ShowThreatName and free >= 62 then `PHASE {numeral}` else numeral
	end
end

function PhaseIndicator._paint(self: PhaseIndicator, animate: boolean)
	for index, segment in self.segments do
		local cleared, current = index < self.phase, index == self.phase
		segment.frame.BackgroundColor3 = if cleared then C.GoldDark else C.Panel
		segment.fill.BackgroundTransparency = if current then 0 elseif cleared then 0.55 else 1
		segment.stroke.Transparency = if current then 0.1 else 1
		segment.label.TextColor3 = if current then C.Panel elseif cleared then C.Gold else C.TextDim
		local goal = UDim2.fromScale(if current or cleared then 1 else 0, 1)
		if animate and current then
			segment.fill.Size = UDim2.fromScale(0, 1)
			Kit.tween(segment.fill, Kit.info(0.6, Enum.EasingStyle.Quart), { Size = goal })
		else
			segment.fill.Size = goal
		end
	end
end

function PhaseIndicator.SetPhase(self: PhaseIndicator, index: number, animate: boolean)
	local previous = self.phase
	self.phase = index
	self:_paint(animate)
	local text = tostring(index)
	if not animate or previous == index then
		self.number.Text = text
		self.number.Position = UDim2.fromScale(0, 0)
		return
	end
	-- Old number rolls up and out, new one rolls in from below.
	self.numberOut.Text = self.number.Text
	self.numberOut.Visible = true
	self.numberOut.Position = UDim2.fromScale(0, 0)
	self.numberOut.TextTransparency = 0
	Kit.tween(self.numberOut, Kit.info(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
		Position = UDim2.fromScale(0, -0.6),
		TextTransparency = 1,
	}).Completed
		:Once(function()
			self.numberOut.Visible = false
		end)
	self.number.Text = text
	self.number.Position = UDim2.fromScale(0, 0.6)
	self.number.TextTransparency = 1
	Kit.tween(self.number, Kit.info(0.35, Enum.EasingStyle.Back, nil, 0.2), {
		Position = UDim2.fromScale(0, 0),
		TextTransparency = 0,
	})
	self:Burst(C.GoldBright)
end

function PhaseIndicator.Burst(self: PhaseIndicator, color: Color3)
	self.burst.Color = color
	self.burst.Thickness = 3
	self.burst.Transparency = 0
	Kit.tween(self.burst, Kit.info(0.8), { Thickness = 22, Transparency = 1 })
	self.medallionScale.Scale = 1.45
	Kit.tween(self.medallionScale, Kit.info(0.6, Enum.EasingStyle.Elastic), { Scale = 1 })
end

function PhaseIndicator.SetThreat(self: PhaseIndicator, value: any, animate: boolean)
	local level, name = BossHUDModel.threat(value, Style.ThreatNames)
	local changed = level ~= self.threatLevel
	self.threatLevel = level
	local color = THREAT_COLORS[math.clamp(level, 1, #THREAT_COLORS)]
	self.threatName.Text = name
	self.threatName.TextColor3 = color
	for i, pip in self.pips do
		local on = i <= level
		pip.BackgroundColor3 = if on then color else C.SteelDark
		if animate and changed and on then
			pip.Size = UDim2.fromOffset(15, 15)
			Kit.tween(
				pip,
				Kit.info(0.35, Enum.EasingStyle.Back, nil, i * 0.05),
				{ Size = UDim2.fromOffset(9, 9) }
			)
		end
	end
end

-- Entrance: segments light up one after another.
function PhaseIndicator.Intro(self: PhaseIndicator, delay: number)
	for index, segment in self.segments do
		local goal = segment.fill.Size
		segment.fill.Size = UDim2.fromScale(0, 1)
		Kit.tween(segment.fill, Kit.info(0.35, nil, nil, delay + index * 0.08), { Size = goal })
	end
	self.medallionScale.Scale = 0
	Kit.tween(self.medallionScale, Kit.info(0.5, Enum.EasingStyle.Back, nil, delay), { Scale = 1 })
end

function PhaseIndicator.Destroy(self: PhaseIndicator)
	self.Root:Destroy()
end

return PhaseIndicator
