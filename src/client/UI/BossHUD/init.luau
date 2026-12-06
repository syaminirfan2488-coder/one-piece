--[[
	BossHUD
	Cinematic boss encounter HUD, built entirely from separate, editable
	Roblox UI elements (no flattened images). Presentation only: it reads the
	boss's replicated Humanoid and attributes and never touches gameplay.

	BossHUD (Frame, positioned and scaled by UIController/UILayout)
	  MainContainer            slides/fades as one; holds everything below
	    Backdrop               navy band with gold hairlines
	    BossPortrait           see Portrait.luau (PortraitImage/Viewport,
	                           PortraitFrame, LevelBadge)
	    BossInformation
	      TypeRow              BossTypeBadge ("BOSS") + BossType
	      BossName             large serif name (dynamic)
	      NameSeparator        gold separator
	      BossTitle            italic serif title (dynamic)
	      BossStatus           see StatusIcons.luau
	      BossHealth           see HealthBar.luau
	      BossPhase            see PhaseIndicator.luau (+ ThreatLevel)

	API (UIController forwards to it):
	  SetVariant("BossBar" | "BossBarCompact")
	  Show(model, { name, title, phaseCount })
	  SetPhase(index, name, total?, animate)
	  Defeated()
	  Hide()
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local BossHUDModel = require(ReplicatedStorage.Shared.UI.BossHUDModel)
local Style = require(ReplicatedStorage.Shared.Config.BossHUDConfig)

local HealthBar = require(script.HealthBar)
local Kit = require(script.Kit)
local PhaseIndicator = require(script.PhaseIndicator)
local Portrait = require(script.Portrait)
local StatusIcons = require(script.StatusIcons)

local C = Style.Colors
local T = Style.Timing
local create = Kit.create

local BossHUD = {}
BossHUD.__index = BossHUD

export type ShowInfo = { name: string, title: string?, phaseCount: number? }

export type BossHUD = typeof(setmetatable(
	{} :: {
		Root: Frame,
		main: Frame,
		backdrop: Frame,
		info: Frame,
		typeRow: Frame,
		typeBadge: Frame,
		typeBadgeText: TextLabel,
		typeText: TextLabel,
		name: TextLabel,
		nameConstraint: UITextSizeConstraint,
		nameScale: UIScale,
		separator: Frame,
		title: TextLabel,
		portrait: Portrait.Portrait,
		health: HealthBar.HealthBar,
		phase: PhaseIndicator.PhaseIndicator,
		status: StatusIcons.StatusIcons,
		fader: Kit.Fader,
		connections: { RBXScriptConnection },
		token: number,
		visible: boolean,
		phaseCount: number,
		variant: any,
	},
	BossHUD
))

function BossHUD.new(parent: Instance): BossHUD
	local root = create("Frame", {
		Name = "BossHUD",
		BackgroundTransparency = 1,
		Visible = false,
		Parent = parent,
	})
	local main = create("Frame", {
		Name = "MainContainer",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Parent = root,
	})

	-- Backdrop: a navy band behind the information, fading out to the right,
	-- edged with gold hairlines. Keeps text readable over a bright sky.
	local backdrop = create("Frame", {
		Name = "Backdrop",
		BackgroundColor3 = C.Panel,
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
		Parent = main,
	}, {
		create("UIGradient", { Transparency = Kit.fade({ { 0, 0 }, { 0.65, 0.25 }, { 1, 1 } }) }),
	})
	for _, edge in { 0, 1 } do
		create("Frame", {
			Name = if edge == 0 then "TopLine" else "BottomLine",
			AnchorPoint = Vector2.new(0, edge),
			Position = UDim2.fromScale(0, edge),
			Size = UDim2.new(1, 0, 0, 1),
			BackgroundColor3 = C.Gold,
			BorderSizePixel = 0,
			Parent = backdrop,
		}, { create("UIGradient", { Transparency = Kit.fade({ { 0, 0.1 }, { 0.7, 0.5 }, { 1, 1 } }) }) })
	end

	local info = create("Frame", {
		Name = "BossInformation",
		BackgroundTransparency = 1,
		ZIndex = 2,
		Parent = main,
	})

	-- Type row: [BOSS] ISLAND WARLORD ------
	local typeRow = create("Frame", { Name = "TypeRow", BackgroundTransparency = 1, Parent = info }, {
		create("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, 8),
		}),
	})
	local typeBadge = create("Frame", {
		Name = "BossTypeBadge",
		BackgroundColor3 = C.BossBadge,
		BorderSizePixel = 0,
		LayoutOrder = 1,
		Parent = typeRow,
	}, {
		Kit.corner(3),
		Kit.gradient({ { 0, Color3.fromRGB(220, 60, 60) }, { 1, Color3.fromRGB(120, 10, 20) } }, 90),
	})
	local badgeStroke = Kit.stroke(C.Gold, 1, 0)
	badgeStroke.Parent = typeBadge
	local typeBadgeText = Kit.label({
		Name = "Label",
		Size = UDim2.fromScale(1, 1),
		Text = "BOSS",
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = C.Text,
		Parent = typeBadge,
	})
	Kit.face(typeBadgeText, Style.Fonts.Label, Enum.FontWeight.Heavy)
	local typeText = Kit.label({
		Name = "BossType",
		Text = "",
		TextColor3 = C.Silver,
		TextTruncate = Enum.TextTruncate.AtEnd,
		LayoutOrder = 2,
		Parent = typeRow,
	})
	Kit.face(typeText, Style.Fonts.Label, Enum.FontWeight.Bold)

	-- Name: the most prominent text. Gold metal gradient, dark edge.
	local name = Kit.label({
		Name = "BossName",
		Text = "",
		TextScaled = true, -- long names shrink to fit (down to MinTextSize)
		TextColor3 = Color3.new(1, 1, 1),
		ZIndex = 3,
		Parent = info,
	}, {
		Kit.gradient({ { 0, Color3.fromRGB(255, 244, 214) }, { 0.5, C.GoldBright }, { 1, C.Gold } }, 90),
		Kit.stroke(Color3.fromRGB(30, 18, 6), 1.5, 0.1, true),
	})
	Kit.face(name, Style.Fonts.Name, Enum.FontWeight.Bold)
	local nameConstraint =
		create("UITextSizeConstraint", { MinTextSize = 10, MaxTextSize = 36, Parent = name })
	local nameScale = create("UIScale", { Parent = name })

	local separator = Kit.separator(info, "NameSeparator")

	local title = Kit.label({
		Name = "BossTitle",
		Text = "",
		TextColor3 = C.TextDim,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Parent = info,
	})
	Kit.face(title, Style.Fonts.Title, Enum.FontWeight.Regular, Enum.FontStyle.Italic)

	local self = setmetatable({
		Root = root,
		main = main,
		backdrop = backdrop,
		info = info,
		typeRow = typeRow,
		typeBadge = typeBadge,
		typeBadgeText = typeBadgeText,
		typeText = typeText,
		name = name,
		nameConstraint = nameConstraint,
		nameScale = nameScale,
		separator = separator,
		title = title,
		portrait = Portrait.new(main),
		health = HealthBar.new(info),
		phase = PhaseIndicator.new(info),
		status = StatusIcons.new(info),
		fader = Kit.fader(main),
		connections = {},
		token = 0,
		visible = false,
		phaseCount = 1,
		variant = nil,
	}, BossHUD)
	self:SetVariant("BossBar")
	return self
end

-- Layout variant (base pixels); UIController scales the whole HUD.
function BossHUD.SetVariant(self: BossHUD, variantName: string)
	local v = Style.Variants[variantName] or Style.Variants.BossBar
	if self.variant == v then
		return
	end
	self.variant = v
	local W, H = v.Size[1], v.Size[2]
	self.Root.Size = UDim2.fromOffset(W, H)
	local infoX, infoY, w = v.Info[1], v.Info[2], v.Info[3]

	local portraitMid = v.Portrait[1] + v.Portrait[3] / 2
	self.backdrop.Position = UDim2.fromOffset(portraitMid, v.Portrait[2] + 4)
	self.backdrop.Size = UDim2.fromOffset(W - portraitMid, v.Portrait[3] - 8)

	self.info.Position = UDim2.fromOffset(infoX, infoY)
	self.info.Size = UDim2.fromOffset(w, H - infoY)

	local rowY, rowH, rowText = v.TypeRow[1], v.TypeRow[2], v.TypeRow[3]
	self.typeRow.Position = UDim2.fromOffset(0, rowY + 2)
	self.typeRow.Size = UDim2.fromOffset(w, rowH - 4)
	self.typeBadge.Size = UDim2.fromOffset(math.ceil(rowText * 3.6) + 14, rowH - 4)
	self.typeBadgeText.TextSize = rowText
	-- Type text up to the status icons on the right half of the row.
	local typeShare = if v.Status == "TypeRow" then 0.45 else 1
	self.typeText.Size = UDim2.new(typeShare, -(math.ceil(rowText * 3.6) + 22), 1, 0)
	self.typeText.TextSize = rowText

	self.name.Position = UDim2.fromOffset(0, v.Name[1])
	self.name.Size = UDim2.fromOffset(w, v.Name[2])
	self.nameConstraint.MaxTextSize = v.Name[3]

	self.separator.Position = UDim2.fromOffset(0, v.Separator[1])
	self.separator.Size = UDim2.fromOffset(w, v.Separator[2])

	local titleY, titleH, titleSize = v.TitleRow[1], v.TitleRow[2], v.TitleRow[3]
	self.title.Position = UDim2.fromOffset(0, titleY)
	local statusOnTitle = v.Status == "TitleRow"
	self.title.Size = UDim2.fromOffset(if statusOnTitle then math.floor(w * 0.45) else w, titleH)
	self.title.TextSize = titleSize
	self.title.Visible = v.ShowTitle

	self.portrait:SetVariant(v)
	if statusOnTitle then
		-- Title hidden (compact): icons fill the title row from the left.
		self.status:SetVariant(v, titleY, titleH, w, v.ShowTitle)
	else
		self.status:SetVariant(v, rowY, rowH, w, true)
	end
	self.health:SetVariant(v, w)
	self.phase:SetVariant(v, w)
end

function BossHUD._disconnect(self: BossHUD)
	for _, connection in self.connections do
		connection:Disconnect()
	end
	table.clear(self.connections)
end

local function evenThresholds(count: number): { number }
	local list = {}
	for i = 2, count do
		table.insert(list, 1 - (i - 1) / count)
	end
	return list
end

-- Typewriter reveal of the name, with the separator drawing outward.
function BossHUD._revealName(self: BossHUD, token: number)
	local label = self.name
	local length = utf8.len(label.Text) or #label.Text
	local started = os.clock()
	label.MaxVisibleGraphemes = 0
	local connection
	connection = RunService.RenderStepped:Connect(function()
		local t = (os.clock() - started) / T.NameReveal
		if token ~= self.token or t >= 1 then
			label.MaxVisibleGraphemes = -1
			connection:Disconnect()
			return
		end
		label.MaxVisibleGraphemes = math.floor(length * t)
	end)
	for _, side in { "Left", "Right" } do
		local line = self.separator:FindFirstChild(side) :: Frame
		line.Size = UDim2.new(0, 0, 0, 2)
		Kit.tween(line, Kit.info(T.NameReveal, Enum.EasingStyle.Quart, nil, 0.15), {
			Size = UDim2.new(0.5, -8, 0, 2),
		})
	end
end

function BossHUD._entrance(self: BossHUD, token: number)
	self.Root.Visible = true
	self.fader:Capture()
	self.fader:Set(1)
	self.main.Position = UDim2.fromOffset(0, -28)
	Kit.tween(self.main, Kit.info(T.Entrance, Enum.EasingStyle.Back), { Position = UDim2.fromOffset(0, 0) })
	self.fader:Set(0, Kit.info(T.Entrance))
	self.portrait:Reveal(T.PortraitReveal)
	self:_revealName(token)
	self.health:FillUp(T.HealthFill)
	self.phase:Intro(0.35)
	self.health:SetGlowVisible(true)
end

-- Starts showing a boss. Everything shown comes from the boss itself:
-- name/title/phase count from the BossStart event, the rest from attributes.
function BossHUD.Show(self: BossHUD, model: Model, info: ShowInfo): boolean
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return false
	end
	self.token += 1
	local token = self.token
	self:_disconnect()

	local phaseCount = info.phaseCount or model:GetAttribute("BossPhaseCount")
	phaseCount = if type(phaseCount) == "number" and phaseCount >= 1 then math.floor(phaseCount) else 1
	self.phaseCount = phaseCount
	local thresholds = BossHUDModel.parseThresholds(model:GetAttribute("BossPhaseThresholds"), phaseCount)

	self.name.Text = string.upper(info.name)
	self.title.Text = info.title or ""
	local bossType = model:GetAttribute("BossType")
	self.typeText.Text = if type(bossType) == "string" then string.upper(bossType) else ""
	local level = model:GetAttribute("BossLevel")
	local portraitId = model:GetAttribute("BossPortrait")
	self.portrait:Reset()
	self.portrait:SetLevel(if type(level) == "number" then level else nil)
	self.portrait:SetSubject(model, if type(portraitId) == "string" then portraitId else nil, info.name)

	self.health:SetThresholds(thresholds or evenThresholds(phaseCount))
	self.health:Reset(humanoid.Health, humanoid.MaxHealth)
	self.phase:Configure(phaseCount, thresholds)
	local phase = model:GetAttribute("BossPhase")
	self.phase:SetPhase(if type(phase) == "number" then math.clamp(phase, 1, phaseCount) else 1, false)
	self.phase:SetThreat(model:GetAttribute("BossThreat"), false)
	self.status:Bind(model)

	-- Live data --------------------------------------------------------------
	local function onHealth()
		self.health:SetHealth(humanoid.Health, humanoid.MaxHealth)
	end
	table.insert(self.connections, humanoid.HealthChanged:Connect(onHealth))
	table.insert(self.connections, humanoid:GetPropertyChangedSignal("MaxHealth"):Connect(onHealth))
	local function onPoise()
		local poise, maxPoise = model:GetAttribute("Poise"), model:GetAttribute("MaxPoise")
		self.health:SetPoise(
			if type(poise) == "number"
					and type(maxPoise) == "number"
					and maxPoise > 0
				then poise / maxPoise
				else nil
		)
	end
	table.insert(self.connections, model:GetAttributeChangedSignal("Poise"):Connect(onPoise))
	table.insert(self.connections, model:GetAttributeChangedSignal("MaxPoise"):Connect(onPoise))
	onPoise()
	table.insert(
		self.connections,
		model:GetAttributeChangedSignal("BossThreat"):Connect(function()
			self.phase:SetThreat(model:GetAttribute("BossThreat"), true)
		end)
	)

	if not self.visible then
		self.visible = true
		self:_entrance(token)
	else
		self.health:FillUp(T.HealthFill * 0.5)
	end
	return true
end

function BossHUD.SetPhase(self: BossHUD, index: number, _name: string, total: number?, animate: boolean)
	if total and total >= 1 and math.floor(total) ~= self.phaseCount then
		self.phaseCount = math.floor(total)
		self.phase:Configure(self.phaseCount, nil)
	end
	self.phase:SetPhase(math.clamp(index, 1, self.phaseCount), animate)
	if animate and self.visible then
		self.health:Sweep(C.GoldBright, T.PhaseTransition)
		self.portrait:Pulse(C.GoldBright)
		self.nameScale.Scale = 1.12
		Kit.tween(self.nameScale, Kit.info(T.PhaseTransition * 0.6, Enum.EasingStyle.Back), { Scale = 1 })
	end
end

-- Boss fell: bar drains, portrait greys out and is stamped. Stays on screen
-- until Hide (EncounterController hides it after the defeat sequence).
function BossHUD.Defeated(self: BossHUD)
	if not self.visible then
		return
	end
	self:_disconnect() -- later health changes (corpse, respawn) are ignored
	self.status:Unbind()
	self.health:Drain(T.Defeat * 0.5)
	self.portrait:Defeat(T.Defeat * 0.6)
	self.phase:Burst(C.Defeat)
	Kit.tween(self.name, Kit.info(T.Defeat * 0.6), { TextColor3 = Color3.fromRGB(150, 150, 150) })
end

function BossHUD.Hide(self: BossHUD)
	self.token += 1
	local token = self.token
	self:_disconnect()
	self.status:Unbind()
	if not self.visible then
		self.Root.Visible = false
		return
	end
	self.visible = false
	self.health:SetGlowVisible(false)
	self.fader:Set(1, Kit.info(T.Exit, Enum.EasingStyle.Quad, Enum.EasingDirection.In))
	Kit.tween(self.main, Kit.info(T.Exit, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
		Position = UDim2.fromOffset(0, -22),
	})
	task.delay(T.Exit, function()
		if token == self.token then
			self.Root.Visible = false
			self.name.TextColor3 = Color3.new(1, 1, 1)
			self.portrait:Reset()
		end
	end)
end

function BossHUD.IsVisible(self: BossHUD): boolean
	return self.visible
end

return BossHUD
