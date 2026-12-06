--[[
	BossHUDConfig
	Look, layout and status-icon definitions for the cinematic boss HUD
	(client: Client/UI/BossHUD). Pure data, shared so the unit tests can
	check it.

	Nothing in here names a particular boss: name, title, level, type,
	portrait, phase count/thresholds and threat all come from the active
	boss (BossStart payload + attributes BossService puts on the boss model).
]]

local BossHUDConfig = {}

-- Palette: dark steel / deep navy panels, antique gold and silver trim,
-- red-orange health.
BossHUDConfig.Colors = {
	Panel = Color3.fromRGB(10, 16, 30),
	PanelLight = Color3.fromRGB(26, 36, 58),
	Steel = Color3.fromRGB(46, 54, 72),
	SteelDark = Color3.fromRGB(18, 22, 32),
	Gold = Color3.fromRGB(201, 160, 82),
	GoldBright = Color3.fromRGB(255, 220, 140),
	GoldDark = Color3.fromRGB(120, 88, 38),
	Silver = Color3.fromRGB(196, 204, 218),
	SilverDark = Color3.fromRGB(110, 118, 134),
	Text = Color3.fromRGB(244, 238, 226),
	TextDim = Color3.fromRGB(168, 170, 182),
	HealthHigh = Color3.fromRGB(255, 120, 52), -- left of the fill gradient
	HealthLow = Color3.fromRGB(196, 28, 36), -- right of the fill gradient
	HealthBack = Color3.fromRGB(28, 10, 14),
	Damage = Color3.fromRGB(255, 226, 170), -- delayed "chip" overlay
	Heal = Color3.fromRGB(150, 236, 160),
	Glow = Color3.fromRGB(255, 110, 50),
	Poise = Color3.fromRGB(255, 214, 120),
	BossBadge = Color3.fromRGB(150, 22, 30),
	Defeat = Color3.fromRGB(220, 40, 40),
}

-- Fonts: elegant serif for the boss name, numbers in a clean sans.
BossHUDConfig.Fonts = {
	Name = Enum.Font.Bodoni,
	Title = Enum.Font.Garamond,
	Numeral = Enum.Font.Bodoni,
	Label = Enum.Font.GothamBold,
	Number = Enum.Font.GothamBold,
}

-- Threat names, index = threat level.
BossHUDConfig.ThreatNames = { "LOW", "MODERATE", "HIGH", "SEVERE", "EXTREME" }

-- Number display: above this many characters the compact layout abbreviates
-- HP ("4.88M / 5M"); the full layout always shows the exact value.
BossHUDConfig.CompactAbbreviateAbove = 1_000_000

--[[
	Status icons. Every icon reads REAL replicated data on the boss model;
	none are decorative. Rules:
	  Flag      active while the boolean attribute is true
	  Deadline  active while the server-time attribute is in the future
	            (draws a cooldown sweep for the remaining time)
	  Above     active while the number attribute > Baseline; the badge shows
	            the percentage above it (e.g. damage multiplier 1.15 = "+15%")
	  Below     active while the number attribute < Baseline; badge shows how
	            much faster that makes it (windup 0.85 = "+18%")
	Fields: Id, Name, Description (tooltip), Attribute, Rule, Baseline?,
	  Image ("rbxassetid://..." or "" to use Glyph), Glyph, Color,
	  Kind ("Buff" | "Debuff" | "State"), AlwaysShow (show dimmed while
	  inactive), StackAttribute? (number attribute shown as a stack count).
]]
BossHUDConfig.Statuses = {
	{
		Id = "Immune",
		Name = "Immune",
		Description = "Ignores all damage while it roars or changes phase.",
		Attribute = "Invulnerable",
		Rule = "Flag",
		Image = "",
		Glyph = "◈",
		Color = Color3.fromRGB(150, 210, 255),
		Kind = "State",
		AlwaysShow = false,
	},
	{
		Id = "Staggered",
		Name = "Staggered",
		Description = "Poise broken - it cannot act. Punish it now!",
		Attribute = "StunnedUntil",
		Rule = "Deadline",
		Image = "",
		Glyph = "✕",
		Color = Color3.fromRGB(255, 214, 120),
		Kind = "Debuff",
		AlwaysShow = false,
	},
	{
		Id = "Guarding",
		Name = "Guarding",
		Description = "Blocking - frontal hits deal reduced damage.",
		Attribute = "Blocking",
		Rule = "Flag",
		Image = "",
		Glyph = "▣",
		Color = Color3.fromRGB(180, 200, 230),
		Kind = "State",
		AlwaysShow = false,
	},
	{
		Id = "Fury",
		Name = "Fury",
		Description = "Deals increased damage this phase.",
		Attribute = "BossDamageMultiplier",
		Rule = "Above",
		Baseline = 1,
		Image = "",
		Glyph = "▲",
		Color = Color3.fromRGB(255, 110, 60),
		Kind = "Buff",
		AlwaysShow = true,
	},
	{
		Id = "Haste",
		Name = "Haste",
		Description = "Attacks wind up faster this phase.",
		Attribute = "BossSpeedScale",
		Rule = "Below",
		Baseline = 1,
		Image = "",
		Glyph = "»",
		Color = Color3.fromRGB(120, 230, 255),
		Kind = "Buff",
		AlwaysShow = true,
	},
}

--[[
	Layout variants, in base pixels (UILayout picks one and scales it).
	"BossBar" is the full PC composition; "BossBarCompact" is the phone /
	narrow-window version (smaller portrait, no title row, bigger relative
	text). Sizes must match UIConfig.Panels (checked by tests).
]]
BossHUDConfig.Variants = {
	BossBar = {
		Size = { 600, 158 },
		Portrait = { 8, 20, 128 }, -- x, y, size
		LevelBadge = { 72, 6, 76, 24 }, -- centre x, y, w, h
		Info = { 150, 0, 446 }, -- x, y, w
		TypeRow = { 0, 20, 12 }, -- y, h, text size
		Name = { 20, 38, 36 }, -- y, h, max text size
		Separator = { 60, 10 },
		TitleRow = { 72, 18, 15 }, -- y, h, text size
		Status = "TypeRow", -- which row holds the status icons ("TypeRow" | "TitleRow")
		IconSize = 22,
		Health = { 96, 26, 15 }, -- y, h, text size
		Phase = { 140, 12, 36 }, -- track centre y, track h, medallion size
		ShowTitle = true,
		ShowThreatName = true,
		ShowStatusLabel = true,
		Abbreviate = false,
	},
	BossBarCompact = {
		Size = { 440, 134 },
		Portrait = { 4, 22, 96 },
		LevelBadge = { 52, 6, 66, 24 },
		Info = { 108, 0, 330 },
		TypeRow = { 0, 20, 13 },
		Name = { 19, 34, 32 },
		Separator = { 53, 6 },
		TitleRow = { 59, 24, 13 },
		Status = "TitleRow",
		IconSize = 24,
		Health = { 85, 26, 17 },
		Phase = { 121, 8, 26 },
		ShowTitle = false,
		ShowThreatName = false,
		ShowStatusLabel = false,
		Abbreviate = true,
	},
}

-- Animation timings (seconds).
BossHUDConfig.Timing = {
	Entrance = 0.55,
	PortraitReveal = 0.6,
	NameReveal = 0.7,
	HealthFill = 0.9,
	HealthDrop = 0.12, -- fill follows damage
	DamageHold = 0.45, -- chip overlay waits, then drains
	DamageDrain = 0.55,
	HealRise = 0.45,
	PhaseTransition = 0.8,
	Defeat = 2.4,
	Exit = 0.45,
	BigHit = 0.04, -- hits bigger than this share of max HP shake the bar
	LowHealth = 0.25, -- below this the glow pulses faster
	TooltipTouch = 2.2, -- how long a tapped tooltip stays
}

return table.freeze(BossHUDConfig)
