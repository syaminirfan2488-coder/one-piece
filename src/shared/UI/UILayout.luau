--[[
	UILayout
	Pure layout maths for the HUD. Given the safe-area size in pixels and the
	input platform it returns one pixel rectangle for every HUD element, plus
	the touch buttons and joystick zone on touch devices. UIController applies
	the result; tests/UILayout.spec.luau checks it across many screen sizes.

	Rects are { x, y, w, h } from the top-left of the safe area. Touch buttons
	are round: their rect is the circle's bounding square.

	Desktop / gamepad
	  top row     PlayerPanel (left)  BossBar (centre)  QuestTracker (right)
	  under it    Toasts (centre)                       Combo (right, mid)
	  bottom      CounterPrompt > Dialogue > Guard > ActionBar (centre)

	Touch (landscape)
	  left column PlayerPanel, QuestTracker, then the joystick zone below
	  right       button cluster around ATTACK in the bottom-right corner,
	              Combo in the top-right corner above it
	  centre      BossBar, Dialogue, Toasts from the top; Guard and
	              CounterPrompt from the bottom; Banner/Reward float here
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UIConfig = require(ReplicatedStorage.Shared.Config.UIConfig)

export type Rect = { x: number, y: number, w: number, h: number }
export type Joystick = { zone: Rect, radius: number, knobRadius: number, home: { x: number, y: number } }
export type Layout = {
	width: number,
	height: number,
	platform: string,
	touch: boolean,
	scale: number,
	controlScale: number,
	panels: { [string]: Rect },
	buttons: { [string]: Rect },
	joystick: Joystick?,
	centre: Rect,
	-- Panels drawn with another base size than their own name, e.g.
	-- BossBar = "BossBarCompact" on phones.
	variants: { [string]: string },
}

local UILayout = {}

local function rect(x: number, y: number, w: number, h: number): Rect
	return { x = x, y = y, w = w, h = h }
end

local function base(name: string): (number, number)
	local size = UIConfig.Panels[name]
	return size[1], size[2]
end

function UILayout.panelScale(width: number, height: number, touch: boolean): number
	local range = if touch then UIConfig.TouchScale else UIConfig.DesktopScale
	local fit = math.min(width / UIConfig.ReferenceWidth, height / UIConfig.ReferenceHeight)
	return math.clamp(fit, range.Min, range.Max)
end

-- Boss HUD: the full composition when it fits at (nearly) full size, else the
-- compact one. Keeps the base aspect ratio so the HUD scales uniformly.
function UILayout.bossRect(available: number, s: number): (number, number, string)
	local fullW, fullH = base("BossBar")
	if available >= fullW * s * UIConfig.BossFullMinFit then
		local w = math.min(fullW * s, available)
		return w, fullH * w / fullW, "BossBar"
	end
	local compW, compH = base("BossBarCompact")
	local w = math.min(compW * s, available)
	return w, compH * w / compW, "BossBarCompact"
end

-- Touch button cluster -----------------------------------------------------

-- Circle centres (base px) relative to the Attack button's centre.
local function clusterOffsets(): { { action: string, dx: number, dy: number, d: number } }
	local T = UIConfig.Touch
	local attackR = T.AttackDiameter / 2
	local list = { { action = "M1", dx = 0, dy = 0, d = T.AttackDiameter } }
	local ring1R = attackR + T.RingGap + T.Ring1.Diameter / 2
	local ring2R = ring1R + T.Ring1.Diameter / 2 + T.RingGap + T.Ring2.Diameter / 2
	for _, ring in { { T.Ring1, ring1R }, { T.Ring2, ring2R } } do
		local spec, radius = ring[1], ring[2]
		for _, button in spec.Buttons do
			local angle = math.rad(button.Angle)
			table.insert(list, {
				action = button.Action,
				dx = -radius * math.cos(angle),
				dy = -radius * math.sin(angle),
				d = spec.Diameter,
			})
		end
	end
	return list
end

-- Extent of the cluster (base px) left of / above the corner it hangs from.
function UILayout.clusterExtent(): (number, number)
	local inset = UIConfig.Touch.AttackInset
	local left, up = 0, 0
	for _, b in clusterOffsets() do
		left = math.max(left, inset - b.dx + b.d / 2)
		up = math.max(up, inset - b.dy + b.d / 2)
	end
	return left, up
end

-- Layouts ----------------------------------------------------------------------

local function desktop(width: number, height: number, s: number, layout: Layout)
	local P = layout.panels
	local m, gap = UIConfig.Margin * s, UIConfig.Gap * s
	local ppW, ppH = base("PlayerPanel")
	local qtW, qtH = base("QuestTracker")
	P.PlayerPanel = rect(m, m, ppW * s, ppH * s)
	P.QuestTracker = rect(width - m - qtW * s, m, qtW * s, qtH * s)

	-- Centre column between the two top panels.
	local side = m + math.max(ppW, qtW) * s + gap
	local centreW = width - 2 * side
	local w, h, variant = UILayout.bossRect(centreW, s)
	local topY = m
	if w < UIConfig.MinBossBarWidth * s then
		-- Too narrow: drop the centre column under the top row.
		topY = m + math.max(ppH, qtH) * s + gap
		side = m
		centreW = width - 2 * m
		w, h, variant = UILayout.bossRect(centreW, s)
	end
	layout.centre = rect(side, topY, centreW, 0)
	P.BossBar = rect((width - w) / 2, topY, w, h)
	layout.variants.BossBar = variant

	local toastW, toastH = base("Toasts")
	local tw = math.min(toastW * s, centreW)
	P.Toasts = rect((width - tw) / 2, topY + h + gap, tw, toastH * s)

	-- Bottom stack, centred.
	local abW, abH = base("ActionBar")
	P.ActionBar = rect((width - abW * s) / 2, height - m - abH * s, abW * s, abH * s)
	local gW, gH = base("Guard")
	P.Guard = rect((width - gW * s) / 2, P.ActionBar.y - gap - gH * s, gW * s, gH * s)
	local dW, dH = base("Dialogue")
	local dw = math.min(dW * s, width - 2 * m)
	P.Dialogue = rect((width - dw) / 2, P.Guard.y - gap - dH * s, dw, dH * s)
	local cW, cH = base("CounterPrompt")
	P.CounterPrompt = rect((width - cW * s) / 2, P.Dialogue.y - gap - cH * s, cW * s, cH * s)

	local comboW, comboH = base("Combo")
	local comboY = math.max(P.QuestTracker.y + P.QuestTracker.h + gap, height * 0.45 - comboH * s / 2)
	P.Combo = rect(width - m - comboW * s, comboY, comboW * s, comboH * s)

	layout.centre.h = P.CounterPrompt.y - topY
end

local function touchLayout(width: number, height: number, s: number, layout: Layout)
	local P, T = layout.panels, UIConfig.Touch
	local m, gap = UIConfig.Margin * s, UIConfig.Gap * s

	-- Left column: player panel, quest tracker.
	local ppW, ppH = base("PlayerPanel")
	local qtW, qtH = base("QuestTracker")
	P.PlayerPanel = rect(m, m, ppW * s, ppH * s)
	P.QuestTracker = rect(m, m + ppH * s + gap, qtW * s, qtH * s)
	local columnRight = m + math.max(ppW, qtW) * s
	local columnBottom = P.QuestTracker.y + P.QuestTracker.h

	-- Combo in the top-right corner; the cluster must stay below it.
	local comboW, comboH = base("Combo")
	P.Combo = rect(width - m - comboW * s, m, comboW * s, comboH * s)

	-- Button cluster. Scale it to the height left under the combo counter.
	local extentLeft, extentUp = UILayout.clusterExtent()
	local roomUp = height - (P.Combo.y + P.Combo.h + gap)
	-- ...and narrow enough to leave the centre column MinCentreWidth wide.
	local roomLeft = width - columnRight - 2 * gap - T.MinCentreWidth
	local c =
		math.clamp(math.min(roomUp / extentUp, roomLeft / extentLeft), T.ClusterScale.Min, T.ClusterScale.Max)
	layout.controlScale = c
	local cx, cy = width - T.AttackInset * c, height - T.AttackInset * c
	for _, b in clusterOffsets() do
		local d = b.d * c
		layout.buttons[b.action] = rect(cx + b.dx * c - d / 2, cy + b.dy * c - d / 2, d, d)
	end
	local clusterLeft = width - extentLeft * c

	-- Centre column between the left column and the cluster.
	local left = columnRight + gap
	local right = clusterLeft - gap
	layout.centre = rect(left, m, right - left, height - 2 * m)
	local cw = right - left

	-- Boss HUD: the top strip between the left column and the combo counter
	-- is wider than the centre column, so the HUD stays readable on phones.
	-- Largest size first; each size is tried centred in the strip, then
	-- pushed left (away from the buttons). It must clear every button.
	local stripRight = P.Combo.x - gap
	local stripW = stripRight - left
	local function clears(r: Rect): boolean
		for _, button in layout.buttons do
			if UILayout.circleRectOverlap(button, r, gap) then
				return false
			end
		end
		return true
	end
	local function fit(name: string, maxScale: number, minScale: number): Rect?
		local baseW, baseH = base(name)
		-- Never taller than a share of the screen: dialogue and toasts stack under it.
		local scale = math.min(maxScale, stripW / baseW, height * UIConfig.BossTouchMaxHeight / baseH)
		while scale >= minScale - 1e-9 do
			local w, h = baseW * scale, baseH * scale
			for _, x in { left + (stripW - w) / 2, left } do
				local r = rect(x, m, w, h)
				if clears(r) then
					return r
				end
			end
			scale -= 0.02
		end
		return nil
	end
	local fullMin = math.max(UIConfig.BossFullMinScale, s * UIConfig.BossFullMinFit)
	local boss, variant = fit("BossBar", s, fullMin), "BossBar"
	if not boss then
		variant = "BossBarCompact"
		boss = fit(variant, math.max(s, UIConfig.BossTouchCompactScale), UIConfig.BossTouchMinScale)
	end
	if not boss then
		-- Last resort: the centre column, as wide as it is.
		local bw, bh
		bw, bh, variant = UILayout.bossRect(cw, s)
		boss = rect(left + (cw - bw) / 2, m, bw, bh)
	end
	P.BossBar = boss :: Rect
	layout.variants.BossBar = variant
	local dW, dH = base("Dialogue")
	local dw = math.min(dW * s, cw)
	P.Dialogue = rect(left + (cw - dw) / 2, P.BossBar.y + P.BossBar.h + gap, dw, dH * s)

	local gW, gH = base("Guard")
	local gw = math.min(gW * s, cw)
	P.Guard = rect(left + (cw - gw) / 2, height - m - gH * s, gw, gH * s)
	local cW, cH = base("CounterPrompt")
	local pw = math.min(cW * s, cw)
	P.CounterPrompt = rect(left + (cw - pw) / 2, P.Guard.y - gap - cH * s, pw, cH * s)

	local toastW, toastH = base("Toasts")
	local tw = math.min(toastW * s, cw)
	local toastTop = P.Dialogue.y + P.Dialogue.h + gap
	local th = math.min(toastH * s, P.CounterPrompt.y - gap - toastTop)
	P.Toasts = rect(left + (cw - tw) / 2, toastTop, tw, th)

	-- Joystick: the whole area under the left column. The resting stick sits
	-- where a left thumb naturally lands.
	local J = T.Joystick
	local zone = rect(0, columnBottom + gap, left - gap, height - columnBottom - gap)
	local radius = J.Radius * c
	local homeX = math.clamp(m + radius * 1.6, zone.x + radius, zone.x + zone.w - radius)
	local homeY = math.clamp(height - m - radius * 1.4, zone.y + radius, zone.y + zone.h - radius)
	layout.joystick = {
		zone = zone,
		radius = radius,
		knobRadius = J.KnobRadius * c,
		home = { x = homeX, y = homeY },
	}
end

function UILayout.compute(width: number, height: number, platform: string): Layout
	local touch = platform == "Touch"
	local s = UILayout.panelScale(width, height, touch)
	local layout: Layout = {
		width = width,
		height = height,
		platform = platform,
		touch = touch,
		scale = s,
		controlScale = s,
		panels = {},
		buttons = {},
		joystick = nil,
		centre = rect(0, 0, width, height),
		variants = {},
	}
	if touch then
		touchLayout(width, height, s, layout)
	else
		desktop(width, height, s, layout)
	end

	-- Overlays centred in the free centre column.
	local P, centre = layout.panels, layout.centre
	local cw = centre.w
	local midX = centre.x + cw / 2
	local bannerW, bannerH = base("Banner")
	local bw = math.min(bannerW * s, cw)
	P.Banner = rect(midX - bw / 2, math.max(centre.y, height * 0.3 - bannerH * s / 2), bw, bannerH * s)
	local rW, rH = base("RewardPanel")
	local rs = math.min(s, cw / rW, (height - 2 * UIConfig.Margin * s) / rH)
	P.RewardPanel = rect(midX - rW * rs / 2, (height - rH * rs) / 2, rW * rs, rH * rs)
	return layout
end

-- Geometry -------------------------------------------------------------------

function UILayout.rectsOverlap(a: Rect, b: Rect, gap: number?): boolean
	local g = gap or 0
	return a.x < b.x + b.w + g and b.x < a.x + a.w + g and a.y < b.y + b.h + g and b.y < a.y + a.h + g
end

-- Round button (circle inscribed in its rect) against a rectangle.
function UILayout.circleRectOverlap(circle: Rect, r: Rect, gap: number?): boolean
	local radius = circle.w / 2 + (gap or 0)
	local cx, cy = circle.x + circle.w / 2, circle.y + circle.h / 2
	local nx = math.clamp(cx, r.x, r.x + r.w)
	local ny = math.clamp(cy, r.y, r.y + r.h)
	return (cx - nx) ^ 2 + (cy - ny) ^ 2 < radius * radius
end

function UILayout.circlesOverlap(a: Rect, b: Rect, gap: number?): boolean
	local dx = (a.x + a.w / 2) - (b.x + b.w / 2)
	local dy = (a.y + a.h / 2) - (b.y + b.h / 2)
	local min = a.w / 2 + b.w / 2 + (gap or 0)
	return dx * dx + dy * dy < min * min
end

local function inside(r: Rect, width: number, height: number): boolean
	local e = 0.01
	return r.x >= -e and r.y >= -e and r.x + r.w <= width + e and r.y + r.h <= height + e
end

-- Panels that may be on screen together and must never overlap each other.
UILayout.HudPanels = {
	"PlayerPanel",
	"QuestTracker",
	"BossBar",
	"Dialogue",
	"Toasts",
	"Guard",
	"Combo",
	"CounterPrompt",
}
-- Brief overlays: may cover HUD panels, never the controls.
UILayout.Overlays = { "Banner", "RewardPanel" }

-- Returns a list of human-readable problems (empty = layout is clean).
function UILayout.validate(layout: Layout): { string }
	local problems = {}
	local function add(text: string)
		table.insert(problems, `{layout.width}x{layout.height} {layout.platform}: {text}`)
	end
	local W, H, P = layout.width, layout.height, layout.panels

	for name, r in P do
		if not inside(r, W, H) then
			add(`{name} is off screen`)
		end
		if r.w <= 0 or r.h <= 0 then
			add(`{name} has no size`)
		end
	end
	for i, a in UILayout.HudPanels do
		for j = i + 1, #UILayout.HudPanels do
			local b = UILayout.HudPanels[j]
			if P[a] and P[b] and UILayout.rectsOverlap(P[a], P[b]) then
				add(`{a} overlaps {b}`)
			end
		end
	end

	local everything = table.clone(UILayout.HudPanels)
	for _, name in UILayout.Overlays do
		table.insert(everything, name)
	end

	if not layout.touch then
		for _, name in everything do
			if P[name] and P.ActionBar and UILayout.rectsOverlap(P[name], P.ActionBar) then
				add(`{name} overlaps the action bar`)
			end
		end
		return problems
	end

	local T = UIConfig.Touch
	local names = {}
	for action in layout.buttons do
		table.insert(names, action)
	end
	table.sort(names)
	for i, a in names do
		local ra = layout.buttons[a]
		if not inside(ra, W, H) then
			add(`button {a} is off screen`)
		end
		local minSize = if a == "M1" then T.MinPrimaryTarget else T.MinTarget
		if ra.w < minSize - 1e-6 then
			add(`button {a} is {math.floor(ra.w)}px, below {minSize}px`)
		end
		for j = i + 1, #names do
			local b = names[j]
			if UILayout.circlesOverlap(ra, layout.buttons[b], T.ButtonGap) then
				add(`button {a} overlaps button {b}`)
			end
		end
		for _, name in everything do
			if P[name] and UILayout.circleRectOverlap(ra, P[name]) then
				add(`button {a} overlaps {name}`)
			end
		end
		if layout.joystick and UILayout.circleRectOverlap(ra, layout.joystick.zone) then
			add(`button {a} overlaps the joystick zone`)
		end
	end

	local joystick = layout.joystick
	if not joystick then
		add("touch layout has no joystick")
		return problems
	end
	local zone = joystick.zone
	if not inside(zone, W, H) then
		add("joystick zone is off screen")
	end
	if zone.w < joystick.radius * 2 or zone.h < joystick.radius * 2 then
		add("joystick zone is smaller than the joystick")
	end
	for _, name in everything do
		if P[name] and UILayout.rectsOverlap(P[name], zone) then
			add(`{name} overlaps the joystick zone`)
		end
	end
	return problems
end

return UILayout
