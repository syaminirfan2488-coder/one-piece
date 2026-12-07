--[[
	BossHUDModel
	Pure logic behind the boss HUD (no Instances), unit-tested in
	tests/BossHUD.spec.luau:

	  formatNumber / abbreviate / formatHealth   readable HP text, any size
	  parseThresholds / phaseSegments            phase track for N phases
	  threat                                     clamped threat level + name
	  evaluateStatuses                           icon states from attributes
	  roman                                      phase numerals
]]

local BossHUDModel = {}

-- 4875900 -> "4,875,900". Health is rounded UP while above zero so a boss
-- on 0.4 HP never reads as dead.
function BossHUDModel.formatNumber(value: number): string
	if value ~= value then -- NaN
		return "0"
	end
	local n = if value > 0 then math.ceil(value - 1e-9) else 0
	if n >= 1e15 then
		return BossHUDModel.abbreviate(n)
	end
	local digits = string.format("%d", n)
	local out = digits:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if out:sub(1, 1) == "," then
		out = out:sub(2)
	end
	return out
end

local SUFFIXES = { { 1e15, "Q" }, { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }

-- 4875900 -> "4.87M", 5000000 -> "5M", 999 -> "999". Three significant digits,
-- truncated (never overstates what is left).
function BossHUDModel.abbreviate(value: number): string
	local n = math.max(0, value)
	for _, entry in SUFFIXES do
		local unit, suffix = entry[1], entry[2]
		if n >= unit then
			local scaled = n / unit
			local decimals = if scaled >= 100 then 0 elseif scaled >= 10 then 1 else 2
			local text = string.format(`%.{decimals}f`, math.floor(scaled * 10 ^ decimals) / 10 ^ decimals)
			if text:find("%.") then
				text = text:gsub("0+$", ""):gsub("%.$", "")
			end
			return text .. suffix
		end
	end
	return BossHUDModel.formatNumber(n)
end

function BossHUDModel.formatHealth(current: number, max: number, abbreviate: boolean?, above: number?): string
	current = math.clamp(current, 0, math.max(max, 0))
	if abbreviate and max >= (above or 1_000_000) then
		return `{BossHUDModel.abbreviate(current)} / {BossHUDModel.abbreviate(max)}`
	end
	return `{BossHUDModel.formatNumber(current)} / {BossHUDModel.formatNumber(max)}`
end

local NUMERALS = {
	{ 1000, "M" },
	{ 900, "CM" },
	{ 500, "D" },
	{ 400, "CD" },
	{ 100, "C" },
	{ 90, "XC" },
	{ 50, "L" },
	{ 40, "XL" },
	{ 10, "X" },
	{ 9, "IX" },
	{ 5, "V" },
	{ 4, "IV" },
	{ 1, "I" },
}

function BossHUDModel.roman(n: number): string
	n = math.floor(n)
	if n <= 0 or n >= 4000 then
		return tostring(n)
	end
	local out = {}
	for _, pair in NUMERALS do
		while n >= pair[1] do
			table.insert(out, pair[2])
			n -= pair[1]
		end
	end
	return table.concat(out)
end

-- "0.66,0.33" -> { 0.66, 0.33 }: health ratios where phases 2..N begin.
-- Returns nil unless it describes exactly count-1 strictly falling values in (0, 1).
function BossHUDModel.parseThresholds(text: any, count: number): { number }?
	if type(text) ~= "string" then
		return nil
	end
	local list = {}
	for part in text:gmatch("[^,]+") do
		local value = tonumber(part)
		if not value then
			return nil
		end
		table.insert(list, value)
	end
	if #list ~= count - 1 then
		return nil
	end
	local previous = 1
	for _, value in list do
		if value <= 0 or value >= previous then
			return nil
		end
		previous = value
	end
	return list
end

export type Segment = { index: number, from: number, to: number }

-- Phase track: segment i covers [from, to] along the bar (0 = left), where
-- left is phase 1 (full health). Widths follow the real health share of each
-- phase; without thresholds the phases are evenly split.
function BossHUDModel.phaseSegments(count: number, thresholds: { number }?): { Segment }
	count = math.max(1, math.floor(count))
	local starts = {} -- health ratio at which phase i begins
	for i = 1, count do
		starts[i] = if thresholds and i > 1 then thresholds[i - 1] else 1 - (i - 1) / count
	end
	local segments = {}
	for i = 1, count do
		local top = starts[i]
		local bottom = if i < count then starts[i + 1] else 0
		table.insert(segments, { index = i, from = 1 - top, to = 1 - bottom })
	end
	return segments
end

-- Threat level clamped to the named range.
function BossHUDModel.threat(value: any, names: { string }): (number, string)
	local level = if type(value) == "number" then math.clamp(math.floor(value + 0.5), 1, #names) else 1
	return level, names[level]
end

export type StatusDef = {
	Id: string,
	Attribute: string,
	Rule: string,
	Baseline: number?,
	AlwaysShow: boolean?,
	StackAttribute: string?,
}
export type StatusState = {
	id: string,
	active: boolean,
	visible: boolean,
	badge: string?, -- small text on the icon (stacks or percentage)
	remaining: number?, -- Deadline rule: seconds left
}

-- attributes: snapshot of the boss model's attributes; now: server time.
function BossHUDModel.evaluateStatuses(
	defs: { StatusDef },
	attributes: { [string]: any },
	now: number
): { StatusState }
	local out = {}
	for _, def in defs do
		local value = attributes[def.Attribute]
		local active, badge, remaining = false, nil, nil
		if def.Rule == "Flag" then
			active = value == true
		elseif def.Rule == "Deadline" then
			if type(value) == "number" and value > now then
				active, remaining = true, value - now
			end
		elseif def.Rule == "Above" then
			local baseline = def.Baseline or 1
			if type(value) == "number" and value > baseline + 1e-6 then
				active = true
				badge = `+{math.floor((value / baseline - 1) * 100 + 0.5)}%`
			end
		elseif def.Rule == "Below" then
			local baseline = def.Baseline or 1
			if type(value) == "number" and value > 0 and value < baseline - 1e-6 then
				active = true
				badge = `+{math.floor((baseline / value - 1) * 100 + 0.5)}%`
			end
		end
		if def.StackAttribute then
			local stacks = attributes[def.StackAttribute]
			if type(stacks) == "number" and stacks > 1 then
				badge = `x{math.floor(stacks)}`
			end
		end
		table.insert(out, {
			id = def.Id,
			active = active,
			visible = active or def.AlwaysShow == true,
			badge = badge,
			remaining = remaining,
		})
	end
	return out
end

return BossHUDModel
