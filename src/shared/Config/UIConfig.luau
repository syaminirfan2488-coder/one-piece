--[[
	UIConfig
	Tunables for the responsive HUD and touch controls. Sizes are "base"
	pixels at scale 1 (a 1280x720 safe area); UILayout turns them into
	screen pixels for the real viewport. Shared so tests can check layouts.
]]

local UIConfig = {
	-- Replace Roblox's default touch thumbstick/jump with our own joystick
	-- and jump button. If the PlayerModule can't be reached, the client falls
	-- back to Roblox's controls and hides ours (see TouchController).
	CustomJoystick = true,

	ReferenceWidth = 1280,
	ReferenceHeight = 720,
	Margin = 12, -- base px from the safe-area edge
	Gap = 8, -- base px between neighbouring elements

	-- HUD panel scale = min(w / 1280, h / 720) clamped into this range.
	DesktopScale = { Min = 0.7, Max = 1.6 },
	TouchScale = { Min = 0.62, Max = 1.0 },

	-- Base sizes. Reserved heights for auto-sized panels are their maximum.
	Panels = {
		PlayerPanel = { 318, 96 },
		QuestTracker = { 270, 110 },
		BossBar = { 600, 158 }, -- cinematic boss HUD (BossHUDConfig.Variants)
		BossBarCompact = { 440, 134 }, -- phones / narrow windows
		Dialogue = { 540, 130 },
		Toasts = { 420, 114 }, -- three toasts
		Banner = { 800, 84 },
		RewardPanel = { 380, 230 },
		Guard = { 180, 22 },
		Combo = { 160, 70 },
		CounterPrompt = { 300, 40 },
		ActionBar = { 470, 58 },
	},
	MinBossBarWidth = 300, -- base px; narrower and the top row is re-flowed
	-- The full boss HUD is used only if it gets at least this share of its
	-- base width; otherwise the compact variant is used.
	BossFullMinFit = 0.9,
	BossFullMinScale = 0.7, -- touch: below this the compact HUD reads better
	BossTouchCompactScale = 0.8, -- touch: compact HUD may grow to this if there is room
	BossTouchMinScale = 0.55, -- touch: smallest compact HUD tried in the top strip
	BossTouchMaxHeight = 0.3, -- touch: share of the screen height the boss HUD may take
	MinToastRows = 2,
	ToastRowHeight = 40,

	Touch = {
		MinTarget = 44, -- smallest touch button, in screen px (Apple HIG)
		MinPrimaryTarget = 64, -- the attack button
		ButtonGap = 4, -- smallest gap between two buttons, screen px
		MinCentreWidth = 200, -- screen px kept free between left column and buttons

		-- Button cluster (base px), anchored at the bottom-right safe corner.
		-- Attack sits AttackInset from both edges; the other buttons ride two
		-- rings around it. Angle 0 = straight left of Attack, 90 = straight up.
		ClusterScale = { Min = 0.8, Max = 1.25 },
		AttackInset = 64,
		AttackDiameter = 104,
		RingGap = 10,
		Ring1 = {
			Diameter = 66,
			Buttons = {
				{ Action = "Heavy", Angle = 0 },
				{ Action = "Block", Angle = 45 },
				{ Action = "Dodge", Angle = 90 },
			},
		},
		Ring2 = {
			Diameter = 54,
			Buttons = {
				{ Action = "Skill1", Angle = -9 },
				{ Action = "Skill2", Angle = 12.8 },
				{ Action = "Skill3", Angle = 34.6 },
				{ Action = "Skill4", Angle = 56.4 },
				{ Action = "LockOn", Angle = 78.2 },
				{ Action = "Jump", Angle = 100 },
			},
		},
		Labels = {
			M1 = "ATTACK",
			Heavy = "HEAVY",
			Block = "BLOCK",
			Dodge = "DODGE",
			LockOn = "LOCK",
			Jump = "JUMP",
			Skill1 = "1",
			Skill2 = "2",
			Skill3 = "3",
			Skill4 = "4",
		},
		-- Actions held while the finger stays down (others are taps).
		Hold = { M1 = true, Block = true },

		Joystick = {
			Radius = 58, -- base px, scaled with the button cluster
			KnobRadius = 26,
			DeadZone = 0.12, -- fraction of the radius ignored around the centre
			SprintThreshold = 0.92, -- push to the rim to sprint
			SprintRelease = 0.82, -- hysteresis so sprint doesn't flicker
			IdleTransparency = 0.55,
		},
	},
}

return table.freeze(UIConfig)
