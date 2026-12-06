--[[
	Boss HUD preview: runs the REAL client modules (src/client/UI/BossHUD)
	against a small mock of the Roblox instance/tween API, drives them
	through several fight states, and prints each resulting UI tree as JSON
	for bosshud_render.js. Tweens jump to their end values.

	This catches runtime errors in the HUD code and shows the composition;
	it is NOT a Roblox render (fonts, strokes and gradients are approximated).
	Run via tools/ui-preview/bosshud.sh.
]]

-- Values ---------------------------------------------------------------------

local Color3Meta = {}
Color3Meta.__index = Color3Meta
function Color3Meta.ToHex(c)
	return string.format("%02X%02X%02X", math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5))
end
function Color3Meta.Lerp(a, b, t)
	return setmetatable({ R = a.R + (b.R - a.R) * t, G = a.G + (b.G - a.G) * t, B = a.B + (b.B - a.B) * t }, Color3Meta)
end
Color3 = {
	new = function(r, g, b)
		return setmetatable({ R = r or 0, G = g or 0, B = b or 0 }, Color3Meta)
	end,
	fromRGB = function(r, g, b)
		return setmetatable({ R = r / 255, G = g / 255, B = b / 255 }, Color3Meta)
	end,
}

UDim = {
	new = function(s, o)
		return { Scale = s or 0, Offset = o or 0, __type = "UDim" }
	end,
}
local function udim2(xs, xo, ys, yo)
	return { X = UDim.new(xs, xo), Y = UDim.new(ys, yo), __type = "UDim2" }
end
UDim2 = {
	new = udim2,
	fromOffset = function(x, y)
		return udim2(0, x or 0, 0, y or 0)
	end,
	fromScale = function(x, y)
		return udim2(x or 0, 0, y or 0, 0)
	end,
}
Vector2 = {
	new = function(x, y)
		return { X = x or 0, Y = y or 0, __type = "Vector2" }
	end,
}
Vector2.zero = Vector2.new(0, 0)
CFrame = {
	lookAt = function()
		return {}
	end,
	new = function()
		return {}
	end,
}
ColorSequenceKeypoint = {
	new = function(t, c)
		return { Time = t, Value = c }
	end,
}
ColorSequence = {
	new = function(keys)
		if type(keys) ~= "table" or keys.R then
			return { Keypoints = { { Time = 0, Value = keys }, { Time = 1, Value = keys } } }
		end
		return { Keypoints = keys }
	end,
}
NumberSequenceKeypoint = {
	new = function(t, v)
		return { Time = t, Value = v }
	end,
}
NumberSequence = {
	new = function(keys)
		if type(keys) == "number" then
			return { Keypoints = { { Time = 0, Value = keys }, { Time = 1, Value = keys } } }
		end
		return { Keypoints = keys }
	end,
}
TweenInfo = {
	new = function(...)
		return { ... }
	end,
}
Font = {
	new = function(family, weight, style)
		return { Family = family, Weight = weight, Style = style }
	end,
}

-- Signals ----------------------------------------------------------------------

local function signal()
	local s = { handlers = {} }
	function s:Connect(fn)
		local entry = { fn = fn, connected = true }
		table.insert(self.handlers, entry)
		return {
			Disconnect = function()
				entry.connected = false
			end,
		}
	end
	function s:Once(fn)
		local c
		c = self:Connect(function(...)
			c.Disconnect()
			fn(...)
		end)
		return c
	end
	function s:Fire(...)
		for _, entry in table.clone(self.handlers) do
			if entry.connected then
				entry.fn(...)
			end
		end
	end
	return s
end

-- Instances ----------------------------------------------------------------------

local GUI = { Frame = true, TextLabel = true, TextButton = true, ImageLabel = true, ViewportFrame = true }
local DEFAULTS = {
	Size = UDim2.new(0, 0, 0, 0),
	Position = UDim2.new(0, 0, 0, 0),
	AnchorPoint = Vector2.zero,
	Visible = true,
	BackgroundTransparency = 0,
	BackgroundColor3 = Color3.fromRGB(255, 255, 255),
	TextTransparency = 0,
	TextStrokeTransparency = 1,
	TextStrokeColor3 = Color3.new(0, 0, 0),
	TextColor3 = Color3.new(0, 0, 0),
	ImageTransparency = 0,
	ImageColor3 = Color3.new(1, 1, 1),
	Transparency = 0,
	Thickness = 1,
	Rotation = 0,
	ZIndex = 1,
	LayoutOrder = 0,
	MaxVisibleGraphemes = -1,
	Scale = 1,
	Value = 0,
	Archivable = true,
	Text = "",
	TextSize = 14,
	Health = 100,
	MaxHealth = 100,
}

local Instance_ = {}
local all = {}

local function isA(self, className)
	local c = rawget(self, "__class")
	if c == className then
		return true
	end
	if className == "GuiObject" then
		return GUI[c] == true
	end
	if className == "Instance" then
		return true
	end
	return false
end

local InstanceMeta = {}
InstanceMeta.__index = function(self, key)
	local props = rawget(self, "__props")
	if props[key] ~= nil then
		return props[key]
	end
	local method = Instance_[key]
	if method then
		return method
	end
	local events = rawget(self, "__events")
	if
		key == "Changed"
		or key == "HealthChanged"
		or key == "MouseEnter"
		or key == "MouseLeave"
		or key == "InputBegan"
		or key == "AncestryChanged"
		or key == "Destroying"
	then
		events[key] = events[key] or signal()
		return events[key]
	end
	for _, child in rawget(self, "__children") do
		if child.Name == key then
			return child
		end
	end
	if key == "FontFace" then
		return { Family = "Gotham" }
	end
	if key == "AbsolutePosition" or key == "AbsoluteSize" then
		return Vector2.new(0, 0)
	end
	return DEFAULTS[key]
end
InstanceMeta.__newindex = function(self, key, value)
	if key == "Parent" then
		local old = rawget(self, "__props").Parent
		if old then
			local list = rawget(old, "__children")
			local i = table.find(list, self)
			if i then
				table.remove(list, i)
			end
		end
		rawget(self, "__props").Parent = value
		if value then
			table.insert(rawget(value, "__children"), self)
		end
		return
	end
	local props = rawget(self, "__props")
	props[key] = value
	if key == "Font" then
		props.FontFace = { Family = tostring(value) }
	end
	local events = rawget(self, "__events")
	local changed = rawget(self, "__propSignals")[key]
	if changed then
		changed:Fire()
	end
	if events.Changed then
		events.Changed:Fire(key)
	end
	if key == "Health" and events.HealthChanged then
		events.HealthChanged:Fire(value)
	end
end

function Instance_.IsA(self, c)
	return isA(self, c)
end
function Instance_.GetChildren(self)
	return table.clone(rawget(self, "__children"))
end
function Instance_.GetDescendants(self)
	local out = {}
	local function walk(node)
		for _, child in rawget(node, "__children") do
			table.insert(out, child)
			walk(child)
		end
	end
	walk(self)
	return out
end
function Instance_.FindFirstChild(self, name)
	for _, child in rawget(self, "__children") do
		if child.Name == name then
			return child
		end
	end
	return nil
end
function Instance_.FindFirstChildOfClass(self, className)
	for _, child in rawget(self, "__children") do
		if rawget(child, "__class") == className then
			return child
		end
	end
	return nil
end
function Instance_.IsDescendantOf(self, ancestor)
	local node = rawget(self, "__props").Parent
	while node do
		if node == ancestor then
			return true
		end
		node = rawget(node, "__props").Parent
	end
	return false
end
function Instance_.ClearAllChildren(self)
	for _, child in table.clone(rawget(self, "__children")) do
		child:Destroy()
	end
end
function Instance_.Destroy(self)
	self.Parent = nil
	for _, child in table.clone(rawget(self, "__children")) do
		child:Destroy()
	end
end
function Instance_.SetAttribute(self, key, value)
	rawget(self, "__attrs")[key] = value
	local s = rawget(self, "__attrSignals")[key]
	if s then
		s:Fire()
	end
end
function Instance_.GetAttribute(self, key)
	return rawget(self, "__attrs")[key]
end
function Instance_.GetAttributes(self)
	return table.clone(rawget(self, "__attrs"))
end
function Instance_.GetAttributeChangedSignal(self, key)
	local signals = rawget(self, "__attrSignals")
	signals[key] = signals[key] or signal()
	return signals[key]
end
function Instance_.GetPropertyChangedSignal(self, key)
	local signals = rawget(self, "__propSignals")
	signals[key] = signals[key] or signal()
	return signals[key]
end
function Instance_.Clone()
	error("Clone is not mocked")
end

Instance = {
	new = function(className)
		local self = setmetatable({
			__class = className,
			__props = { Name = className, ClassName = className },
			__children = {},
			__events = {},
			__attrs = {},
			__attrSignals = {},
			__propSignals = {},
		}, InstanceMeta)
		table.insert(all, self)
		return self
	end,
}

-- Services -----------------------------------------------------------------

local renderStepped, heartbeat = signal(), signal()
local tweenCompletions = {}
local services = {
	ReplicatedStorage = { Shared = SHARED },
	RunService = {
		RenderStepped = renderStepped,
		Heartbeat = heartbeat,
		IsStudio = function()
			return false
		end,
	},
	UserInputService = { TouchEnabled = false },
	TweenService = {
		Create = function(_, instance, _info, goal)
			local completed = signal()
			local tween = { Completed = completed }
			function tween:Play()
				for key, value in goal do
					instance[key] = value
				end
				table.insert(tweenCompletions, completed)
			end
			function tween:Cancel() end
			return tween
		end,
	},
}
game = {
	GetService = function(_, name)
		return services[name] or error("service not mocked: " .. name)
	end,
}
local serverNow = 1000
workspace = {
	GetServerTimeNow = function()
		return serverNow
	end,
}
task.delay = function(_, fn, ...)
	fn(...)
end
task.wait = function() end
task.spawn = function(fn, ...)
	fn(...)
end

-- Let animations finish: advance the clock and run frame callbacks.
local function settle()
	__advance(30)
	for _ = 1, 3 do
		renderStepped:Fire(1 / 60)
		heartbeat:Fire(1)
		for _, completed in table.clone(tweenCompletions) do
			completed:Fire()
		end
		table.clear(tweenCompletions)
	end
end

-- Client module loader (folders with init.luau become modules) ---------------

local clientRoot = setmetatable(
	{ Name = "Client", __path = (__SHARED_ROOT :: string):gsub("shared$", "client") },
	getmetatable(SHARED)
)
local baseRequire = require
local cache = {}
function require(target)
	if type(target) == "table" and rawget(target, "__path") and not rawget(target, "__file") then
		local path = rawget(target, "__path")
		if __exists(path .. "/init.luau") then
			local file = path .. "/init.luau"
			if cache[file] == nil then
				local chunk = __compile(__readFile(file), file)
				setfenv(chunk, setmetatable({ script = target }, { __index = _G }))
				cache[file] = chunk()
			end
			return cache[file]
		end
	end
	return baseRequire(target)
end

-- JSON -----------------------------------------------------------------------

local function json(value)
	local t = type(value)
	if t == "nil" then
		return "null"
	elseif t == "boolean" or t == "number" then
		if t == "number" and (value ~= value or value == math.huge or value == -math.huge) then
			return "0"
		end
		return tostring(value)
	elseif t == "string" then
		return '"' .. value:gsub('[%c"\\]', function(c)
			return string.format("\\u%04x", string.byte(c))
		end) .. '"'
	elseif t == "table" then
		if getmetatable(value) == InstanceMeta then
			return "null"
		end
		if #value > 0 or next(value) == nil then
			local parts = {}
			for _, item in value do
				table.insert(parts, json(item))
			end
			return "[" .. table.concat(parts, ",") .. "]"
		end
		local parts = {}
		for k, v in value do
			if type(k) == "string" and k:sub(1, 2) ~= "__" then
				table.insert(parts, json(k) .. ":" .. json(v))
			end
		end
		return "{" .. table.concat(parts, ",") .. "}"
	end
	return "null"
end

local function tree(node)
	local out = { class = rawget(node, "__class"), props = {}, children = {}, attrs = rawget(node, "__attrs") }
	for k, v in rawget(node, "__props") do
		if k ~= "Parent" and type(v) ~= "function" then
			out.props[k] = v
		end
	end
	for _, child in rawget(node, "__children") do
		table.insert(out.children, tree(child))
	end
	return out
end

-- Scenario --------------------------------------------------------------------

local UILayout = require(SHARED.UI.UILayout)
local UIConfig = require(SHARED.Config.UIConfig)
local BossHUD = require(clientRoot.UI.BossHUD)

local function bossModel(maxHealth, phase, threat, attrs)
	local model = Instance.new("Model")
	model.Name = "Boss"
	local humanoid = Instance.new("Humanoid")
	humanoid.MaxHealth = maxHealth
	humanoid.Health = maxHealth
	humanoid.Parent = model
	-- The same presentation attributes BossService sets.
	model:SetAttribute("BossLevel", 18)
	model:SetAttribute("BossType", "Island Warlord")
	model:SetAttribute("BossPortrait", "")
	model:SetAttribute("BossPhaseCount", 3)
	model:SetAttribute("BossPhaseThresholds", "0.66,0.33")
	model:SetAttribute("BossPhase", phase)
	model:SetAttribute("BossThreat", threat)
	model:SetAttribute("Poise", 60)
	model:SetAttribute("MaxPoise", 120)
	for k, v in attrs or {} do
		model:SetAttribute(k, v)
	end
	return model, humanoid
end

local scenes = {}
local function capture(label, width, height, platform, build)
	local layout = UILayout.compute(width, height, platform)
	local gui = Instance.new("ScreenGui")
	local hud = BossHUD.new(gui)
	local variant = layout.variants.BossBar
	hud:SetVariant(variant)
	local r = layout.panels.BossBar
	local base = UIConfig.Panels[variant]
	build(hud)
	settle()
	table.insert(scenes, {
		label = label,
		screen = { w = width, h = height },
		rect = r,
		scale = math.min(r.w / base[1], r.h / base[2]),
		variant = variant,
		panels = layout.panels,
		tree = tree(hud.Root),
	})
end

capture("PC 1280x720 - Phase II, mid fight, staggered", 1280, 720, "KeyboardMouse", function(hud)
	local model, humanoid = bossModel(5000000, 2, 4, {
		BossDamageMultiplier = 1.15,
		BossSpeedScale = 0.85,
		StunnedUntil = serverNow + 1.1,
	})
	hud:Show(model, { name = "The Iron Captain", title = "Scourge of the Saltmere Shallows", phaseCount = 3 })
	settle()
	humanoid.Health = 3000000
	humanoid.Health = 2875900
	hud:SetPhase(2, "Phase II", nil, true)
	settle()
end)

capture("PC 1920x1080 - Phase I, full health, immune intro", 1920, 1022, "KeyboardMouse", function(hud)
	local model = bossModel(2400, 1, 3, { BossDamageMultiplier = 1, BossSpeedScale = 1, Invulnerable = true })
	hud:Show(model, { name = "The Iron Captain", title = "Scourge of the Saltmere Shallows", phaseCount = 3 })
end)

capture("Phone 844x390 - Phase III, low health (compact)", 844, 390, "Touch", function(hud)
	local model, humanoid = bossModel(2400, 3, 5, {
		BossDamageMultiplier = 1.3,
		BossSpeedScale = 0.8,
		Blocking = true,
	})
	hud:Show(model, { name = "The Iron Captain", title = "Scourge of the Saltmere Shallows", phaseCount = 3 })
	settle()
	humanoid.Health = 430
	hud:SetPhase(3, "Phase III", nil, true)
end)

capture("Phone 667x317 - five-phase boss, healing", 667, 317, "Touch", function(hud)
	local model, humanoid = bossModel(48000000, 2, 2, { BossPhaseCount = 5, BossPhaseThresholds = "0.8,0.6,0.4,0.2" })
	hud:Show(model, { name = "Abyssal Leviathan", title = "Terror of the Deep Trench", phaseCount = 5 })
	settle()
	humanoid.Health = 30000000
	humanoid.Health = 31250000
end)

capture("PC 1366x768 - defeated", 1366, 710, "KeyboardMouse", function(hud)
	local model, humanoid = bossModel(2400, 3, 5, { BossDamageMultiplier = 1.3, BossSpeedScale = 0.8 })
	hud:Show(model, { name = "The Iron Captain", title = "Scourge of the Saltmere Shallows", phaseCount = 3 })
	settle()
	humanoid.Health = 120
	hud:Defeated()
end)

-- Hide must leave the HUD invisible.
do
	local gui = Instance.new("ScreenGui")
	local hud = BossHUD.new(gui)
	local model = bossModel(2400, 1, 3)
	hud:Show(model, { name = "Test", phaseCount = 3 })
	settle()
	hud:Hide()
	settle()
	assert(hud.Root.Visible == false, "HUD still visible after Hide")
	assert(hud:IsVisible() == false, "IsVisible after Hide")
	-- A model without a Humanoid is refused instead of erroring.
	assert(hud:Show(Instance.new("Model"), { name = "X" }) == false, "Show without humanoid")
end

for _, scene in scenes do
	print("JSON" .. json(scene))
end
print("BOSSHUD_PREVIEW_OK")
