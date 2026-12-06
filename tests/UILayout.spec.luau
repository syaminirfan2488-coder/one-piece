-- Responsive HUD checks: every element on screen, nothing overlapping, touch
-- targets big enough, across phone, tablet, laptop and ultrawide sizes.
-- Sizes are safe areas (what the ScreenGui actually gets), so phones are
-- listed both with the top bar / notch removed and raw, to be safe.

local UILayout = require(SHARED.UI.UILayout)
local UIConfig = require(SHARED.Config.UIConfig)

local TOUCH_SIZES = {
	{ "iPhone SE (safe)", 667, 317 },
	{ "iPhone SE (raw)", 667, 375 },
	{ "iPhone 8 Plus (safe)", 736, 356 },
	{ "iPhone 14 (safe, notch)", 750, 332 },
	{ "iPhone 14 (raw)", 844, 390 },
	{ "iPhone 14 Pro Max (safe)", 838, 372 },
	{ "Android 800x360 (safe)", 800, 302 },
	{ "Android 800x360 (raw)", 800, 360 },
	{ "Android 640x360 (safe)", 640, 302 },
	{ "Android 915x412 (safe)", 915, 354 },
	{ "Android tablet 1280x800", 1280, 742 },
	{ "iPad 1024x768 (safe)", 1024, 710 },
	{ "iPad Pro 1366x1024 (safe)", 1366, 966 },
	{ "Touch laptop 1920x1080", 1920, 1022 },
}

local DESKTOP_SIZES = {
	{ "800x600 window", 800, 542 },
	{ "1024x768", 1024, 710 },
	{ "1280x720", 1280, 662 },
	{ "1280x720 (raw)", 1280, 720 },
	{ "1366x768", 1366, 710 },
	{ "1600x900", 1600, 842 },
	{ "1920x1080", 1920, 1022 },
	{ "2560x1440", 2560, 1382 },
	{ "3440x1440 ultrawide", 3440, 1382 },
	{ "Steam Deck 1280x800", 1280, 742 },
}

local function expectClean(layout)
	local problems = UILayout.validate(layout)
	if #problems > 0 then
		error(table.concat(problems, "\n        "), 2)
	end
end

describe("UILayout desktop", function()
	for _, platform in { "KeyboardMouse", "Gamepad" } do
		for _, size in DESKTOP_SIZES do
			it(`{platform} {size[1]} has no overlaps and stays on screen`, function()
				expectClean(UILayout.compute(size[2], size[3], platform))
			end)
		end
	end

	it("scales up on big screens and down on small ones, within limits", function()
		local small = UILayout.compute(800, 542, "KeyboardMouse").scale
		local ref = UILayout.compute(1280, 720, "KeyboardMouse").scale
		local big = UILayout.compute(2560, 1382, "KeyboardMouse").scale
		assert(small < ref and ref < big, "scale should grow with the screen")
		assert(small >= UIConfig.DesktopScale.Min and big <= UIConfig.DesktopScale.Max, "scale out of range")
		expectEqual(ref, 1, "1280x720 is the reference size")
	end)

	it("has no touch controls", function()
		local layout = UILayout.compute(1280, 720, "KeyboardMouse")
		expectEqual(next(layout.buttons), nil, "buttons")
		expectEqual(layout.joystick, nil, "joystick")
		assert(layout.panels.ActionBar, "desktop shows the action bar")
	end)

	it("keeps the boss bar readable when the top row is crowded", function()
		local layout = UILayout.compute(800, 542, "KeyboardMouse")
		assert(
			layout.panels.BossBar.w >= UIConfig.MinBossBarWidth * layout.scale,
			"boss bar too narrow: " .. layout.panels.BossBar.w
		)
	end)
end)

describe("UILayout touch", function()
	for _, size in TOUCH_SIZES do
		it(`{size[1]} has no overlaps, targets >= 44px`, function()
			expectClean(UILayout.compute(size[2], size[3], "Touch"))
		end)
	end

	it("provides every touch action", function()
		local layout = UILayout.compute(750, 332, "Touch")
		for _, action in
			{ "M1", "Heavy", "Block", "Dodge", "Jump", "LockOn", "Skill1", "Skill2", "Skill3", "Skill4" }
		do
			assert(layout.buttons[action], "missing button " .. action)
			assert(UIConfig.Touch.Labels[action], "missing label " .. action)
		end
		assert(layout.panels.ActionBar == nil, "touch hides the keyboard action bar")
	end)

	it("puts the attack button in the bottom-right thumb area", function()
		for _, size in TOUCH_SIZES do
			local layout = UILayout.compute(size[2], size[3], "Touch")
			local attack = layout.buttons.M1
			assert(attack.x + attack.w / 2 > size[2] * 0.8, size[1] .. ": attack too far left")
			assert(attack.y + attack.h / 2 > size[3] * 0.6, size[1] .. ": attack too high")
			for action, r in layout.buttons do
				if action ~= "M1" then
					assert(r.w < attack.w, size[1] .. ": attack must be the biggest button")
				end
			end
		end
	end)

	it("fits a joystick in the zone with its resting spot inside", function()
		for _, size in TOUCH_SIZES do
			local layout = UILayout.compute(size[2], size[3], "Touch")
			local j = layout.joystick
			local z = j.zone
			assert(
				j.home.x - j.radius >= z.x - 1e-6 and j.home.x + j.radius <= z.x + z.w + 1e-6,
				size[1] .. " x"
			)
			assert(
				j.home.y - j.radius >= z.y - 1e-6 and j.home.y + j.radius <= z.y + z.h + 1e-6,
				size[1] .. " y"
			)
			assert(j.knobRadius < j.radius, "knob smaller than base")
			assert(z.x + z.w <= size[2] * 0.45, size[1] .. ": joystick zone should stay on the left")
		end
	end)

	it("leaves room for at least two toasts and a usable centre column", function()
		for _, size in TOUCH_SIZES do
			local layout = UILayout.compute(size[2], size[3], "Touch")
			local s = layout.scale
			assert(
				layout.panels.Toasts.h >= UIConfig.MinToastRows * UIConfig.ToastRowHeight * s - 1e-6,
				size[1] .. ": toasts " .. layout.panels.Toasts.h
			)
			assert(
				layout.centre.w >= UIConfig.Touch.MinCentreWidth - 1e-6,
				size[1] .. ": centre column " .. layout.centre.w
			)
		end
	end)

	it("grows the controls on tablets but never past the cap", function()
		local phone = UILayout.compute(750, 332, "Touch").controlScale
		local tablet = UILayout.compute(1024, 710, "Touch").controlScale
		assert(tablet > phone, "tablet controls should be larger")
		assert(tablet <= UIConfig.Touch.ClusterScale.Max, "cap")
	end)
end)

describe("UILayout geometry helpers", function()
	it("detects rect and circle overlaps", function()
		local a = { x = 0, y = 0, w = 10, h = 10 }
		assert(UILayout.rectsOverlap(a, { x = 5, y = 5, w = 10, h = 10 }), "overlapping rects")
		assert(not UILayout.rectsOverlap(a, { x = 10, y = 0, w = 5, h = 5 }), "touching edges are fine")
		assert(UILayout.rectsOverlap(a, { x = 12, y = 0, w = 5, h = 5 }, 4), "gap counts")
		-- Circle in the corner square of a rect: bounding boxes overlap, circle doesn't.
		local circle = { x = 9, y = 9, w = 10, h = 10 }
		assert(not UILayout.circleRectOverlap(circle, { x = 0, y = 0, w = 10, h = 10 }), "corner miss")
		assert(UILayout.circleRectOverlap(circle, { x = 0, y = 10, w = 12, h = 5 }), "edge hit")
		assert(UILayout.circlesOverlap(circle, { x = 15, y = 9, w = 10, h = 10 }), "circles")
		assert(not UILayout.circlesOverlap(circle, { x = 20, y = 9, w = 10, h = 10 }), "circles apart")
	end)
end)
