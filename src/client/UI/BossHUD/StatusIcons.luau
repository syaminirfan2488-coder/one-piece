--[[
	BossHUD/StatusIcons
	BossStatus
	  StatusLabel   "STATUS"
	  StatusIcons   one icon per BossHUDConfig.Statuses entry:
	                  Back (coloured rim), Image or Glyph, Badge (stacks or
	                  "+15%"), Cooldown (sweep for timed states), inactive =
	                  dimmed; hidden when inactive unless AlwaysShow
	  Tooltip       name, state and description; on hover (PC) or tap
	                (touch). Icons never sink input, so clicking over them
	                still attacks.

	Every icon reads real replicated attributes of the boss model, evaluated
	by Shared/UI/BossHUDModel.evaluateStatuses.
]]

local RunService = game:GetService("RunService")

local Kit = require(script.Parent.Kit)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Style = require(ReplicatedStorage.Shared.Config.BossHUDConfig)
local BossHUDModel = require(ReplicatedStorage.Shared.UI.BossHUDModel)
local Time = require(ReplicatedStorage.Shared.Utilities.Time)

local C = Style.Colors
local create = Kit.create

local StatusIcons = {}
StatusIcons.__index = StatusIcons

type Icon = {
	def: any,
	frame: Frame,
	scale: UIScale,
	rim: UIStroke,
	glyph: GuiObject,
	badge: TextLabel,
	cooldown: Frame,
	active: boolean,
	duration: number,
	deadline: number,
}

export type StatusIcons = typeof(setmetatable(
	{} :: {
		Root: Frame,
		statusLabel: TextLabel,
		row: Frame,
		tooltip: Frame,
		tooltipTitle: TextLabel,
		tooltipBody: TextLabel,
		tooltipFor: Icon?,
		tooltipToken: number,
		icons: { Icon },
		model: Model?,
		connection: RBXScriptConnection?,
		accumulator: number,
		iconSize: number,
		showLabel: boolean,
	},
	StatusIcons
))

function StatusIcons.new(parent: Instance): StatusIcons
	local root = create("Frame", {
		Name = "BossStatus",
		BackgroundTransparency = 1,
		ZIndex = 20, -- tooltips draw over the health bar below
		Parent = parent,
	})
	local statusLabel = Kit.label({
		Name = "StatusLabel",
		AnchorPoint = Vector2.new(1, 0.5),
		Text = "STATUS",
		TextColor3 = C.Gold,
		TextSize = 11,
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 20,
		Parent = root,
	})
	local row = create("Frame", {
		Name = "StatusIcons",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 20,
		Parent = root,
	}, {
		create("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalAlignment = Enum.HorizontalAlignment.Right,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, 5),
		}),
	})

	local tooltip = create("Frame", {
		Name = "Tooltip",
		AnchorPoint = Vector2.new(1, 0),
		Size = UDim2.fromOffset(200, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = C.Panel,
		BackgroundTransparency = 0.05,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 30,
		Parent = root,
	}, {
		Kit.corner(4),
		Kit.stroke(C.Gold, 1, 0.2),
		create("UIPadding", {
			PaddingTop = UDim.new(0, 6),
			PaddingBottom = UDim.new(0, 6),
			PaddingLeft = UDim.new(0, 8),
			PaddingRight = UDim.new(0, 8),
		}),
		create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 2) }),
	})
	tooltip:SetAttribute("NoFade", true)
	local tooltipTitle = Kit.label({
		Name = "Title",
		Size = UDim2.new(1, 0, 0, 16),
		RichText = true,
		TextSize = 14,
		LayoutOrder = 1,
		ZIndex = 31,
		Parent = tooltip,
	})
	Kit.face(tooltipTitle, Style.Fonts.Label, Enum.FontWeight.Bold)
	local tooltipBody = Kit.label({
		Name = "Body",
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextWrapped = true,
		TextSize = 13,
		TextColor3 = C.TextDim,
		LayoutOrder = 2,
		ZIndex = 31,
		Parent = tooltip,
	})

	local self = setmetatable({
		Root = root,
		statusLabel = statusLabel,
		row = row,
		tooltip = tooltip,
		tooltipTitle = tooltipTitle,
		tooltipBody = tooltipBody,
		tooltipFor = nil,
		tooltipToken = 0,
		icons = {},
		model = nil,
		connection = nil,
		accumulator = 0,
		iconSize = 22,
		showLabel = true,
	}, StatusIcons)

	for order, def in Style.Statuses do
		self:_buildIcon(def, order)
	end
	return self
end

function StatusIcons._buildIcon(self: StatusIcons, def: any, order: number)
	local frame = create("Frame", {
		Name = "Status_" .. def.Id,
		BackgroundColor3 = C.SteelDark,
		BorderSizePixel = 0,
		LayoutOrder = order,
		Visible = false,
		ZIndex = 21,
		Parent = self.row,
	}, { Kit.corner(4), Kit.steelGradient() })
	-- Icons set their own transparency (active / inactive); the HUD fader
	-- must not fight them.
	frame:SetAttribute("NoFade", true)
	local scale = create("UIScale", { Parent = frame })
	local rim = Kit.stroke(def.Color, 1.5, 0)
	rim.Parent = frame
	local glyph: GuiObject
	if def.Image ~= "" then
		glyph = create("ImageLabel", {
			Name = "Icon",
			Position = UDim2.fromScale(0.12, 0.12),
			Size = UDim2.fromScale(0.76, 0.76),
			BackgroundTransparency = 1,
			Image = def.Image,
			ImageColor3 = def.Color,
			ZIndex = 22,
			Parent = frame,
		})
	else
		local text = Kit.label({
			Name = "Icon",
			Size = UDim2.fromScale(1, 1),
			Text = def.Glyph,
			TextScaled = true,
			TextColor3 = def.Color,
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 22,
			Parent = frame,
		})
		create("UIPadding", {
			PaddingTop = UDim.new(0.16, 0),
			PaddingBottom = UDim.new(0.16, 0),
			Parent = text,
		})
		glyph = text
	end
	local cooldown = create("Frame", {
		Name = "Cooldown",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.fromScale(1, 0),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
		ZIndex = 23,
		Parent = frame,
	}, { Kit.corner(4) })
	cooldown:SetAttribute("NoFade", true)
	local badge = Kit.label({
		Name = "Badge",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, 4, 1, 4),
		Size = UDim2.fromOffset(0, 11),
		AutomaticSize = Enum.AutomaticSize.X,
		Text = "",
		TextSize = 10,
		TextColor3 = C.Text,
		TextStrokeTransparency = 0.2,
		TextXAlignment = Enum.TextXAlignment.Right,
		Visible = false,
		ZIndex = 24,
		Parent = frame,
	})
	Kit.face(badge, Style.Fonts.Number, Enum.FontWeight.Bold)

	local icon: Icon = {
		def = def,
		frame = frame,
		scale = scale,
		rim = rim,
		glyph = glyph,
		badge = badge,
		cooldown = cooldown,
		active = false,
		duration = 0,
		deadline = 0,
	}
	table.insert(self.icons, icon)

	-- Hover (mouse) and tap (touch). MouseEnter/InputBegan work on a plain,
	-- non-Active Frame, so the icon never swallows attack clicks.
	frame.MouseEnter:Connect(function()
		self:_showTooltip(icon, nil)
	end)
	frame.MouseLeave:Connect(function()
		if self.tooltipFor == icon then
			self:_hideTooltip()
		end
	end)
	frame.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.Touch then
			self:_showTooltip(icon, Style.Timing.TooltipTouch)
		end
	end)
end

function StatusIcons._showTooltip(self: StatusIcons, icon: Icon, duration: number?)
	self.tooltipToken += 1
	local token = self.tooltipToken
	self.tooltipFor = icon
	local def = icon.def
	local color = def.Color:ToHex()
	local state = if icon.active then "ACTIVE" else "INACTIVE"
	local extra = if icon.badge.Visible then `  {icon.badge.Text}` else ""
	self.tooltipTitle.Text = `<font color="#{color}">{def.Name}</font>  <font size="11">{state}{extra}</font>`
	self.tooltipBody.Text = def.Description
	-- Under the hovered icon, right edges aligned.
	local rootPos, iconPos = self.Root.AbsolutePosition, icon.frame.AbsolutePosition
	local scale = self.Root.AbsoluteSize.X / math.max(self.Root.Size.X.Offset, 1)
	local x = (iconPos.X + icon.frame.AbsoluteSize.X - rootPos.X) / math.max(scale, 1e-3)
	self.tooltip.Position = UDim2.fromOffset(math.max(200, x), self.iconSize + 6)
	self.tooltip.Visible = true
	if duration then
		task.delay(duration, function()
			if token == self.tooltipToken then
				self:_hideTooltip()
			end
		end)
	end
end

function StatusIcons._hideTooltip(self: StatusIcons)
	self.tooltipToken += 1
	self.tooltipFor = nil
	self.tooltip.Visible = false
end

-- rowY/rowH: the row holding the icons. right: icons right-aligned in the
-- right part of the row (shared with other text); else they fill the row.
function StatusIcons.SetVariant(
	self: StatusIcons,
	v: any,
	rowY: number,
	rowH: number,
	width: number,
	right: boolean
)
	self.iconSize = v.IconSize
	local w = if right then math.floor(width * 0.55) else width
	self.Root.Position = UDim2.fromOffset(width - w, rowY + (rowH - v.IconSize) / 2)
	self.Root.Size = UDim2.fromOffset(w, v.IconSize)
	self.row.UIListLayout.HorizontalAlignment = if right
		then Enum.HorizontalAlignment.Right
		else Enum.HorizontalAlignment.Left
	self.showLabel = v.ShowStatusLabel and right
	self:_layoutLabel()
	for _, icon in self.icons do
		icon.frame.Size = UDim2.fromOffset(v.IconSize, v.IconSize)
		icon.badge.TextSize = math.max(10, math.floor(v.IconSize * 0.48))
	end
end

-- "STATUS" sits just left of the visible icons.
function StatusIcons._layoutLabel(self: StatusIcons)
	local visible = 0
	for _, icon in self.icons do
		if icon.frame.Visible then
			visible += 1
		end
	end
	local iconsW = visible * (self.iconSize + 5)
	self.statusLabel.Position = UDim2.new(1, -iconsW - 6, 0.5, 0)
	self.statusLabel.Size = UDim2.fromOffset(60, self.iconSize)
	self.statusLabel.Visible = self.showLabel and visible > 0
end

function StatusIcons._update(self: StatusIcons)
	local model = self.model
	if not model then
		return
	end
	local now = Time.now()
	local states = BossHUDModel.evaluateStatuses(Style.Statuses, model:GetAttributes(), now)
	local layoutChanged = false
	for index, state in states do
		local icon = self.icons[index]
		if icon.frame.Visible ~= state.visible then
			icon.frame.Visible = state.visible
			layoutChanged = true
		end
		if state.active and not icon.active then
			-- Lights up with a pop.
			icon.scale.Scale = 1.45
			Kit.tween(icon.scale, Kit.info(0.3, Enum.EasingStyle.Back), { Scale = 1 })
		end
		icon.active = state.active
		icon.rim.Transparency = if state.active then 0 else 0.7
		if icon.glyph:IsA("TextLabel") then
			icon.glyph.TextTransparency = if state.active then 0 else 0.65
		elseif icon.glyph:IsA("ImageLabel") then
			icon.glyph.ImageTransparency = if state.active then 0 else 0.65
		end
		icon.frame.BackgroundTransparency = if state.active then 0 else 0.4
		icon.badge.Visible = state.badge ~= nil and state.active
		icon.badge.Text = state.badge or ""
		-- Timed states: remember the full length on activation for the sweep.
		if state.remaining then
			local deadline = now + state.remaining
			if math.abs(deadline - icon.deadline) > 0.05 then
				icon.deadline = deadline
				icon.duration = math.max(state.remaining, 0.1)
			end
			icon.cooldown.Size = UDim2.fromScale(1, 1 - math.clamp(state.remaining / icon.duration, 0, 1))
		else
			icon.cooldown.Size = UDim2.fromScale(1, 0)
		end
	end
	if layoutChanged then
		self:_layoutLabel()
		if self.tooltipFor and not self.tooltipFor.frame.Visible then
			self:_hideTooltip()
		end
	end
end

-- Starts reading the boss model's attributes (about 15 times a second, so
-- the cooldown sweep is smooth; the work per update is tiny).
function StatusIcons.Bind(self: StatusIcons, model: Model?)
	self:Unbind()
	self.model = model
	if not model then
		return
	end
	self:_update()
	self.connection = RunService.Heartbeat:Connect(function(dt)
		self.accumulator += dt
		if self.accumulator >= 1 / 15 then
			self.accumulator = 0
			self:_update()
		end
	end)
end

function StatusIcons.Unbind(self: StatusIcons)
	if self.connection then
		self.connection:Disconnect()
		self.connection = nil
	end
	self.model = nil
	self:_hideTooltip()
	for _, icon in self.icons do
		icon.frame.Visible = false
		icon.active = false
	end
	self:_layoutLabel()
end

function StatusIcons.Destroy(self: StatusIcons)
	self:Unbind()
	self.Root:Destroy()
end

return StatusIcons
