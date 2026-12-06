--[[
	ProfileSanitizer
	Makes a loaded save profile safe to use, whatever is in the DataStore:

	  * keys added to the template since the profile was saved are filled in,
	  * a value whose type differs from the template's (corruption, an old
	    format, a hand-edited entry) is replaced with the template default,
	  * numbers are made finite and kept in range (Level 1..MaxLevel,
	    Exp/Coins/stat counters >= 0, whole numbers).

	Pure (no DataStore, no Instances) so tests/ProfileSanitizer.spec covers it.
	Returns a list of human-readable fixes, empty when the profile was clean.
]]

local ProfileSanitizer = {}

local function deepCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for key, item in value do
		copy[key] = deepCopy(item)
	end
	return copy
end

local function isFinite(n: number): boolean
	return n == n and n ~= math.huge and n ~= -math.huge
end

-- Fills missing keys and replaces wrongly typed values, recursively.
local function reconcile(data: { [any]: any }, template: { [any]: any }, path: string, fixes: { string })
	for key, default in template do
		local value = data[key]
		if value == nil then
			data[key] = deepCopy(default)
		elseif type(value) ~= type(default) then
			table.insert(fixes, `{path}{key}: {type(value)} replaced with default`)
			data[key] = deepCopy(default)
		elseif type(default) == "table" and next(default) ~= nil then
			reconcile(value, default, `{path}{key}.`, fixes)
		end
	end
end

local function wholeNumber(value: number, min: number, max: number?): number
	if not isFinite(value) then
		return min
	end
	local n = math.max(min, math.floor(value))
	return if max then math.min(n, max) else n
end

function ProfileSanitizer.sanitize(data: any, template: any, maxLevel: number): { string }
	local fixes = {}
	reconcile(data, template, "", fixes)

	local function clampField(container: any, key: string, min: number, max: number?, label: string)
		local before = container[key]
		local after = wholeNumber(before, min, max)
		if after ~= before then
			table.insert(fixes, `{label}: {before} -> {after}`)
			container[key] = after
		end
	end
	clampField(data, "Level", 1, maxLevel, "Level")
	clampField(data, "Exp", 0, nil, "Exp")
	clampField(data, "Coins", 0, nil, "Coins")
	for key, value in data.Stats do
		if type(value) == "number" then
			clampField(data.Stats, key, 0, nil, "Stats." .. tostring(key))
		end
	end

	-- Unlocked abilities: only `[string] = true` entries are meaningful.
	for key, value in table.clone(data.UnlockedAbilities) do
		if type(key) ~= "string" or value ~= true then
			data.UnlockedAbilities[key] = nil
			table.insert(fixes, `UnlockedAbilities.{tostring(key)} removed`)
		end
	end
	-- Quest entries are validated per quest by QuestLogic.sanitize; drop
	-- anything that is not even a table so it can't break that step.
	for key, value in table.clone(data.Quests) do
		if type(key) ~= "string" or type(value) ~= "table" then
			data.Quests[key] = nil
			table.insert(fixes, `Quests.{tostring(key)} removed`)
		end
	end
	return fixes
end

return ProfileSanitizer
