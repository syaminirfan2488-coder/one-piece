--[[
	UIController
	Builds and drives the HUD entirely from code (no hand-placed GUIs needed):

	  MainHUD        player panel (level, HP, energy, EXP, coins), guard meter,
	                 action/skill bar (PC/gamepad), combo counter, counter
	                 prompt, toasts, screen flash
	  QuestUI        quest tracker (stage n/N + objective), NPC dialogue box
	  BossUI         boss name, title, health bar with phase markers, poise
	                 (stagger) bar, phase label; banners; reward screen
	  MobileControls touch buttons, laid out around Roblox's own jump button

	Everything uses scale/UIScale so it adapts to any resolution and aspect.
	Visual language: dark navy panels, gold accents (Shared/Config/Theme).
]]

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local BossConfig = require(ReplicatedStorage.Shared.Config.BossConfig)
local Net = require(ReplicatedStorage.Shared.Utilities.Net)
local Theme = require(ReplicatedStorage.Shared.Config.Theme)
local Time = require(ReplicatedStorage.Shared.Utilities.Time)

local InputController = require(script.Parent.InputController)
local MovementController = require(script.Parent.MovementController)

local UIController = {}

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui
local camera = workspace.CurrentCamera

local refs: { [string]: any } = {}
local cooldownWidgets: { [string]: { { overlay: Frame, label: TextLabel } } } = {}
local cooldownTokens: { [string]: number } = {}
local comboCount, comboToken = 0, 0

-- Tiny element builder ----------------------------------------------------

local function create(className: string, props: { [string]: any }, children: { Instance }?): any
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

local function corner(radius: UDim?): UICorner
	return create("UICorner", { CornerRadius = radius or Theme.Corner })
end

local function stroke(color: Color3?, thickness: number?, transparency: number?): UIStroke
	return create("UIStroke", {
		Color = color or Theme.Gold,
		Thickness = thickness or 1.5,
		Transparency = transparency or 0.35,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
end

local function panel(props: { [string]: any }): Frame
	props.BackgroundColor3 = props.BackgroundColor3 or Theme.Navy
	props.BackgroundTransparency = props.BackgroundTransparency or Theme.NavyTransparency
	props.BorderSizePixel = 0
	return create("Frame", props, { corner(), stroke() })
end

local function label(props: { [string]: any }): TextLabel
	props.BackgroundTransparency = 1
	props.TextColor3 = props.TextColor3 or Theme.Text
	props.Font = props.Font or Theme.Font
	props.TextXAlignment = props.TextXAlignment or Enum.TextXAlignment.Left
	return create("TextLabel", props)
end

local function bar(
	parent: Instance,
	name: string,
	position: UDim2,
	size: UDim2,
	color: Color3,
	lagColor: Color3?
)
	local back = create("Frame", {
		Name = name,
		Position = position,
		Size = size,
		BackgroundColor3 = Theme.NavyLight,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		Parent = parent,
	}, { corner(UDim.new(0, 3)) })
	local lag = nil
	if lagColor then
		lag = create("Frame", {
			Name = "Lag",
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = lagColor,
			BorderSizePixel = 0,
			Parent = back,
		}, { corner(UDim.new(0, 3)) })
	end
	local fill = create("Frame", {
		Name = "Fill",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		Parent = back,
	}, {
		corner(UDim.new(0, 3)),
		create("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0),
				NumberSequenceKeypoint.new(1, 0.15),
			}),
			Rotation = 90,
		}),
	})
	return back, fill, lag
end

local function screenGui(name: string, order: number): ScreenGui
	return create("ScreenGui", {
		Name = name,
		ResetOnSpawn = false,
		IgnoreGuiInset = false,
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = order,
		Parent = playerGui,
	})
end

local function attachScale(gui: ScreenGui)
	local scale = create("UIScale", { Parent = gui })
	local function update()
		local size = camera.ViewportSize
		scale.Scale = math.clamp(math.min(size.X / 1280, size.Y / 720), 0.62, 1.3)
	end
	camera:GetPropertyChangedSignal("ViewportSize"):Connect(update)
	update()
end

-- Player panel -------------------------------------------------------------

local function buildPlayerPanel(gui: ScreenGui)
	local root = panel({
		Name = "PlayerPanel",
		Position = UDim2.fromOffset(16, 12),
		Size = UDim2.fromOffset(318, 96),
		Parent = gui,
	})

	local badge = create("Frame", {
		Name = "LevelBadge",
		Position = UDim2.fromOffset(10, 14),
		Size = UDim2.fromOffset(62, 62),
		BackgroundColor3 = Theme.NavyLight,
		Parent = root,
	}, { corner(UDim.new(1, 0)), stroke(Theme.Gold, 2, 0) })
	label({
		Text = "LV",
		Size = UDim2.new(1, 0, 0, 14),
		Position = UDim2.fromOffset(0, 9),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = Theme.Gold,
		TextSize = 12,
		Font = Theme.FontBold,
		Parent = badge,
	})
	refs.Level = label({
		Text = "1",
		Size = UDim2.new(1, 0, 0, 30),
		Position = UDim2.fromOffset(0, 22),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextSize = 26,
		Font = Theme.FontDisplay,
		Parent = badge,
	})

	label({
		Text = player.DisplayName,
		Position = UDim2.fromOffset(84, 8),
		Size = UDim2.fromOffset(150, 18),
		TextSize = 15,
		Font = Theme.FontBold,
		Parent = root,
	})
	refs.Coins = label({
		Text = "0 coins",
		Position = UDim2.fromOffset(200, 8),
		Size = UDim2.fromOffset(104, 18),
		TextSize = 13,
		TextColor3 = Theme.GoldBright,
		TextXAlignment = Enum.TextXAlignment.Right,
		Parent = root,
	})

	local _, hpFill, hpLag = bar(
		root,
		"Health",
		UDim2.fromOffset(84, 30),
		UDim2.fromOffset(222, 16),
		Theme.Health,
		Theme.HealthLag
	)
	refs.HealthFill, refs.HealthLag = hpFill, hpLag
	refs.HealthText = label({
		Text = "100 / 100",
		Position = UDim2.fromOffset(84, 30),
		Size = UDim2.fromOffset(222, 16),
		TextSize = 12,
		Font = Theme.FontBold,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 3,
		Parent = root,
	})

	local _, energyFill =
		bar(root, "Energy", UDim2.fromOffset(84, 52), UDim2.fromOffset(222, 9), Theme.Energy)
	refs.EnergyFill = energyFill

	local _, expFill = bar(root, "Exp", UDim2.fromOffset(84, 70), UDim2.fromOffset(222, 5), Theme.Exp)
	refs.ExpFill = expFill
	refs.ExpText = label({
		Text = "0 / 100 EXP",
		Position = UDim2.fromOffset(84, 77),
		Size = UDim2.fromOffset(222, 14),
		TextSize = 11,
		TextColor3 = Theme.TextDim,
		TextXAlignment = Enum.TextXAlignment.Right,
		Parent = root,
	})
end

local function buildGuardMeter(gui: ScreenGui)
	local holder = create("Frame", {
		Name = "Guard",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -150),
		Size = UDim2.fromOffset(180, 22),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = gui,
	})
	label({
		Text = "GUARD",
		Size = UDim2.new(1, 0, 0, 12),
		TextSize = 11,
		Font = Theme.FontBold,
		TextColor3 = Theme.Guard,
		TextXAlignment = Enum.TextXAlignment.Center,
		Parent = holder,
	})
	local _, fill = bar(holder, "Bar", UDim2.fromOffset(0, 14), UDim2.new(1, 0, 0, 6), Theme.Guard)
	refs.Guard, refs.GuardFill = holder, fill
end

-- Action / skill bar -------------------------------------------------------

local function actionSlot(
	parent: Instance,
	action: string,
	key: string,
	title: string,
	order: number,
	locked: boolean?
)
	local slot = panel({
		Name = action,
		Size = UDim2.fromOffset(58, 58),
		LayoutOrder = order,
		Parent = parent,
	})
	label({
		Text = title,
		Size = UDim2.new(1, -6, 0, 14),
		Position = UDim2.new(0, 3, 1, -18),
		TextSize = 11,
		Font = Theme.FontBold,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = if locked then Theme.TextDim else Theme.Text,
		Parent = slot,
	})
	label({
		Text = key,
		Size = UDim2.fromOffset(18, 16),
		Position = UDim2.fromOffset(4, 2),
		TextSize = 12,
		Font = Theme.FontBold,
		TextColor3 = Theme.Gold,
		Parent = slot,
	})
	if locked then
		label({
			Text = "LOCKED",
			Size = UDim2.new(1, 0, 0, 14),
			Position = UDim2.fromOffset(0, 20),
			TextSize = 9,
			TextColor3 = Theme.TextDim,
			TextXAlignment = Enum.TextXAlignment.Center,
			Parent = slot,
		})
	end
	local overlay = create("Frame", {
		Name = "Cooldown",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.fromScale(1, 0),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
		ZIndex = 4,
		Parent = slot,
	}, { corner() })
	local text = label({
		Name = "CooldownText",
		Size = UDim2.fromScale(1, 1),
		Text = "",
		TextSize = 18,
		Font = Theme.FontDisplay,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 5,
		Parent = slot,
	})
	cooldownWidgets[action] = cooldownWidgets[action] or {}
	table.insert(cooldownWidgets[action], { overlay = overlay, label = text })
end

local function buildActionBar(gui: ScreenGui)
	local holder = create("Frame", {
		Name = "ActionBar",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -16),
		Size = UDim2.fromOffset(470, 58),
		BackgroundTransparency = 1,
		Parent = gui,
	}, {
		create("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			Padding = UDim.new(0, 8),
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	actionSlot(holder, "Dodge", "Q", "Dodge", 1)
	actionSlot(holder, "Heavy", "R", "Heavy", 2)
	create(
		"Frame",
		{ Size = UDim2.fromOffset(14, 58), BackgroundTransparency = 1, LayoutOrder = 3, Parent = holder }
	)
	for index, key in { "Z", "X", "C", "V" } do
		actionSlot(holder, "Skill" .. index, key, "Skill " .. index, 3 + index, true)
	end
	refs.ActionBar = holder
end

-- Quest / boss / combat feedback ----------------------------------------

local function buildQuestTracker(gui: ScreenGui)
	local root = panel({
		Name = "QuestTracker",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0, 12),
		Size = UDim2.fromOffset(270, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Parent = gui,
	})
	create("UIPadding", {
		PaddingTop = UDim.new(0, 10),
		PaddingBottom = UDim.new(0, 10),
		PaddingLeft = UDim.new(0, 12),
		PaddingRight = UDim.new(0, 12),
		Parent = root,
	})
	create(
		"UIListLayout",
		{ Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder, Parent = root }
	)
	refs.QuestTitle = label({
		Text = "QUEST",
		Size = UDim2.new(1, 0, 0, 16),
		TextSize = 13,
		Font = Theme.FontBold,
		TextColor3 = Theme.Gold,
		LayoutOrder = 1,
		Parent = root,
	})
	refs.QuestBody = label({
		Text = "Explore the island. Practise on the training dummies.",
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextWrapped = true,
		TextSize = 13,
		TextColor3 = Theme.TextDim,
		LayoutOrder = 2,
		Parent = root,
	})
end

-- NPC dialogue: top-centre so it never covers the touch controls or thumbstick.
local function buildDialogue(gui: ScreenGui)
	local root = panel({
		Name = "Dialogue",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 96),
		Size = UDim2.fromOffset(540, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Visible = false,
		Parent = gui,
	})
	create("UIPadding", {
		PaddingTop = UDim.new(0, 12),
		PaddingBottom = UDim.new(0, 12),
		PaddingLeft = UDim.new(0, 16),
		PaddingRight = UDim.new(0, 16),
		Parent = root,
	})
	create(
		"UIListLayout",
		{ Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, Parent = root }
	)
	refs.DialogueSpeaker = label({
		Text = "",
		Size = UDim2.new(1, 0, 0, 18),
		TextSize = 16,
		Font = Theme.FontDisplay,
		TextColor3 = Theme.GoldBright,
		LayoutOrder = 1,
		Parent = root,
	})
	refs.DialogueText = label({
		Text = "",
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextWrapped = true,
		TextSize = 17,
		LayoutOrder = 2,
		Parent = root,
	})
	refs.DialogueHint = label({
		Text = "Tap / click to continue",
		Size = UDim2.new(1, 0, 0, 14),
		TextSize = 12,
		TextColor3 = Theme.TextDim,
		TextXAlignment = Enum.TextXAlignment.Right,
		LayoutOrder = 3,
		Parent = root,
	})
	-- Whole box is the "next" button (big target for thumbs).
	refs.DialogueButton = create("TextButton", {
		Name = "Next",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		ZIndex = 5,
		Parent = root,
	})
	refs.Dialogue = root
end

local function buildBossBar(gui: ScreenGui)
	local root = create("Frame", {
		Name = "BossBar",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 14),
		Size = UDim2.fromOffset(540, 64),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = gui,
	})
	refs.BossName = label({
		Text = "",
		Size = UDim2.new(1, 0, 0, 18),
		TextSize = 16,
		Font = Theme.FontDisplay,
		TextColor3 = Theme.GoldBright,
		TextXAlignment = Enum.TextXAlignment.Center,
		Parent = root,
	})
	local back, fill, lag =
		bar(root, "Health", UDim2.fromOffset(0, 22), UDim2.new(1, 0, 0, 14), Theme.Boss, Theme.HealthLag)
	back:FindFirstChildOfClass("UICorner"):Destroy()
	stroke(Theme.Gold, 1.5, 0.2).Parent = back
	refs.BossBar, refs.BossFill, refs.BossLag = root, fill, lag

	-- Phase thresholds as gold ticks on the health bar.
	for _, phase in BossConfig.Phases do
		if phase.HealthAbove > 0 then
			create("Frame", {
				Name = "PhaseTick",
				AnchorPoint = Vector2.new(0.5, 0),
				Position = UDim2.fromScale(phase.HealthAbove, 0),
				Size = UDim2.new(0, 2, 1, 0),
				BackgroundColor3 = Theme.GoldBright,
				BorderSizePixel = 0,
				ZIndex = 3,
				Parent = back,
			})
		end
	end

	-- Poise: when it empties the boss staggers.
	local _, poiseFill =
		bar(root, "Poise", UDim2.fromOffset(120, 40), UDim2.new(1, -240, 0, 5), Theme.GoldBright)
	refs.BossPoise = poiseFill
	refs.BossPhase = label({
		Text = "",
		Position = UDim2.fromOffset(0, 47),
		Size = UDim2.new(0.5, 0, 0, 14),
		TextSize = 12,
		Font = Theme.FontBold,
		TextColor3 = Theme.Gold,
		Parent = root,
	})
	refs.BossTitle = label({
		Text = "",
		Position = UDim2.new(0.5, 0, 0, 47),
		Size = UDim2.new(0.5, 0, 0, 14),
		TextSize = 12,
		TextColor3 = Theme.TextDim,
		TextXAlignment = Enum.TextXAlignment.Right,
		Parent = root,
	})

	refs.Banner = label({
		Name = "Banner",
		Text = "",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.3),
		Size = UDim2.fromOffset(800, 60),
		TextSize = 44,
		Font = Theme.FontDisplay,
		TextColor3 = Theme.GoldBright,
		TextStrokeTransparency = 0.3,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
		Parent = gui,
	})
	refs.BannerSub = label({
		Name = "BannerSub",
		Text = "",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0.3, 30),
		Size = UDim2.fromOffset(800, 24),
		TextSize = 18,
		Font = Theme.FontBold,
		TextStrokeTransparency = 0.5,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
		Parent = gui,
	})
end

-- Victory / reward panel (boss). Closes on the button or after a while.
local function buildRewardPanel(gui: ScreenGui)
	local root = panel({
		Name = "RewardPanel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(380, 230),
		Visible = false,
		Parent = gui,
	})
	refs.RewardTitle = label({
		Text = "VICTORY",
		Position = UDim2.fromOffset(0, 18),
		Size = UDim2.new(1, 0, 0, 34),
		TextSize = 32,
		Font = Theme.FontDisplay,
		TextColor3 = Theme.GoldBright,
		TextXAlignment = Enum.TextXAlignment.Center,
		Parent = root,
	})
	refs.RewardName = label({
		Text = "",
		Position = UDim2.fromOffset(0, 54),
		Size = UDim2.new(1, 0, 0, 18),
		TextSize = 14,
		TextColor3 = Theme.TextDim,
		TextXAlignment = Enum.TextXAlignment.Center,
		Parent = root,
	})
	refs.RewardLines = label({
		Text = "",
		Position = UDim2.fromOffset(0, 84),
		Size = UDim2.new(1, 0, 0, 80),
		TextSize = 20,
		Font = Theme.FontBold,
		RichText = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextXAlignment = Enum.TextXAlignment.Center,
		Parent = root,
	})
	local button = create("TextButton", {
		Name = "Continue",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -16),
		Size = UDim2.fromOffset(160, 38),
		BackgroundColor3 = Theme.Gold,
		Text = "CONTINUE",
		TextColor3 = Theme.Navy,
		TextSize = 16,
		Font = Theme.FontDisplay,
		AutoButtonColor = true,
		Parent = root,
	}, { corner() })
	button.Activated:Connect(function()
		root.Visible = false
	end)
	refs.RewardPanel = root
end

local function buildFeedback(gui: ScreenGui)
	local combo = create("Frame", {
		Name = "Combo",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -40, 0.45, 0),
		Size = UDim2.fromOffset(160, 70),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = gui,
	})
	refs.ComboNumber = label({
		Text = "0",
		Size = UDim2.new(1, 0, 0, 48),
		TextSize = 48,
		Font = Theme.FontDisplay,
		TextColor3 = Theme.GoldBright,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextStrokeTransparency = 0.4,
		Parent = combo,
	})
	label({
		Text = "HITS",
		Position = UDim2.fromOffset(0, 48),
		Size = UDim2.new(1, 0, 0, 18),
		TextSize = 16,
		Font = Theme.FontBold,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextStrokeTransparency = 0.4,
		Parent = combo,
	})
	refs.ComboScale = create("UIScale", { Parent = combo })
	refs.Combo = combo

	refs.CounterPrompt = label({
		Name = "CounterPrompt",
		Text = "COUNTER!",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.62),
		Size = UDim2.fromOffset(300, 40),
		TextSize = 32,
		Font = Theme.FontDisplay,
		TextColor3 = Color3.fromRGB(120, 240, 255),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextStrokeTransparency = 0.3,
		Visible = false,
		Parent = gui,
	})

	refs.Toasts = create("Frame", {
		Name = "Toasts",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 70),
		Size = UDim2.fromOffset(420, 200),
		BackgroundTransparency = 1,
		Parent = gui,
	}, {
		create("UIListLayout", {
			Padding = UDim.new(0, 6),
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
end

local function buildFlash()
	local gui = create("ScreenGui", {
		Name = "ScreenFlash",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 20,
		Parent = playerGui,
	})
	refs.Flash = create("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Parent = gui,
	})
end

-- Mobile controls ----------------------------------------------------------

-- [action] = { text, x, y, size } in units of the jump button's size, relative
-- to the jump button's centre. Checked to never overlap each other or it.
local MOBILE_LAYOUT = {
	{ action = "M1", text = "ATTACK", x = -1.25, y = 0.1, size = 1.05 },
	{ action = "Heavy", text = "HEAVY", x = -1.0, y = -1.05, size = 0.7 },
	{ action = "Block", text = "BLOCK", x = -2.25, y = 0.25, size = 0.7 },
	{ action = "Dodge", text = "DODGE", x = 0, y = -1.1, size = 0.7 },
	{ action = "Sprint", text = "RUN", x = -2.1, y = -0.75, size = 0.6, toggle = true },
	{ action = "LockOn", text = "LOCK", x = 0, y = -1.95, size = 0.55 },
	{ action = "Skill1", text = "Z", x = -2.9, y = -1.95, size = 0.55 },
	{ action = "Skill2", text = "X", x = -2.25, y = -1.95, size = 0.55 },
	{ action = "Skill3", text = "C", x = -1.6, y = -1.95, size = 0.55 },
	{ action = "Skill4", text = "V", x = -0.95, y = -1.95, size = 0.55 },
}

local function jumpButtonGeometry(gui: ScreenGui): (Vector2, number)
	local touchGui = playerGui:FindFirstChild("TouchGui")
	local frame = touchGui and touchGui:FindFirstChild("TouchControlFrame")
	local jump = frame and frame:FindFirstChild("JumpButton")
	if jump and jump:IsA("GuiObject") and jump.AbsoluteSize.X > 0 then
		local centre = jump.AbsolutePosition + jump.AbsoluteSize / 2 - gui.AbsolutePosition
		return centre, jump.AbsoluteSize.X
	end
	-- Fallback mirrors Roblox's default touch layout.
	local size = gui.AbsoluteSize
	local small = math.min(size.X, size.Y) <= 500
	local jumpSize = if small then 70 else 120
	local offset = if small then Vector2.new(95, 90) else Vector2.new(170, 210)
	return Vector2.new(size.X - offset.X + jumpSize / 2, size.Y - offset.Y + jumpSize / 2), jumpSize
end

local function buildMobileControls()
	local gui = create("ScreenGui", {
		Name = "MobileControls",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 5,
		Parent = playerGui,
	})
	-- Match the TouchGui's coordinate space so positions line up with the jump button.
	local touchGui = playerGui:WaitForChild("TouchGui", 5)
	if touchGui and touchGui:IsA("ScreenGui") then
		gui.IgnoreGuiInset = touchGui.IgnoreGuiInset
		gui.ScreenInsets = touchGui.ScreenInsets
	end

	local buttons = {}
	for _, spec in MOBILE_LAYOUT do
		local button = create("TextButton", {
			Name = spec.action,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Text = "",
			AutoButtonColor = false,
			BackgroundColor3 = Theme.Navy,
			BackgroundTransparency = 0.25,
			Parent = gui,
		}, { corner(UDim.new(1, 0)), stroke(Theme.Gold, 2, 0.15) })
		local text = label({
			Text = spec.text,
			Size = UDim2.fromScale(1, 1),
			TextScaled = true,
			Font = Theme.FontBold,
			TextXAlignment = Enum.TextXAlignment.Center,
			Parent = button,
		})
		create("UITextSizeConstraint", { MaxTextSize = 18, MinTextSize = 8, Parent = text })
		create("UIPadding", {
			PaddingLeft = UDim.new(0.15, 0),
			PaddingRight = UDim.new(0.15, 0),
			Parent = button,
		})

		local overlay = create("Frame", {
			Name = "Cooldown",
			Size = UDim2.fromScale(1, 1),
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			BackgroundColor3 = Color3.new(0, 0, 0),
			BackgroundTransparency = 0.4,
			BorderSizePixel = 0,
			Visible = false,
			ZIndex = 3,
			Parent = button,
		}, { corner(UDim.new(1, 0)) })
		local cdText = label({
			Text = "",
			Size = UDim2.fromScale(1, 1),
			TextScaled = true,
			Font = Theme.FontDisplay,
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 4,
			Parent = button,
		})
		cooldownWidgets[spec.action] = cooldownWidgets[spec.action] or {}
		table.insert(cooldownWidgets[spec.action], { overlay = overlay, label = cdText })

		button.InputBegan:Connect(function(input)
			if input.UserInputType ~= Enum.UserInputType.Touch then
				return
			end
			button.BackgroundColor3 = Theme.NavyLight
			if spec.toggle then
				MovementController:ToggleSprint()
				local on = button:GetAttribute("On") ~= true
				button:SetAttribute("On", on)
				text.TextColor3 = if on then Theme.GoldBright else Theme.Text
			else
				InputController:Press(spec.action)
			end
		end)
		button.InputEnded:Connect(function(input)
			if input.UserInputType ~= Enum.UserInputType.Touch then
				return
			end
			button.BackgroundColor3 = Theme.Navy
			if not spec.toggle then
				InputController:Release(spec.action)
			end
		end)
		table.insert(buttons, { button = button, spec = spec })
	end

	local function layout()
		local centre, jumpSize = jumpButtonGeometry(gui)
		for _, entry in buttons do
			local spec = entry.spec
			local diameter = math.floor(jumpSize * spec.size)
			entry.button.Size = UDim2.fromOffset(diameter, diameter)
			entry.button.Position =
				UDim2.fromOffset(centre.X + spec.x * jumpSize, centre.Y + spec.y * jumpSize)
		end
	end
	camera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
		task.defer(layout)
	end)
	task.defer(layout)
	task.delay(1, layout) -- the TouchGui may finish its own layout a moment later
	refs.Mobile = gui
end

-- Bindings ---------------------------------------------------------------

local function bindHealth(character: Model)
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	local lagToken = 0
	local function update()
		local ratio = math.clamp(humanoid.Health / math.max(humanoid.MaxHealth, 1), 0, 1)
		refs.HealthText.Text = `{math.ceil(humanoid.Health)} / {math.floor(humanoid.MaxHealth)}`
		TweenService:Create(refs.HealthFill, Theme.TweenFast, { Size = UDim2.fromScale(ratio, 1) }):Play()
		lagToken += 1
		local token = lagToken
		task.delay(0.35, function()
			if token == lagToken then
				TweenService:Create(refs.HealthLag, Theme.TweenMedium, { Size = UDim2.fromScale(ratio, 1) })
					:Play()
			end
		end)
	end
	humanoid.HealthChanged:Connect(update)
	humanoid:GetPropertyChangedSignal("MaxHealth"):Connect(update)
	update()

	local function updateGuard()
		local guard = character:GetAttribute("Guard") or 100
		local blocking = character:GetAttribute("Blocking") == true
		refs.Guard.Visible = blocking or guard < 100
		refs.GuardFill.Size = UDim2.fromScale(math.clamp(guard / 100, 0, 1), 1)
	end
	character:GetAttributeChangedSignal("Guard"):Connect(updateGuard)
	character:GetAttributeChangedSignal("Blocking"):Connect(updateGuard)
	updateGuard()
end

local function bindPlayerAttributes()
	local function energy()
		local max = player:GetAttribute("MaxEnergy") or 100
		local value = player:GetAttribute("Energy") or max
		refs.EnergyFill.Size = UDim2.fromScale(math.clamp(value / math.max(max, 1), 0, 1), 1)
	end
	local function progress()
		local exp = player:GetAttribute("Exp") or 0
		local toNext = player:GetAttribute("ExpToNext") or 100
		refs.Level.Text = tostring(player:GetAttribute("Level") or 1)
		refs.ExpText.Text = `{exp} / {toNext} EXP`
		TweenService:Create(
			refs.ExpFill,
			Theme.TweenMedium,
			{ Size = UDim2.fromScale(math.clamp(exp / math.max(toNext, 1), 0, 1), 1) }
		):Play()
		refs.Coins.Text = `{player:GetAttribute("Coins") or 0} coins`
	end
	for _, name in { "Energy", "MaxEnergy" } do
		player:GetAttributeChangedSignal(name):Connect(energy)
	end
	for _, name in { "Level", "Exp", "ExpToNext", "Coins" } do
		player:GetAttributeChangedSignal(name):Connect(progress)
	end
	energy()
	progress()
end

local function applyPlatform(platform: string)
	local touch = platform == "Touch"
	if refs.ActionBar then
		refs.ActionBar.Visible = not touch
	end
	if touch and not refs.Mobile then
		buildMobileControls()
	end
	if refs.Mobile then
		refs.Mobile.Enabled = touch
	end
end

-- Public API ------------------------------------------------------------

function UIController:Notify(text: string, color: Color3?)
	local toast =
		panel({ Size = UDim2.fromOffset(0, 34), AutomaticSize = Enum.AutomaticSize.X, Parent = refs.Toasts })
	create("UIPadding", { PaddingLeft = UDim.new(0, 16), PaddingRight = UDim.new(0, 16), Parent = toast })
	local text_ = label({
		Text = text,
		Size = UDim2.fromScale(0, 1),
		AutomaticSize = Enum.AutomaticSize.X,
		TextSize = 15,
		Font = Theme.FontBold,
		TextColor3 = color or Theme.Text,
		Parent = toast,
	})
	toast.BackgroundTransparency = 1
	TweenService:Create(toast, Theme.TweenFast, { BackgroundTransparency = Theme.NavyTransparency }):Play()
	task.delay(2.6, function()
		TweenService:Create(toast, Theme.TweenMedium, { BackgroundTransparency = 1 }):Play()
		TweenService:Create(text_, Theme.TweenMedium, { TextTransparency = 1 }):Play()
		local s = toast:FindFirstChildOfClass("UIStroke")
		if s then
			TweenService:Create(s, Theme.TweenMedium, { Transparency = 1 }):Play()
		end
		task.wait(0.35)
		toast:Destroy()
	end)
end

function UIController:StartCooldown(action: string, duration: number)
	local widgets = cooldownWidgets[action]
	if not widgets or duration <= 0 then
		return
	end
	cooldownTokens[action] = (cooldownTokens[action] or 0) + 1
	local token = cooldownTokens[action]
	local finish = os.clock() + duration
	for _, widget in widgets do
		widget.overlay.Visible = true
		widget.overlay.Size = UDim2.fromScale(1, 1)
		TweenService:Create(
			widget.overlay,
			TweenInfo.new(duration, Enum.EasingStyle.Linear),
			{ Size = UDim2.fromScale(1, 0) }
		):Play()
	end
	task.spawn(function()
		while cooldownTokens[action] == token and os.clock() < finish do
			local remaining = finish - os.clock()
			for _, widget in widgets do
				widget.label.Text = if remaining >= 1
					then tostring(math.ceil(remaining))
					else string.format("%.1f", remaining)
			end
			task.wait(0.1)
		end
		if cooldownTokens[action] == token then
			for _, widget in widgets do
				widget.label.Text = ""
				widget.overlay.Visible = false
			end
		end
	end)
end

function UIController:RegisterComboHit()
	comboCount += 1
	comboToken += 1
	local token = comboToken
	refs.ComboNumber.Text = tostring(comboCount)
	refs.Combo.Visible = comboCount >= 2
	refs.ComboScale.Scale = 1.35
	TweenService:Create(refs.ComboScale, TweenInfo.new(0.15, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	task.delay(1.6, function()
		if token == comboToken then
			comboCount = 0
			refs.Combo.Visible = false
		end
	end)
end

function UIController:ShowCounterPrompt(untilServerTime: number)
	local prompt = refs.CounterPrompt
	prompt.Visible = true
	prompt.TextTransparency = 0
	local duration = math.max(0.1, untilServerTime - Time.now())
	task.delay(duration, function()
		prompt.Visible = false
	end)
end

function UIController:HideCounterPrompt()
	refs.CounterPrompt.Visible = false
end

function UIController:Flash(color: Color3, strength: number?)
	local flash = refs.Flash
	flash.BackgroundColor3 = color
	flash.BackgroundTransparency = 1 - (strength or 0.35)
	TweenService:Create(flash, TweenInfo.new(0.25, Enum.EasingStyle.Quad), { BackgroundTransparency = 1 })
		:Play()
end

function UIController:SetQuest(title: string?, body: string?)
	refs.QuestTitle.Text = string.upper(title or "QUEST")
	refs.QuestBody.Text = body or ""
end

-- Tracker for a quest view from the server; pulses gold when the objective changes.
function UIController:SetQuestProgress(
	title: string,
	objective: string,
	stage: number,
	stageCount: number,
	completed: boolean
)
	local header = if completed then `{title}  -  COMPLETE` else `{title}  {stage}/{stageCount}`
	local changed = refs.QuestBody.Text ~= objective
	self:SetQuest(header, objective)
	if changed then
		refs.QuestBody.TextColor3 = Theme.GoldBright
		TweenService:Create(refs.QuestBody, TweenInfo.new(1.2), { TextColor3 = Theme.TextDim }):Play()
	end
end

local dialogueToken = 0
-- Shows lines one at a time (typewriter). Tap/click advances; each line
-- also auto-advances so dialogue never blocks play.
function UIController:ShowDialogue(speaker: string, lines: { string })
	dialogueToken += 1
	local token = dialogueToken
	local root, text = refs.Dialogue, refs.DialogueText
	refs.DialogueSpeaker.Text = string.upper(speaker)
	root.Visible = true
	task.spawn(function()
		for index, line in lines do
			if token ~= dialogueToken then
				return
			end
			text.Text = line
			text.MaxVisibleGraphemes = 0
			refs.DialogueHint.Text = if index < #lines
				then "Tap / click to continue"
				else "Tap / click to close"
			local length = utf8.len(line) or #line
			local advanced = false
			local connection = refs.DialogueButton.Activated:Connect(function()
				if text.MaxVisibleGraphemes >= 0 and text.MaxVisibleGraphemes < length then
					text.MaxVisibleGraphemes = -1 -- first tap finishes the line
				else
					advanced = true
				end
			end)
			local started = os.clock()
			local deadline = started + 3 + length * 0.05
			while token == dialogueToken and not advanced and os.clock() < deadline do
				if text.MaxVisibleGraphemes >= 0 then
					local shown = math.floor((os.clock() - started) * 45)
					text.MaxVisibleGraphemes = if shown >= length then -1 else shown
				end
				task.wait()
			end
			connection:Disconnect()
		end
		if token == dialogueToken then
			root.Visible = false
		end
	end)
end

function UIController:HideDialogue()
	dialogueToken += 1
	refs.Dialogue.Visible = false
end

local bossConnections: { RBXScriptConnection } = {}
local bannerToken, rewardToken = 0, 0

local function clearBossConnections()
	for _, connection in bossConnections do
		connection:Disconnect()
	end
	table.clear(bossConnections)
end

function UIController:ShowBoss(model: Model, displayName: string, title: string?)
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end
	clearBossConnections()
	refs.BossName.Text = string.upper(displayName)
	refs.BossTitle.Text = title or ""
	refs.BossPhase.Text = ""
	refs.BossBar.Visible = true

	local function updatePoise()
		local poise, maxPoise = model:GetAttribute("Poise"), model:GetAttribute("MaxPoise")
		local ratio = if type(poise) == "number"
				and type(maxPoise) == "number"
				and maxPoise > 0
			then math.clamp(poise / maxPoise, 0, 1)
			else 0
		TweenService:Create(refs.BossPoise, Theme.TweenFast, { Size = UDim2.fromScale(ratio, 1) }):Play()
	end
	table.insert(bossConnections, model:GetAttributeChangedSignal("Poise"):Connect(updatePoise))
	table.insert(bossConnections, model:GetAttributeChangedSignal("MaxPoise"):Connect(updatePoise))
	updatePoise()
	local function update()
		local ratio = math.clamp(humanoid.Health / math.max(humanoid.MaxHealth, 1), 0, 1)
		TweenService:Create(refs.BossFill, Theme.TweenFast, { Size = UDim2.fromScale(ratio, 1) }):Play()
		TweenService:Create(
			refs.BossLag,
			TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, 0.3),
			{
				Size = UDim2.fromScale(ratio, 1),
			}
		):Play()
	end
	table.insert(bossConnections, humanoid.HealthChanged:Connect(update))
	update()
end

function UIController:SetBossPhase(index: number, name: string, total: number?)
	refs.BossPhase.Text = if total then `{string.upper(name)}  ({index}/{total})` else string.upper(name)
end

function UIController:HideBoss()
	clearBossConnections()
	refs.BossBar.Visible = false
end

-- Large centred announcement (boss name, phase change, defeat).
function UIController:Banner(text: string, subText: string?, color: Color3?, duration: number?)
	bannerToken += 1
	local token = bannerToken
	local banner, sub = refs.Banner, refs.BannerSub
	banner.Text = text
	banner.TextColor3 = color or Theme.GoldBright
	banner.TextTransparency = 1
	banner.Visible = true
	sub.Text = subText or ""
	sub.TextTransparency = 1
	sub.Visible = subText ~= nil
	TweenService:Create(banner, Theme.TweenMedium, { TextTransparency = 0 }):Play()
	TweenService:Create(sub, Theme.TweenMedium, { TextTransparency = 0 }):Play()
	task.delay(duration or 2.5, function()
		if token ~= bannerToken then
			return
		end
		TweenService:Create(banner, Theme.TweenMedium, { TextTransparency = 1 }):Play()
		TweenService:Create(sub, Theme.TweenMedium, { TextTransparency = 1 }):Play()
		task.wait(0.35)
		if token == bannerToken then
			banner.Visible = false
			sub.Visible = false
		end
	end)
end

export type RewardSummary = {
	kind: string, -- "Enemy" | "Boss" | "Quest"
	name: string,
	exp: number,
	coins: number,
	firstClear: boolean?,
	unlock: string?, -- power unlocked (quest)
}

function UIController:ShowReward(summary: RewardSummary)
	if summary.kind ~= "Boss" and summary.kind ~= "Quest" then
		self:Notify(`{summary.name} defeated   +{summary.exp} EXP   +{summary.coins} Coins`, Theme.GoldBright)
		return
	end
	rewardToken += 1
	local token = rewardToken
	local quest = summary.kind == "Quest"
	refs.RewardTitle.Text = if quest then "QUEST COMPLETE" else "VICTORY"
	refs.RewardName.Text = if quest then summary.name else `{summary.name} defeated`
	local lines = {
		`<font color="#DEB252">+{summary.exp}</font> EXP`,
		`<font color="#FFD678">+{summary.coins}</font> Coins`,
	}
	if summary.firstClear then
		table.insert(lines, `<font color="#78F0FF">FIRST CLEAR BONUS INCLUDED</font>`)
	end
	if summary.unlock then
		table.insert(lines, `<font color="#78F0FF">POWER AWAKENED: {string.upper(summary.unlock)}</font>`)
	end
	refs.RewardLines.Text = table.concat(lines, "\n")
	refs.RewardPanel.Visible = true
	self:Flash(Theme.Gold, 0.3)
	task.delay(10, function()
		if token == rewardToken then
			refs.RewardPanel.Visible = false
		end
	end)
end

function UIController:Init()
	local hud = screenGui("MainHUD", 1)
	attachScale(hud)
	buildPlayerPanel(hud)
	buildGuardMeter(hud)
	buildActionBar(hud)
	buildFeedback(hud)

	local questUI = screenGui("QuestUI", 2)
	attachScale(questUI)
	buildQuestTracker(questUI)
	buildDialogue(questUI)

	local bossUI = screenGui("BossUI", 3)
	attachScale(bossUI)
	buildBossBar(bossUI)
	buildRewardPanel(bossUI)

	buildFlash()
end

function UIController:Start()
	bindPlayerAttributes()
	if player.Character then
		task.spawn(bindHealth, player.Character)
	end
	player.CharacterAdded:Connect(bindHealth)

	applyPlatform(InputController:GetPlatform())
	InputController.PlatformChanged:Connect(applyPlatform)

	Net.UI.OnClientEvent:Connect(function(kind, ...)
		if kind == Net.UIEvents.Notify then
			local text = ...
			if type(text) == "string" then
				self:Notify(text)
			end
		elseif kind == Net.UIEvents.LevelUp then
			local level = ...
			self:Notify(`LEVEL UP!  Lv. {level}`, Theme.GoldBright)
			self:Flash(Theme.Gold, 0.25)
		end
	end)

	-- Opening the Roblox menu must not leave a button or key stuck down.
	GuiService.MenuOpened:Connect(function()
		InputController:ReleaseAll()
	end)
end

return UIController
