-- Boss HUD: number formatting, phase track, threat, status icons and the
-- responsive variant choice. The HUD widgets themselves need Studio.

local BossConfig = require(SHARED.Config.BossConfig)
local BossHUDConfig = require(SHARED.Config.BossHUDConfig)
local BossHUDModel = require(SHARED.UI.BossHUDModel)
local UIConfig = require(SHARED.Config.UIConfig)
local UILayout = require(SHARED.UI.UILayout)

describe("BossHUD numbers", function()
	it("formats large health values with separators", function()
		expectEqual(BossHUDModel.formatNumber(4875900), "4,875,900", "millions")
		expectEqual(BossHUDModel.formatNumber(5000000), "5,000,000", "round")
		expectEqual(BossHUDModel.formatNumber(999), "999", "hundreds")
		expectEqual(BossHUDModel.formatNumber(1000), "1,000", "thousand")
		expectEqual(BossHUDModel.formatNumber(123456789012), "123,456,789,012", "billions")
		expectEqual(BossHUDModel.formatNumber(0), "0", "zero")
		expectEqual(BossHUDModel.formatNumber(-5), "0", "negative")
		expectEqual(BossHUDModel.formatNumber(0 / 0), "0", "NaN")
	end)

	it("never shows a living boss at 0", function()
		expectEqual(BossHUDModel.formatNumber(0.4), "1", "fraction rounds up")
		expectEqual(BossHUDModel.formatNumber(2399.2), "2,400", "partial HP rounds up")
	end)

	it("abbreviates without overstating", function()
		expectEqual(BossHUDModel.abbreviate(4875900), "4.87M", "4.87M")
		expectEqual(BossHUDModel.abbreviate(5000000), "5M", "5M")
		expectEqual(BossHUDModel.abbreviate(12500), "12.5K", "12.5K")
		expectEqual(BossHUDModel.abbreviate(999999), "999K", "999K")
		expectEqual(BossHUDModel.abbreviate(2.5e9), "2.5B", "billions")
		expectEqual(BossHUDModel.abbreviate(950), "950", "small")
	end)

	it("formats current / max and clamps", function()
		expectEqual(BossHUDModel.formatHealth(4875900, 5000000), "4,875,900 / 5,000,000", "exact")
		expectEqual(BossHUDModel.formatHealth(4875900, 5000000, true), "4.87M / 5M", "compact")
		expectEqual(BossHUDModel.formatHealth(1830, 2400, true), "1,830 / 2,400", "compact small stays exact")
		expectEqual(BossHUDModel.formatHealth(3000, 2400), "2,400 / 2,400", "over max")
		expectEqual(BossHUDModel.formatHealth(-3, 2400), "0 / 2,400", "below zero")
	end)

	it("writes roman numerals", function()
		expectEqual(BossHUDModel.roman(1), "I", "1")
		expectEqual(BossHUDModel.roman(4), "IV", "4")
		expectEqual(BossHUDModel.roman(9), "IX", "9")
		expectEqual(BossHUDModel.roman(14), "XIV", "14")
	end)
end)

describe("BossHUD phases", function()
	it("parses valid thresholds only", function()
		local list = BossHUDModel.parseThresholds("0.66,0.33", 3)
		assert(list and #list == 2 and list[1] == 0.66 and list[2] == 0.33, "parsed")
		expectEqual(BossHUDModel.parseThresholds("0.66,0.33", 4), nil, "wrong count")
		expectEqual(BossHUDModel.parseThresholds("0.33,0.66", 3), nil, "not falling")
		expectEqual(BossHUDModel.parseThresholds("x,0.2", 3), nil, "not numbers")
		expectEqual(BossHUDModel.parseThresholds(nil, 3), nil, "missing")
		local none = BossHUDModel.parseThresholds("", 1)
		assert(none and #none == 0, "one phase has no thresholds")
	end)

	it("builds a track for any phase count", function()
		for count = 1, 6 do
			local segments = BossHUDModel.phaseSegments(count, nil)
			expectEqual(#segments, count, "segments")
			expectEqual(segments[1].from, 0, "starts at the left")
			assert(math.abs(segments[count].to - 1) < 1e-9, "ends at the right")
			for i = 2, count do
				assert(math.abs(segments[i].from - segments[i - 1].to) < 1e-9, "contiguous")
			end
		end
	end)

	it("sizes segments by the real health share of each phase", function()
		local thresholds = {}
		for i = 2, #BossConfig.Phases do
			table.insert(thresholds, BossConfig.Phases[i - 1].HealthAbove)
		end
		local segments = BossHUDModel.phaseSegments(#BossConfig.Phases, thresholds)
		assert(math.abs(segments[1].to - (1 - BossConfig.Phases[1].HealthAbove)) < 1e-9, "phase 1 width")
		assert(math.abs(segments[2].to - (1 - BossConfig.Phases[2].HealthAbove)) < 1e-9, "phase 2 width")
	end)

	it("clamps threat into the named range", function()
		local names = BossHUDConfig.ThreatNames
		local level, name = BossHUDModel.threat(4, names)
		expectEqual(level, 4, "level")
		expectEqual(name, names[4], "name")
		expectEqual((BossHUDModel.threat(99, names)), #names, "high clamp")
		expectEqual((BossHUDModel.threat(nil, names)), 1, "missing")
	end)

	it("has a valid threat for every boss phase", function()
		local threat = BossConfig.Presentation.ThreatByPhase
		expectEqual(#threat, #BossConfig.Phases, "one threat per phase")
		for _, value in threat do
			assert(value >= 1 and value <= #BossHUDConfig.ThreatNames, "threat out of range")
		end
	end)
end)

describe("BossHUD statuses", function()
	local defs = BossHUDConfig.Statuses
	local function find(states, id)
		for _, state in states do
			if state.id == id then
				return state
			end
		end
		error("no status " .. id)
	end

	it("reads only real attributes", function()
		local states = BossHUDModel.evaluateStatuses(defs, {}, 100)
		for _, state in states do
			assert(not state.active, state.id .. " active without data")
		end
	end)

	it("turns on from flags, deadlines and phase multipliers", function()
		local states = BossHUDModel.evaluateStatuses(defs, {
			Invulnerable = true,
			StunnedUntil = 102.5,
			Blocking = false,
			BossDamageMultiplier = 1.15,
			BossSpeedScale = 0.85,
		}, 100)
		assert(find(states, "Immune").active, "immune")
		local stagger = find(states, "Staggered")
		assert(stagger.active and math.abs(stagger.remaining - 2.5) < 1e-9, "stagger remaining")
		assert(not find(states, "Guarding").visible, "inactive transient hidden")
		expectEqual(find(states, "Fury").badge, "+15%", "fury badge")
		expectEqual(find(states, "Haste").badge, "+18%", "haste badge")
	end)

	it("shows always-on icons dimmed at baseline", function()
		local states =
			BossHUDModel.evaluateStatuses(defs, { BossDamageMultiplier = 1, BossSpeedScale = 1 }, 0)
		local fury = find(states, "Fury")
		assert(fury.visible and not fury.active, "fury dimmed")
		assert(not find(states, "Staggered").visible, "expired deadline hidden")
	end)

	it("shows stack counts", function()
		local states = BossHUDModel.evaluateStatuses(
			{ { Id = "Bleed", Attribute = "BleedUntil", Rule = "Deadline", StackAttribute = "BleedStacks" } },
			{ BleedUntil = 5, BleedStacks = 3 },
			1
		)
		expectEqual(states[1].badge, "x3", "stacks")
	end)

	it("defines every status completely", function()
		local rules = { Flag = true, Deadline = true, Above = true, Below = true }
		local seen = {}
		for _, def in defs do
			assert(not seen[def.Id], "duplicate " .. def.Id)
			seen[def.Id] = true
			assert(rules[def.Rule], def.Id .. " has an unknown rule")
			assert(type(def.Name) == "string" and type(def.Description) == "string", def.Id .. " text")
			assert(type(def.Image) == "string" and type(def.Glyph) == "string", def.Id .. " icon")
		end
	end)
end)

describe("BossHUD layout", function()
	it("matches the panel sizes the layout reserves", function()
		for name, variant in BossHUDConfig.Variants do
			local panel = UIConfig.Panels[name]
			assert(panel, "UIConfig.Panels has no " .. name)
			expectEqual(variant.Size[1], panel[1], name .. " width")
			expectEqual(variant.Size[2], panel[2], name .. " height")
		end
	end)

	local DESKTOP =
		{ { 1280, 720 }, { 1366, 710 }, { 1920, 1022 }, { 2560, 1382 }, { 1024, 710 }, { 800, 542 } }
	local TOUCH =
		{ { 667, 317 }, { 640, 302 }, { 750, 332 }, { 844, 390 }, { 800, 302 }, { 1024, 710 }, { 1366, 966 } }

	it("uses the full composition on common PC screens", function()
		for _, size in { { 1280, 720 }, { 1366, 710 }, { 1920, 1022 }, { 2560, 1382 } } do
			local layout = UILayout.compute(size[1], size[2], "KeyboardMouse")
			expectEqual(layout.variants.BossBar, "BossBar", `{size[1]}x{size[2]}`)
		end
	end)

	it("uses the compact HUD on phones", function()
		for _, size in { { 667, 317 }, { 844, 390 }, { 640, 302 } } do
			local layout = UILayout.compute(size[1], size[2], "Touch")
			expectEqual(layout.variants.BossBar, "BossBarCompact", `{size[1]}x{size[2]}`)
		end
	end)

	-- Effective scale of the HUD contents: the smallest text (12 base px in
	-- the compact HUD) must stay legible.
	local function hudScale(layout)
		local name = layout.variants.BossBar
		return layout.panels.BossBar.w / UIConfig.Panels[name][1]
	end

	it("keeps the HUD large enough to read on every screen", function()
		for _, size in DESKTOP do
			local layout = UILayout.compute(size[1], size[2], "KeyboardMouse")
			assert(hudScale(layout) >= 0.68, `desktop {size[1]}x{size[2]} scale {hudScale(layout)}`)
		end
		for _, size in TOUCH do
			local layout = UILayout.compute(size[1], size[2], "Touch")
			assert(hudScale(layout) >= 0.6, `touch {size[1]}x{size[2]} scale {hudScale(layout)}`)
		end
	end)

	it("keeps its aspect ratio", function()
		for _, size in TOUCH do
			local layout = UILayout.compute(size[1], size[2], "Touch")
			local r, base = layout.panels.BossBar, UIConfig.Panels[layout.variants.BossBar]
			assert(math.abs(r.w / r.h - base[1] / base[2]) < 1e-6, "aspect")
		end
	end)
end)
