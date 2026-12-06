--[[
	BossHUD/HealthBar
	BossHealth
	  Glow             soft red-orange aura, pulses (faster at low health)
	  HealthFrame      silver outer rim + gold inner rim, end-cap ornaments
	    Track          dark recess, clips the layers below
	      HealOverlay    pale green: where a heal is going (fill catches up)
	      DamageOverlay  pale amber: health just lost, drains after a beat
	      HealthFill     red-orange gradient + highlight + bright leading edge
	      HitFlash       white flash on big hits
	      Sweep          light sweep for entrance / phase change
	      PhaseTicks     gold ticks at the phase thresholds
	      PoiseFill      thin gold stagger gauge along the bottom
	      HPLabel        "HP" (left)
	      HealthText     "4,875,900 / 5,000,000" (right)

	SetHealth(current, max) is the only input; everything else animates
	from the change: damage, heals and max-health changes are all handled.
]]

local Kit = require(script.Parent.Kit)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Style = require(ReplicatedStorage.Shared.Config.BossHUDConfig)
local BossHUDModel = require(ReplicatedStorage.Shared.UI.BossHUDModel)

local C = Style.Colors
local T = Style.Timing
local create = Kit.create

local HealthBar = {}
HealthBar.__index = HealthBar

export type HealthBar = typeof(setmetatable(
	{} :: {
		Root: Frame,
		frame: Frame,
		track: Frame,
		fill: Frame,
		damage: Frame,
		heal: Frame,
		flash: Frame,
		sweep: Frame,
		ticks: Frame,
		poise: Frame,
		glow: Frame,
		glowTween: Tween?,
		hpLabel: TextLabel,
		text: TextLabel,
		counter: NumberValue,
		current: number,
		max: number,
		ratio: number,
		abbreviate: boolean,
		low: boolean,
		dropTween: Tween?,
		drainTween: Tween?,
		shakeToken: number,
	},
	HealthBar
))

local function layer(name: string, color: Color3, z: number, parent: Instance): Frame
	return create("Frame", {
		Name = name,
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		ZIndex = z,
		Parent = parent,
	})
end

function HealthBar.new(parent: Instance): HealthBar
	local root = create("Frame", { Name = "BossHealth", BackgroundTransparency = 1, Parent = parent })

	local glow = create("Frame", {
		Name = "Glow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, 10, 1, 10),
		BackgroundColor3 = C.Glow,
		BackgroundTransparency = 0.82,
		BorderSizePixel = 0,
		Parent = root,
	}, { Kit.corner(8), Kit.stroke(C.Glow, 3, 0.7) })
	glow:SetAttribute("NoFade", true)

	local frame = create("Frame", {
		Name = "HealthFrame",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = C.SteelDark,
		BorderSizePixel = 0,
		ZIndex = 2,
		Parent = root,
	}, { Kit.corner(3), Kit.steelGradient() })
	local rim = Kit.stroke(C.Silver, 1.5, 0)
	rim.Parent = frame
	Kit.silverGradient().Parent = rim
	create("Frame", {
		Name = "GoldRim",
		Position = UDim2.fromOffset(2, 2),
		Size = UDim2.new(1, -4, 1, -4),
		BackgroundTransparency = 1,
		ZIndex = 3,
		Parent = frame,
	}, { Kit.corner(2), Kit.stroke(C.Gold, 1, 0.15) })
	-- End caps: a large gold diamond with a small silver one outside it.
	for _, side in { 0, 1 } do
		local out = if side == 0 then -1 else 1
		Kit.diamond({
			Name = "Cap",
			Size = 14,
			Position = UDim2.new(side, out * 1, 0.5, 0),
			ZIndex = 9,
			Parent = frame,
		}, C.Gold)
		Kit.diamond({
			Name = "CapTip",
			Size = 6,
			Position = UDim2.new(side, out * 11, 0.5, 0),
			ZIndex = 9,
			Parent = frame,
		}, C.Silver, C.SilverDark)
	end

	local track = create("Frame", {
		Name = "Track",
		Position = UDim2.fromOffset(4, 4),
		Size = UDim2.new(1, -8, 1, -8),
		BackgroundColor3 = C.HealthBack,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = 4,
		Parent = frame,
	})
	local heal = layer("HealOverlay", C.Heal, 4, track)
	local damage = layer("DamageOverlay", C.Damage, 5, track)
	local fill = layer("HealthFill", Color3.new(1, 1, 1), 6, track)
	Kit.gradient({ { 0, C.HealthHigh }, { 0.55, Color3.fromRGB(232, 72, 40) }, { 1, C.HealthLow } }).Parent =
		fill
	create("Frame", {
		Name = "Highlight",
		Size = UDim2.fromScale(1, 0.45),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0.78,
		BorderSizePixel = 0,
		ZIndex = 7,
		Parent = fill,
	}, { create("UIGradient", { Rotation = 90, Transparency = Kit.fade({ { 0, 0.2 }, { 1, 1 } }) }) })
	create("Frame", {
		Name = "Edge",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.new(0, 2, 1, 0),
		BackgroundColor3 = Color3.fromRGB(255, 236, 200),
		BorderSizePixel = 0,
		ZIndex = 7,
		Parent = fill,
	})
	local flash = layer("HitFlash", Color3.new(1, 1, 1), 8, track)
	flash.BackgroundTransparency = 1
	flash:SetAttribute("NoFade", true)

	local sweep = create("Frame", {
		Name = "Sweep",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(-0.3, 0),
		Size = UDim2.fromScale(0.3, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 9,
		Parent = track,
	}, { create("UIGradient", { Transparency = Kit.fade({ { 0, 1 }, { 0.5, 0.45 }, { 1, 1 } }) }) })
	sweep:SetAttribute("NoFade", true)

	local ticks = create("Frame", {
		Name = "PhaseTicks",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 10,
		Parent = track,
	})

	local poiseBack = create("Frame", {
		Name = "Poise",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, 3),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.4,
		BorderSizePixel = 0,
		ZIndex = 10,
		Parent = track,
	})
	local poise = create("Frame", {
		Name = "PoiseFill",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = C.Poise,
		BorderSizePixel = 0,
		ZIndex = 11,
		Parent = poiseBack,
	})

	local hpLabel = Kit.label({
		Name = "HPLabel",
		Position = UDim2.fromOffset(8, 0),
		Size = UDim2.new(0, 40, 1, 0),
		Text = "HP",
		TextColor3 = C.GoldBright,
		TextStrokeColor3 = Color3.new(0, 0, 0),
		TextStrokeTransparency = 0.35,
		ZIndex = 12,
		Parent = track,
	})
	Kit.face(hpLabel, Style.Fonts.Name, Enum.FontWeight.Bold)
	local text = Kit.label({
		Name = "HealthText",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -8, 0, 0),
		Size = UDim2.new(1, -56, 1, 0),
		Text = "",
		TextColor3 = C.Text,
		TextStrokeColor3 = Color3.new(0, 0, 0),
		TextStrokeTransparency = 0.3,
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 12,
		Parent = track,
	})
	Kit.face(text, Style.Fonts.Number, Enum.FontWeight.Bold)

	local self = setmetatable({
		Root = root,
		frame = frame,
		track = track,
		fill = fill,
		damage = damage,
		heal = heal,
		flash = flash,
		sweep = sweep,
		ticks = ticks,
		poise = poise,
		glow = glow,
		glowTween = nil,
		hpLabel = hpLabel,
		text = text,
		counter = create("NumberValue", { Name = "Counter" }),
		current = 0,
		max = 1,
		ratio = 1,
		abbreviate = false,
		low = false,
		dropTween = nil,
		drainTween = nil,
		shakeToken = 0,
	}, HealthBar)
	self.counter.Changed:Connect(function()
		self:_renderText()
	end)
	return self
end

function HealthBar.SetVariant(self: HealthBar, v: any, width: number)
	local y, h, textSize = v.Health[1], v.Health[2], v.Health[3]
	-- Leave room for the end caps inside the info column.
	self.Root.Position = UDim2.fromOffset(16, y)
	self.Root.Size = UDim2.fromOffset(width - 32, h)
	self.text.TextSize = textSize
	self.hpLabel.TextSize = textSize + 1
	self.abbreviate = v.Abbreviate
	self:_renderText()
end

function HealthBar._renderText(self: HealthBar)
	self.text.Text =
		BossHUDModel.formatHealth(self.counter.Value, self.max, self.abbreviate, Style.CompactAbbreviateAbove)
end

-- Gold ticks where later phases begin (health ratios).
function HealthBar.SetThresholds(self: HealthBar, thresholds: { number })
	self.ticks:ClearAllChildren()
	for _, ratio in thresholds do
		create("Frame", {
			Name = "Tick",
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(ratio, 0),
			Size = UDim2.new(0, 2, 1, 0),
			BackgroundColor3 = C.GoldBright,
			BorderSizePixel = 0,
			ZIndex = 10,
			Parent = self.ticks,
		}, {
			create(
				"UIGradient",
				{ Rotation = 90, Transparency = Kit.fade({ { 0, 0 }, { 0.5, 0.5 }, { 1, 0 } }) }
			),
		})
	end
end

function HealthBar.SetPoise(self: HealthBar, ratio: number?)
	self.poise.Parent.Visible = ratio ~= nil
	if ratio then
		Kit.tween(self.poise, Kit.info(0.15), { Size = UDim2.fromScale(math.clamp(ratio, 0, 1), 1) })
	end
end

local function scaleX(ratio: number): UDim2
	return UDim2.fromScale(ratio, 1)
end

function HealthBar._setGlow(self: HealthBar, low: boolean, force: boolean?)
	if low == self.low and not force then
		return
	end
	self.low = low
	if self.glowTween then
		self.glowTween:Cancel()
	end
	self.glow.BackgroundColor3 = if low then C.HealthLow else C.Glow
	self.glow.BackgroundTransparency = 0.86
	self.glowTween = Kit.tween(
		self.glow,
		TweenInfo.new(if low then 0.45 else 1.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
		{ BackgroundTransparency = if low then 0.5 else 0.7 }
	)
end

function HealthBar.SetGlowVisible(self: HealthBar, visible: boolean)
	self.glow.Visible = visible
	if visible then
		self:_setGlow(self.low, true)
	elseif self.glowTween then
		self.glowTween:Cancel()
		self.glowTween = nil
	end
end

-- Snap everything to a value (no animation), e.g. before the fill-up.
function HealthBar.Reset(self: HealthBar, current: number, max: number, displayRatio: number?)
	self.current, self.max = current, math.max(max, 1)
	self.ratio = math.clamp(current / self.max, 0, 1)
	local shown = displayRatio or self.ratio
	for _, frame in { self.fill, self.damage, self.heal } do
		frame.Size = scaleX(shown)
	end
	self.counter.Value = if shown <= 0 then 0 else current
	self.flash.BackgroundTransparency = 1
	self:_renderText()
	self:_setGlow(self.ratio <= T.LowHealth, true)
end

-- Entrance: the bar fills from empty to the real value.
function HealthBar.FillUp(self: HealthBar, duration: number)
	self:Reset(self.current, self.max, 0)
	self.counter.Value = 0
	local info = Kit.info(duration, Enum.EasingStyle.Quart)
	for _, frame in { self.fill, self.damage, self.heal } do
		Kit.tween(frame, info, { Size = scaleX(self.ratio) })
	end
	Kit.tween(self.counter, info, { Value = self.current })
	self:Sweep(C.GoldBright, duration * 0.9)
end

function HealthBar._shake(self: HealthBar, strength: number)
	self.shakeToken += 1
	local token = self.shakeToken
	task.spawn(function()
		for i = 1, 6 do
			if token ~= self.shakeToken then
				return
			end
			local falloff = 1 - (i - 1) / 6
			self.frame.Position = UDim2.fromOffset(
				(math.random() * 2 - 1) * strength * falloff,
				(math.random() * 2 - 1) * strength * 0.5 * falloff
			)
			task.wait(0.025)
		end
		if token == self.shakeToken then
			self.frame.Position = UDim2.fromOffset(0, 0)
		end
	end)
end

function HealthBar.SetHealth(self: HealthBar, current: number, max: number)
	max = math.max(max, 1)
	current = math.clamp(current, 0, max)
	local maxChanged = max ~= self.max
	local previous = self.ratio
	local ratio = current / max
	local delta = current - self.current
	self.current, self.max, self.ratio = current, max, ratio

	-- Number counts towards the new value.
	Kit.tween(self.counter, Kit.info(0.35), { Value = current })
	self:_renderText()

	if self.drainTween then
		self.drainTween:Cancel()
		self.drainTween = nil
	end
	if self.dropTween then
		self.dropTween:Cancel()
		self.dropTween = nil
	end

	if maxChanged and delta >= 0 and ratio <= previous then
		-- Max health grew (or the ratio fell without damage): re-scale smoothly.
		local info = Kit.info(0.3)
		for _, frame in { self.fill, self.damage, self.heal } do
			Kit.tween(frame, info, { Size = scaleX(ratio) })
		end
	elseif ratio < previous then
		-- Damage: fill drops at once, the chip overlay holds then drains.
		self.heal.Size = scaleX(ratio)
		self.dropTween = Kit.tween(self.fill, Kit.info(T.HealthDrop), { Size = scaleX(ratio) })
		if self.damage.Size.X.Scale < previous then
			self.damage.Size = scaleX(previous)
		end
		self.drainTween = Kit.tween(
			self.damage,
			Kit.info(T.DamageDrain, Enum.EasingStyle.Quad, Enum.EasingDirection.In, T.DamageHold),
			{ Size = scaleX(ratio) }
		)
		local share = (previous - ratio)
		self.flash.BackgroundTransparency = if share >= T.BigHit then 0.35 else 0.7
		Kit.tween(self.flash, Kit.info(0.25), { BackgroundTransparency = 1 })
		if share >= T.BigHit then
			self:_shake(math.clamp(share * 60, 2, 6))
		end
	elseif ratio > previous then
		-- Heal: green preview jumps ahead, the fill rises to meet it.
		self.heal.Size = scaleX(ratio)
		self.damage.Size = scaleX(math.min(self.damage.Size.X.Scale, previous))
		self.dropTween = Kit.tween(self.fill, Kit.info(T.HealRise, Enum.EasingStyle.Quad, nil, 0.15), {
			Size = scaleX(ratio),
		})
		self.drainTween =
			Kit.tween(self.damage, Kit.info(T.HealRise, nil, nil, 0.15), { Size = scaleX(ratio) })
	end
	self:_setGlow(ratio <= T.LowHealth and ratio > 0)
end

-- Light sweep across the bar (entrance, phase change).
function HealthBar.Sweep(self: HealthBar, color: Color3, duration: number?)
	self.sweep.BackgroundColor3 = color
	self.sweep.Position = UDim2.fromScale(-0.3, 0)
	self.sweep.Visible = true
	local tween =
		Kit.tween(self.sweep, Kit.info(duration or 0.7, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), {
			Position = UDim2.fromScale(1.3, 0),
		})
	tween.Completed:Once(function()
		self.sweep.Visible = false
	end)
end

-- Defeat: whatever is left drains away with a white flash.
function HealthBar.Drain(self: HealthBar, duration: number)
	self.current, self.ratio = 0, 0
	self.flash.BackgroundTransparency = 0.1
	Kit.tween(self.flash, Kit.info(duration * 0.5), { BackgroundTransparency = 1 })
	for _, frame in { self.fill, self.heal } do
		Kit.tween(frame, Kit.info(duration * 0.25), { Size = scaleX(0) })
	end
	Kit.tween(self.damage, Kit.info(duration * 0.6, nil, nil, duration * 0.2), { Size = scaleX(0) })
	Kit.tween(self.counter, Kit.info(duration * 0.3), { Value = 0 })
	self:_setGlow(false)
	self:_shake(6)
end

function HealthBar.Destroy(self: HealthBar)
	if self.glowTween then
		self.glowTween:Cancel()
	end
	self.counter:Destroy()
	self.Root:Destroy()
end

return HealthBar
