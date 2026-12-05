--[[
	Theme
	Visual language for all UI: dark navy panels, gold accents, clean type.
]]

local Theme = {
	Navy = Color3.fromRGB(12, 22, 38),
	NavyLight = Color3.fromRGB(24, 40, 64),
	NavyTransparency = 0.18,
	Gold = Color3.fromRGB(222, 178, 82),
	GoldBright = Color3.fromRGB(255, 214, 120),
	Text = Color3.fromRGB(238, 240, 245),
	TextDim = Color3.fromRGB(150, 162, 182),
	Health = Color3.fromRGB(214, 64, 70),
	HealthLag = Color3.fromRGB(255, 196, 120),
	Energy = Color3.fromRGB(70, 160, 240),
	Guard = Color3.fromRGB(180, 200, 230),
	Exp = Color3.fromRGB(222, 178, 82),
	Boss = Color3.fromRGB(190, 40, 48),

	Font = Enum.Font.GothamMedium,
	FontBold = Enum.Font.GothamBold,
	FontDisplay = Enum.Font.GothamBlack,

	Corner = UDim.new(0, 6),
	TweenFast = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	TweenMedium = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
}

-- Damage number colours by hit result.
Theme.DamageColors = {
	Hit = Color3.fromRGB(255, 255, 255),
	Heavy = Color3.fromRGB(255, 214, 120),
	Block = Color3.fromRGB(150, 190, 255),
	PerfectBlock = Color3.fromRGB(120, 240, 255),
	GuardBreak = Color3.fromRGB(255, 120, 90),
	Dodged = Color3.fromRGB(180, 180, 180),
}

return table.freeze(Theme)
