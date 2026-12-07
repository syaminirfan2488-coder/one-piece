--[[
	Headless fake Roblox engine for tools/server-sim.

	Just enough of the engine to boot the REAL server scripts (src/server)
	unchanged and let a scripted bot player fight through them:
	  * datatypes: Vector3, CFrame, Color3, UDim/UDim2, Vector2, sequences...
	  * an Instance tree with properties, attributes, tags and events
	  * Humanoid health / death / MoveTo walking on a flat terrain plane
	  * workspace:Raycast, GetPartBoundsInBox / InRadius (oriented boxes)
	  * a virtual-time task scheduler (task.wait / delay / spawn / defer)
	  * Players, CollectionService, Debris, HttpService, RunService, ...

	It is NOT Roblox: no real physics, collisions between characters,
	replication or client scripts. Results only show that the server logic
	works end to end; Studio testing is still required.
]]

local E = {}
-- Enum items: plain "Enum.Item" strings in lenient mode, real EnumItem
-- objects (Name / Value / EnumType) once the API dump is installed.
local enumCache = {}
function E.enum(enumName, item)
	if not E.api then
		return enumName .. "." .. item
	end
	local legacy = E.api.legacy and E.api.legacy[enumName]
	if legacy and legacy[item] then
		item = legacy[item]
	end
	local key = enumName .. "." .. item
	local cached = enumCache[key]
	if cached then
		return cached
	end
	local items = E.api.enums[enumName]
	assert(items and items[item] ~= nil, "unknown enum " .. key)
	cached = setmetatable({ Name = item, Value = items[item], EnumType = enumName }, {
		__type = "EnumItem",
		__tostring = function()
			return "Enum." .. key
		end,
		__index = function(_, k)
			if k == "IsA" then
				return function(_, name)
					return name == enumName
				end
			end
			error(`{k} is not a valid member of EnumItem`, 2)
		end,
	})
	enumCache[key] = cached
	return cached
end
local nativePrint = print

---------------------------------------------------------------------------
-- typeof
---------------------------------------------------------------------------
local nativeTypeof = typeof
function typeof(value)
	if type(value) == "table" then
		local mt = getmetatable(value)
		if type(mt) == "table" and rawget(mt, "__type") then
			return rawget(mt, "__type")
		end
	end
	return nativeTypeof(value)
end

---------------------------------------------------------------------------
-- Vector3
---------------------------------------------------------------------------
local V3 = { __type = "Vector3" }
local V3methods = {}
local function v3(x, y, z)
	return setmetatable({ X = x or 0, Y = y or 0, Z = z or 0 }, V3)
end
V3.__index = function(self, key)
	if key == "Magnitude" then
		return math.sqrt(self.X * self.X + self.Y * self.Y + self.Z * self.Z)
	elseif key == "Unit" then
		local m = math.sqrt(self.X * self.X + self.Y * self.Y + self.Z * self.Z)
		if m == 0 then
			return v3(0 / 0, 0 / 0, 0 / 0)
		end
		return v3(self.X / m, self.Y / m, self.Z / m)
	end
	local method = V3methods[key]
	if method then
		return method
	end
	error(`{key} is not a valid member of Vector3`, 2)
end
V3.__add = function(a, b)
	return v3(a.X + b.X, a.Y + b.Y, a.Z + b.Z)
end
V3.__sub = function(a, b)
	return v3(a.X - b.X, a.Y - b.Y, a.Z - b.Z)
end
V3.__mul = function(a, b)
	if type(a) == "number" then
		return v3(a * b.X, a * b.Y, a * b.Z)
	elseif type(b) == "number" then
		return v3(a.X * b, a.Y * b, a.Z * b)
	end
	return v3(a.X * b.X, a.Y * b.Y, a.Z * b.Z)
end
V3.__div = function(a, b)
	if type(b) == "number" then
		return v3(a.X / b, a.Y / b, a.Z / b)
	end
	return v3(a.X / b.X, a.Y / b.Y, a.Z / b.Z)
end
V3.__unm = function(a)
	return v3(-a.X, -a.Y, -a.Z)
end
V3.__eq = function(a, b)
	return a.X == b.X and a.Y == b.Y and a.Z == b.Z
end
V3.__tostring = function(a)
	return string.format("%.2f, %.2f, %.2f", a.X, a.Y, a.Z)
end
function V3methods.Dot(a, b)
	return a.X * b.X + a.Y * b.Y + a.Z * b.Z
end
function V3methods.Cross(a, b)
	return v3(a.Y * b.Z - a.Z * b.Y, a.Z * b.X - a.X * b.Z, a.X * b.Y - a.Y * b.X)
end
function V3methods.Lerp(a, b, t)
	return a + (b - a) * t
end
function V3methods.Abs(a)
	return v3(math.abs(a.X), math.abs(a.Y), math.abs(a.Z))
end
function V3methods.Min(a, b)
	return v3(math.min(a.X, b.X), math.min(a.Y, b.Y), math.min(a.Z, b.Z))
end
function V3methods.Max(a, b)
	return v3(math.max(a.X, b.X), math.max(a.Y, b.Y), math.max(a.Z, b.Z))
end
function V3methods.FuzzyEq(a, b, eps)
	return (a - b).Magnitude <= (eps or 1e-5)
end
Vector3 = {
	new = v3,
	zero = v3(0, 0, 0),
	one = v3(1, 1, 1),
	xAxis = v3(1, 0, 0),
	yAxis = v3(0, 1, 0),
	zAxis = v3(0, 0, 1),
}

---------------------------------------------------------------------------
-- CFrame  (position p, rotation columns r = right, u = up, b = back)
---------------------------------------------------------------------------
local CF = { __type = "CFrame" }
local CFmethods = {}
-- m = { m00..m22 } row-major
local function cf(p, m)
	return setmetatable({ p = p, m = m }, CF)
end
local IDENT = { 1, 0, 0, 0, 1, 0, 0, 0, 1 }
local function mulMat(a, b)
	local r = {}
	for i = 0, 2 do
		for j = 0, 2 do
			r[i * 3 + j + 1] = a[i * 3 + 1] * b[j + 1]
				+ a[i * 3 + 2] * b[3 + j + 1]
				+ a[i * 3 + 3] * b[6 + j + 1]
		end
	end
	return r
end
local function mulVec(m, v)
	return v3(
		m[1] * v.X + m[2] * v.Y + m[3] * v.Z,
		m[4] * v.X + m[5] * v.Y + m[6] * v.Z,
		m[7] * v.X + m[8] * v.Y + m[9] * v.Z
	)
end
local function transpose(m)
	return { m[1], m[4], m[7], m[2], m[5], m[8], m[3], m[6], m[9] }
end
CF.__index = function(self, key)
	local m = self.m
	if key == "Position" then
		return self.p
	elseif key == "X" then
		return self.p.X
	elseif key == "Y" then
		return self.p.Y
	elseif key == "Z" then
		return self.p.Z
	elseif key == "LookVector" then
		return v3(-m[3], -m[6], -m[9])
	elseif key == "RightVector" or key == "XVector" then
		return v3(m[1], m[4], m[7])
	elseif key == "UpVector" or key == "YVector" then
		return v3(m[2], m[5], m[8])
	elseif key == "ZVector" then
		return v3(m[3], m[6], m[9])
	elseif key == "Rotation" then
		return cf(v3(0, 0, 0), m)
	end
	local method = CFmethods[key]
	if method then
		return method
	end
	error(`{key} is not a valid member of CFrame`, 2)
end
CF.__mul = function(a, b)
	if getmetatable(b) == CF then
		return cf(a.p + mulVec(a.m, b.p), mulMat(a.m, b.m))
	end
	return a.p + mulVec(a.m, b)
end
CF.__add = function(a, b)
	return cf(a.p + b, a.m)
end
CF.__sub = function(a, b)
	return cf(a.p - b, a.m)
end
CF.__tostring = function(a)
	return "CFrame(" .. tostring(a.p) .. ")"
end
function CFmethods.Inverse(a)
	local t = transpose(a.m)
	return cf(-mulVec(t, a.p), t)
end
function CFmethods.PointToObjectSpace(a, v)
	return mulVec(transpose(a.m), v - a.p)
end
function CFmethods.PointToWorldSpace(a, v)
	return a * v
end
function CFmethods.VectorToWorldSpace(a, v)
	return mulVec(a.m, v)
end
function CFmethods.VectorToObjectSpace(a, v)
	return mulVec(transpose(a.m), v)
end
function CFmethods.ToObjectSpace(a, b)
	return a:Inverse() * b
end
function CFmethods.ToWorldSpace(a, b)
	return a * b
end
function CFmethods.Lerp(a, b, t)
	return cf(a.p:Lerp(b.p, t), if t < 0.5 then a.m else b.m)
end
function CFmethods.GetComponents(a)
	local m = a.m
	return a.p.X, a.p.Y, a.p.Z, m[1], m[2], m[3], m[4], m[5], m[6], m[7], m[8], m[9]
end

local function rotX(a)
	local c, s = math.cos(a), math.sin(a)
	return { 1, 0, 0, 0, c, -s, 0, s, c }
end
local function rotY(a)
	local c, s = math.cos(a), math.sin(a)
	return { c, 0, s, 0, 1, 0, -s, 0, c }
end
local function rotZ(a)
	local c, s = math.cos(a), math.sin(a)
	return { c, -s, 0, s, c, 0, 0, 0, 1 }
end
local function lookAt(at, target, up)
	up = up or v3(0, 1, 0)
	local forward = target - at
	if forward.Magnitude < 1e-9 then
		return cf(at, IDENT)
	end
	local look = forward.Unit
	local back = -look
	local right = up:Cross(back)
	if right.Magnitude < 1e-6 then
		right = v3(1, 0, 0)
	else
		right = right.Unit
	end
	local upv = back:Cross(right)
	return cf(at, { right.X, upv.X, back.X, right.Y, upv.Y, back.Y, right.Z, upv.Z, back.Z })
end
CFrame = {}
function CFrame.new(a, b, c, ...)
	if a == nil then
		return cf(v3(0, 0, 0), IDENT)
	elseif type(a) == "number" then
		local rest = { ... }
		if #rest == 9 then
			return cf(v3(a, b, c), rest)
		end
		return cf(v3(a, b, c), IDENT)
	elseif b ~= nil then
		return lookAt(a, b)
	end
	return cf(a, IDENT)
end
CFrame.lookAt = lookAt
function CFrame.Angles(x, y, z)
	return cf(v3(0, 0, 0), mulMat(mulMat(rotX(x), rotY(y)), rotZ(z)))
end
CFrame.fromEulerAnglesXYZ = CFrame.Angles
function CFrame.fromEulerAnglesYXZ(x, y, z)
	return cf(v3(0, 0, 0), mulMat(mulMat(rotY(y), rotX(x)), rotZ(z)))
end
function CFrame.fromAxisAngle(axis, angle)
	-- only used for cosmetics; approximate with yaw
	return CFrame.Angles(0, angle * (axis.Y or 0), 0)
end
CFrame.identity = cf(v3(0, 0, 0), IDENT)

---------------------------------------------------------------------------
-- Small value types
---------------------------------------------------------------------------
local function valueType(name, fields)
	local mt = { __type = name }
	mt.__index = function(self, key)
		local f = rawget(mt, "methods") and mt.methods[key]
		if f then
			return f
		end
		return nil
	end
	mt.__eq = function(a, b)
		for _, f in fields do
			if a[f] ~= b[f] then
				return false
			end
		end
		return true
	end
	return mt
end

local C3 = valueType("Color3", { "R", "G", "B" })
C3.methods = {
	Lerp = function(a, b, t)
		return setmetatable(
			{ R = a.R + (b.R - a.R) * t, G = a.G + (b.G - a.G) * t, B = a.B + (b.B - a.B) * t },
			C3
		)
	end,
	ToHSV = function(a)
		return 0, 0, math.max(a.R, a.G, a.B)
	end,
}
Color3 = {
	new = function(r, g, b)
		return setmetatable({ R = r or 0, G = g or 0, B = b or 0 }, C3)
	end,
	fromRGB = function(r, g, b)
		return setmetatable({ R = (r or 0) / 255, G = (g or 0) / 255, B = (b or 0) / 255 }, C3)
	end,
	fromHSV = function(_, _, v)
		return setmetatable({ R = v, G = v, B = v }, C3)
	end,
	fromHex = function()
		return setmetatable({ R = 1, G = 1, B = 1 }, C3)
	end,
}

local V2 = valueType("Vector2", { "X", "Y" })
Vector2 = {
	new = function(x, y)
		return setmetatable({ X = x or 0, Y = y or 0 }, V2)
	end,
}
Vector2.zero = Vector2.new(0, 0)
Vector2.one = Vector2.new(1, 1)

local UD = valueType("UDim", { "Scale", "Offset" })
UDim = {
	new = function(s, o)
		return setmetatable({ Scale = s or 0, Offset = o or 0 }, UD)
	end,
}
local UD2 = valueType("UDim2", {})
UDim2 = {
	new = function(xs, xo, ys, yo)
		return setmetatable({ X = UDim.new(xs, xo), Y = UDim.new(ys, yo) }, UD2)
	end,
	fromScale = function(x, y)
		return UDim2.new(x, 0, y, 0)
	end,
	fromOffset = function(x, y)
		return UDim2.new(0, x, 0, y)
	end,
}

local function opaque(name)
	local mt = {
		__type = name,
		__index = function()
			return nil
		end,
	}
	return function(...)
		return setmetatable({ args = { ... } }, mt)
	end
end
TweenInfo = { new = opaque("TweenInfo") }
NumberRange = {
	new = function(min, max)
		return setmetatable({ Min = min, Max = max or min }, { __type = "NumberRange" })
	end,
}
NumberSequenceKeypoint = { new = opaque("NumberSequenceKeypoint") }
NumberSequence = { new = opaque("NumberSequence") }
ColorSequenceKeypoint = { new = opaque("ColorSequenceKeypoint") }
ColorSequence = { new = opaque("ColorSequence") }
PhysicalProperties = { new = opaque("PhysicalProperties") }
BrickColor = {
	new = opaque("BrickColor"),
}
Font = { new = opaque("Font"), fromEnum = opaque("Font"), fromName = opaque("Font") }
Rect = { new = opaque("Rect") }

local function paramsType(name, defaults)
	return {
		new = function()
			local t = table.clone(defaults)
			t.FilterDescendantsInstances = {}
			t.FilterType = E.enum("RaycastFilterType", "Exclude")
			return setmetatable(t, { __type = name })
		end,
	}
end
OverlapParams = paramsType("OverlapParams", {
	MaxParts = 0,
	RespectCanCollide = false,
})
RaycastParams = paramsType("RaycastParams", {
	RespectCanCollide = false,
	IgnoreWater = false,
})

-- Deterministic Random.
local RandomMT = { __type = "Random" }
RandomMT.__index = RandomMT
local function lcg(self)
	self.s = (self.s * 1103515245 + 12345) % 2147483648
	return self.s / 2147483648
end
function RandomMT:NextNumber(a, b)
	a, b = a or 0, b or 1
	return a + (b - a) * lcg(self)
end
function RandomMT:NextInteger(a, b)
	return a + math.floor(lcg(self) * (b - a + 1))
end
function RandomMT:NextUnitVector()
	return v3(lcg(self) - 0.5, lcg(self) - 0.5, lcg(self) - 0.5).Unit
end
function RandomMT:Shuffle(t)
	for i = #t, 2, -1 do
		local j = self:NextInteger(1, i)
		t[i], t[j] = t[j], t[i]
	end
end
function RandomMT:Clone()
	return setmetatable({ s = self.s }, RandomMT)
end
Random = {
	new = function(seed)
		return setmetatable({ s = (seed or 12345) % 2147483648 }, RandomMT)
	end,
}
math.random = (function()
	local r = Random.new(777)
	return function(a, b)
		if a == nil then
			return r:NextNumber()
		elseif b == nil then
			return r:NextInteger(1, a)
		end
		return r:NextInteger(a, b)
	end
end)()
math.randomseed = function() end

---------------------------------------------------------------------------
-- Scheduler (virtual time)
---------------------------------------------------------------------------
local now = 0
E.errors = {}
E.warnings = {}
E.logs = {}
E.quiet = false

local queue = {} -- { at, seq, thread, args }
local seq = 0

local function report(kind, message)
	local bucket = if kind == "error" then E.errors elseif kind == "warn" then E.warnings else E.logs
	table.insert(bucket, { t = now, msg = message })
	if not E.quiet or kind ~= "log" then
		nativePrint(
			string.format(
				"  [%7.2f] %s%s",
				now,
				if kind == "error" then "ERROR " elseif kind == "warn" then "WARN  " else "",
				message
			)
		)
	end
end
E.report = report

local function resume(thread, ...)
	local ok, err = coroutine.resume(thread, ...)
	if not ok then
		report("error", tostring(err) .. "\n" .. debug.traceback(thread))
	end
	return ok
end

local function schedule(at, thread, args)
	seq += 1
	table.insert(queue, { at = at, seq = seq, thread = thread, args = args })
end

local function wrapThread(fn)
	if type(fn) == "thread" then
		return fn
	end
	return coroutine.create(fn)
end

task = {}
function task.spawn(fn, ...)
	local thread = wrapThread(fn)
	resume(thread, ...)
	return thread
end
function task.defer(fn, ...)
	local thread = wrapThread(fn)
	schedule(now, thread, table.pack(...))
	return thread
end
function task.delay(t, fn, ...)
	local thread = wrapThread(fn)
	schedule(now + (t or 0), thread, table.pack(...))
	return thread
end
function task.wait(t)
	local thread = coroutine.running()
	local start = now
	schedule(now + math.max(t or 0, 1 / 60), thread, nil)
	coroutine.yield()
	return now - start
end
function task.cancel(thread)
	for i = #queue, 1, -1 do
		if queue[i].thread == thread then
			table.remove(queue, i)
		end
	end
	pcall(coroutine.close, thread)
end
function task.synchronize() end
function task.desynchronize() end
wait = task.wait
delay = task.delay
spawn = task.spawn

os.clock = function()
	return now
end
function time()
	return now
end
function tick()
	return 1.7e9 + now
end
os.time = function()
	return 1700000000 + math.floor(now)
end

print = function(...)
	local parts = {}
	for i = 1, select("#", ...) do
		parts[i] = tostring((select(i, ...)))
	end
	report("log", table.concat(parts, " "))
end
warn = function(...)
	local parts = {}
	for i = 1, select("#", ...) do
		parts[i] = tostring((select(i, ...)))
	end
	report("warn", table.concat(parts, " "))
end
E.rawPrint = nativePrint

function E.now()
	return now
end

-- Runs every task due up to `untilTime`, stepping `stepFn` each frame.
function E.runUntil(untilTime, stepFn, frame)
	frame = frame or 1 / 30
	while now < untilTime do
		local target = math.min(untilTime, now + frame)
		-- run due tasks in time order
		while true do
			local bestIndex, best = nil, nil
			for i, entry in queue do
				if
					entry.at <= target
					and (best == nil or entry.at < best.at or (entry.at == best.at and entry.seq < best.seq))
				then
					bestIndex, best = i, entry
				end
			end
			if not best then
				break
			end
			table.remove(queue, bestIndex)
			if best.at > now then
				now = best.at
			end
			if coroutine.status(best.thread) == "suspended" then
				if best.args then
					resume(best.thread, table.unpack(best.args, 1, best.args.n))
				else
					resume(best.thread)
				end
			end
		end
		local dt = target - now
		now = target
		if stepFn then
			stepFn(frame)
		end
		if E.stopped then
			return
		end
	end
end

---------------------------------------------------------------------------
-- Signals (RBXScriptSignal)
---------------------------------------------------------------------------
local SignalMT = { __type = "RBXScriptSignal" }
SignalMT.__index = SignalMT
local function newSignal()
	return setmetatable({ handlers = {} }, SignalMT)
end
function SignalMT:Connect(fn)
	local entry = { fn = fn, connected = true }
	table.insert(self.handlers, entry)
	local connection = setmetatable({ Connected = true }, { __type = "RBXScriptConnection" })
	local handlers = self.handlers
	function connection.Disconnect(c)
		c.Connected = false
		entry.connected = false
		local index = table.find(handlers, entry)
		if index then
			table.remove(handlers, index)
		end
	end
	return connection
end
function SignalMT:Once(fn)
	local connection
	connection = self:Connect(function(...)
		connection:Disconnect()
		fn(...)
	end)
	return connection
end
function SignalMT:Wait()
	local thread = coroutine.running()
	self:Once(function(...)
		task.spawn(thread, ...)
	end)
	return coroutine.yield()
end
function SignalMT:Fire(...)
	for _, entry in table.clone(self.handlers) do
		if entry.connected then
			task.spawn(entry.fn, ...)
		end
	end
end
E.newSignal = newSignal

---------------------------------------------------------------------------
-- Instances
---------------------------------------------------------------------------
local Classes = {
	-- class = parent class
	Instance = nil,
	PVInstance = "Instance",
	BasePart = "PVInstance",
	FormFactorPart = "BasePart",
	Part = "FormFactorPart",
	WedgePart = "FormFactorPart",
	MeshPart = "BasePart",
	SpawnLocation = "Part",
	Terrain = "BasePart",
	Model = "PVInstance",
	WorldRoot = "Model",
	Workspace = "WorldRoot",
	Folder = "Instance",
	Humanoid = "Instance",
	HumanoidDescription = "Instance",
	Animator = "Instance",
	Attachment = "Instance",
	Bone = "Attachment",
	JointInstance = "Instance",
	Weld = "JointInstance",
	Motor6D = "JointInstance",
	WeldConstraint = "Instance",
	Constraint = "Instance",
	LinearVelocity = "Constraint",
	AlignOrientation = "Constraint",
	Light = "Instance",
	PointLight = "Light",
	SpotLight = "Light",
	ParticleEmitter = "Instance",
	Trail = "Instance",
	Beam = "Instance",
	ProximityPrompt = "Instance",
	LayerCollector = "Instance",
	BillboardGui = "LayerCollector",
	SurfaceGui = "LayerCollector",
	GuiObject = "Instance",
	Frame = "GuiObject",
	TextLabel = "GuiObject",
	ImageLabel = "GuiObject",
	UICorner = "Instance",
	UIStroke = "Instance",
	UIGradient = "Instance",
	ValueBase = "Instance",
	IntValue = "ValueBase",
	NumberValue = "ValueBase",
	StringValue = "ValueBase",
	ObjectValue = "ValueBase",
	BoolValue = "ValueBase",
	LuaSourceContainer = "Instance",
	BaseScript = "LuaSourceContainer",
	Script = "BaseScript",
	LocalScript = "Script",
	ModuleScript = "LuaSourceContainer",
	RemoteEvent = "Instance",
	UnreliableRemoteEvent = "Instance",
	BindableEvent = "Instance",
	Sound = "Instance",
	Highlight = "Instance",
	SelectionBox = "Instance",
	Decal = "Instance",
	SpecialMesh = "Instance",
	Accessory = "Instance",
	Player = "Instance",
	Atmosphere = "Instance",
	DataModel = "Instance",
	ServiceProvider = "Instance",
}

local defaults = {
	BasePart = function()
		return {
			Size = v3(4, 1, 2),
			CFrame = CFrame.new(),
			Anchored = false,
			CanCollide = true,
			CanQuery = true,
			CanTouch = true,
			Transparency = 0,
			Massless = false,
			AssemblyLinearVelocity = v3(0, 0, 0),
			AssemblyAngularVelocity = v3(0, 0, 0),
			AssemblyMass = 1,
			Color = Color3.new(0.6, 0.6, 0.6),
			Material = E.enum("Material", "Plastic"),
			Shape = E.enum("PartType", "Block"),
			CastShadow = true,
			Reflectance = 0,
			LocalTransparencyModifier = 0,
		}
	end,
	Humanoid = function()
		return {
			Health = 100,
			MaxHealth = 100,
			WalkSpeed = 16,
			JumpPower = 50,
			JumpHeight = 7.2,
			HipHeight = 2,
			RigType = E.enum("HumanoidRigType", "R15"),
			AutoRotate = true,
			PlatformStand = false,
			Sit = false,
			BreakJointsOnDeath = true,
			RequiresNeck = true,
			DisplayDistanceType = E.enum("HumanoidDisplayDistanceType", "Viewer"),
			MoveDirection = v3(0, 0, 0),
			EvaluateStateMachine = true,
			UseJumpPower = true,
		}
	end,
	Model = function()
		return {
			PrimaryPart = nil,
			ModelStreamingMode = E.enum("ModelStreamingMode", "Default"),
			WorldPivot = CFrame.new(),
		}
	end,
	Attachment = function()
		return { CFrame = CFrame.new(), Position = v3(0, 0, 0) }
	end,
	ProximityPrompt = function()
		return { Enabled = true, MaxActivationDistance = 10, HoldDuration = 0 }
	end,
	ValueBase = function()
		return { Value = 0 }
	end,
	Light = function()
		return { Enabled = true, Brightness = 1, Range = 8 }
	end,
	ParticleEmitter = function()
		return { Enabled = true, Rate = 5 }
	end,
	Trail = function()
		return { Enabled = true }
	end,
	LinearVelocity = function()
		return { Enabled = true, PlaneVelocity = Vector2.new(0, 0), VectorVelocity = v3(0, 0, 0) }
	end,
	Player = function()
		return { UserId = 1, DisplayName = "Bot", Character = nil, Team = nil, AccountAge = 100 }
	end,
	HumanoidDescription = function()
		return {}
	end,
	GuiObject = function()
		return {
			Size = UDim2.new(0, 100, 0, 100),
			Position = UDim2.new(0, 0, 0, 0),
			Visible = true,
			BackgroundTransparency = 0,
			Rotation = 0,
			ZIndex = 1,
		}
	end,
	LayerCollector = function()
		return { Enabled = true }
	end,
}

local InstanceMT = { __type = "Instance" }
local methods = {}
local nextId = 0

local function superOf(className)
	if E.api and E.api.classes[className] then
		return E.api.classes[className].s
	end
	return Classes[className]
end
local function isA(className, target)
	local current = className
	while current do
		if current == target then
			return true
		end
		current = superOf(current)
	end
	return false
end

local function props(self)
	return rawget(self, "__props")
end

-- Per-class getters / setters.
local getters = {}
local setters = {}

local function collectDefaults(className)
	local result = {}
	local chain = {}
	local current = className
	while current do
		table.insert(chain, 1, current)
		current = superOf(current)
	end
	for _, c in chain do
		if defaults[c] then
			for k, val in defaults[c]() do
				result[k] = val
			end
		end
	end
	return result
end

local tagIndex = {} -- tag -> ordered list of instances
local tagSignals = {}

local function newInstance(className, parent)
	assert(
		Classes[className] ~= nil or className == "Instance" or (E.api and E.api.classes[className]),
		"fake engine: unknown class " .. tostring(className)
	)
	nextId += 1
	local p = collectDefaults(className)
	p.Name = className
	p.ClassName = className
	p.Archivable = true
	local self = setmetatable({
		__props = p,
		__children = {},
		__attributes = {},
		__tags = {},
		__events = {},
		__id = nextId,
		__propSignals = {},
		__attrSignals = {},
	}, InstanceMT)
	if parent then
		self.Parent = parent
	end
	return self
end
E.newInstance = newInstance

local function event(self, name)
	local events = rawget(self, "__events")
	local signal = events[name]
	if not signal then
		signal = newSignal()
		events[name] = signal
	end
	return signal
end
E.event = event

local eventNames = {
	Destroying = true,
	ChildAdded = true,
	ChildRemoved = true,
	DescendantAdded = true,
	DescendantRemoving = true,
	AncestryChanged = true,
	AttributeChanged = true,
	Changed = true,
	-- Humanoid
	Died = true,
	HealthChanged = true,
	MoveToFinished = true,
	StateChanged = true,
	Running = true,
	-- BasePart
	Touched = true,
	TouchEnded = true,
	-- Player
	CharacterAdded = true,
	CharacterRemoving = true,
	CharacterAppearanceLoaded = true,
	Chatted = true,
	-- remotes
	OnServerEvent = true,
	OnClientEvent = true,
	Event = true,
	-- prompts
	Triggered = true,
	PromptShown = true,
	PromptHidden = true,
	TriggerEnded = true,
	-- misc
	Heartbeat = true,
	Stepped = true,
	RenderStepped = true,
	PlayerAdded = true,
	PlayerRemoving = true,
}

-- Strict member checks against Roblox's API dump (E.api, optional).
local primitiveTypes = {
	bool = "boolean",
	float = "number",
	double = "number",
	int = "number",
	int64 = "number",
	string = "string",
}
local function apiMember(className, key)
	local api = E.api
	if not api then
		return nil, false
	end
	local c = className
	local known = false
	while c do
		local cls = api.classes[c]
		if not cls then
			return nil, known
		end
		known = true
		local m = cls.m[key]
		if m then
			return m, true
		end
		c = cls.s
	end
	return nil, known
end
E.apiMember = apiMember

local function checkWrite(self, key, value)
	local className = rawget(self, "__props").ClassName
	local member, known = apiMember(className, key)
	if not known then
		return
	end
	if not member or member.k ~= "P" then
		error(`{key} is not a valid member of {className} "{rawget(self, "__props").Name}"`, 3)
	end
	if member.ro and key ~= "Parent" then
		error(`Unable to assign property {key}. Property is read only`, 3)
	end
	local t = typeof(value)
	if member.c == "Primitive" then
		local want = primitiveTypes[member.t]
		if want and t ~= want then
			error(`Unable to assign property {key}. {member.t} expected, got {t}`, 3)
		end
	elseif member.c == "Enum" then
		if typeof(value) ~= "EnumItem" or value.EnumType ~= member.t then
			error(`Unable to assign property {key}. Enum.{member.t} expected, got {tostring(value)}`, 3)
		end
	elseif member.c == "Class" then
		if value ~= nil and t ~= "Instance" then
			error(`Unable to assign property {key}. Instance expected, got {t}`, 3)
		end
	elseif member.c == "DataType" then
		local simple = {
			Vector3 = true,
			CFrame = true,
			Color3 = true,
			UDim2 = true,
			UDim = true,
			Vector2 = true,
			NumberSequence = true,
			ColorSequence = true,
			NumberRange = true,
		}
		if simple[member.t] and t ~= member.t then
			error(`Unable to assign property {key}. {member.t} expected, got {t}`, 3)
		end
	end
end
E.strictErrors = 0

InstanceMT.__index = function(self, key)
	local method = methods[key]
	if method then
		if E.api then
			local className = rawget(self, "__props").ClassName
			local member, known = apiMember(className, key)
			if known and (not member or (member.k ~= "F" and member.k ~= "P")) then
				error(`{key} is not a valid member of {className} "{rawget(self, "__props").Name}"`, 2)
			end
		end
		return method
	end
	local className = rawget(self, "__props").ClassName
	local getter = getters[key]
	if getter then
		local value, handled = getter(self, className)
		if handled then
			return value
		end
	end
	local p = rawget(self, "__props")
	local value = p[key]
	if value ~= nil then
		return value
	end
	if eventNames[key] then
		return event(self, key)
	end
	for _, child in rawget(self, "__children") do
		if rawget(child, "__props").Name == key then
			return child
		end
	end
	if E.api then
		local member, known = apiMember(className, key)
		if known and not member then
			error(`{key} is not a valid member of {className} "{p.Name}"`, 2)
		end
		if member and member.k == "E" then
			return event(self, key)
		end
		if member and member.k == "F" then
			-- Real API method with no fake behaviour (cosmetic calls like
			-- ParticleEmitter:Emit): accept it and note it once.
			E.unimplemented = E.unimplemented or {}
			E.unimplemented[className .. ":" .. key] = true
			return function() end
		end
	end
	return nil
end

local function fireChanged(self, key)
	local sig = rawget(self, "__propSignals")[key]
	if sig then
		sig:Fire()
	end
	local changed = rawget(self, "__events").Changed
	if changed then
		changed:Fire(key)
	end
end

InstanceMT.__newindex = function(self, key, value)
	if E.api then
		checkWrite(self, key, value)
	end
	local setter = setters[key]
	if setter and setter(self, value, rawget(self, "__props").ClassName) then
		fireChanged(self, key)
		return
	end
	local p = rawget(self, "__props")
	if p[key] ~= value then
		p[key] = value
		fireChanged(self, key)
	end
end
InstanceMT.__tostring = function(self)
	return rawget(self, "__props").Name
end

local function descendants(self, out)
	for _, child in rawget(self, "__children") do
		table.insert(out, child)
		descendants(child, out)
	end
	return out
end

local function isDescendantOf(self, ancestor)
	local current = rawget(self, "__props").Parent
	while current do
		if current == ancestor then
			return true
		end
		current = rawget(current, "__props").Parent
	end
	return false
end

-- Parent ---------------------------------------------------------------
setters.Parent = function(self, parent)
	if rawget(self, "__destroyed") then
		error(`The Parent property of {self.Name} is locked`, 3)
	end
	local p = props(self)
	local old = p.Parent
	if old == parent then
		return true
	end
	if parent == self or (parent and isDescendantOf(parent, self)) then
		error("Attempt to set parent creating a cycle", 3)
	end
	if old then
		local siblings = rawget(old, "__children")
		local index = table.find(siblings, self)
		if index then
			table.remove(siblings, index)
		end
		local ev = rawget(old, "__events").ChildRemoved
		if ev then
			ev:Fire(self)
		end
	end
	p.Parent = parent
	if parent then
		table.insert(rawget(parent, "__children"), self)
		local ev = rawget(parent, "__events").ChildAdded
		if ev then
			ev:Fire(self)
		end
		local ancestor = parent
		while ancestor do
			local dev = rawget(ancestor, "__events").DescendantAdded
			if dev then
				dev:Fire(self)
			end
			ancestor = props(ancestor).Parent
		end
	end
	local ac = rawget(self, "__events").AncestryChanged
	if ac then
		ac:Fire(self, parent)
	end
	return true
end

-- BasePart geometry ----------------------------------------------------
getters.Position = function(self, className)
	if isA(className, "BasePart") then
		return props(self).CFrame.p, true
	end
	return nil, false
end
getters.Orientation = function(self, className)
	if isA(className, "BasePart") then
		return v3(0, 0, 0), true
	end
	return nil, false
end

local function moveAssembly(root, newCF)
	-- Moving a HumanoidRootPart carries its rig (and welded weapon) with it.
	local old = props(root).CFrame
	props(root).CFrame = newCF
	local model = props(root).Parent
	if props(root).Name == "HumanoidRootPart" and model then
		local delta = newCF * old:Inverse()
		for _, d in descendants(model, {}) do
			if d ~= root and isA(props(d).ClassName, "BasePart") and not props(d).Anchored then
				props(d).CFrame = delta * props(d).CFrame
			end
		end
	end
end

setters.CFrame = function(self, value, className)
	if isA(className, "BasePart") then
		assert(typeof(value) == "CFrame", "CFrame expected, got " .. typeof(value))
		moveAssembly(self, value)
		return true
	end
	return false
end
setters.Position = function(self, value, className)
	if isA(className, "BasePart") then
		assert(typeof(value) == "Vector3", "Vector3 expected for Position")
		local old = props(self).CFrame
		moveAssembly(self, cf(value, old.m))
		return true
	end
	return false
end
setters.Orientation = function(self, value, className)
	if isA(className, "BasePart") then
		local old = props(self).CFrame
		moveAssembly(
			self,
			CFrame.new(old.p)
				* CFrame.fromEulerAnglesYXZ(math.rad(value.X), math.rad(value.Y), math.rad(value.Z))
		)
		return true
	end
	return false
end

-- Humanoid health --------------------------------------------------------
local function humanoidDie(self)
	if rawget(self, "__dead") then
		return
	end
	rawset(self, "__dead", true)
	props(self).__state = E.enum("HumanoidStateType", "Dead")
	event(self, "Died"):Fire()
end
setters.Health = function(self, value, className)
	if className ~= "Humanoid" then
		return false
	end
	local p = props(self)
	if rawget(self, "__dead") then
		return true
	end
	assert(type(value) == "number" and value == value, "Health must be a number")
	local clamped = math.clamp(value, 0, p.MaxHealth)
	if clamped ~= p.Health then
		p.Health = clamped
		event(self, "HealthChanged"):Fire(clamped)
	end
	if clamped <= 0 then
		humanoidDie(self)
	end
	return true
end
setters.MaxHealth = function(self, value, className)
	if className ~= "Humanoid" then
		return false
	end
	local p = props(self)
	p.MaxHealth = value
	if p.Health > value then
		setters.Health(self, value, className)
	end
	return true
end

-- Methods ----------------------------------------------------------------
function methods.IsA(self, className)
	return isA(props(self).ClassName, className)
end
function methods.GetChildren(self)
	return table.clone(rawget(self, "__children"))
end
function methods.GetDescendants(self)
	return descendants(self, {})
end
function methods.FindFirstChild(self, name, recursive)
	for _, child in rawget(self, "__children") do
		if props(child).Name == name then
			return child
		end
	end
	if recursive then
		for _, child in rawget(self, "__children") do
			local found = child:FindFirstChild(name, true)
			if found then
				return found
			end
		end
	end
	return nil
end
function methods.FindFirstChildOfClass(self, className)
	for _, child in rawget(self, "__children") do
		if props(child).ClassName == className then
			return child
		end
	end
	return nil
end
function methods.FindFirstChildWhichIsA(self, className, recursive)
	for _, child in rawget(self, "__children") do
		if isA(props(child).ClassName, className) then
			return child
		end
	end
	if recursive then
		for _, child in rawget(self, "__children") do
			local found = child:FindFirstChildWhichIsA(className, true)
			if found then
				return found
			end
		end
	end
	return nil
end
function methods.FindFirstAncestorOfClass(self, className)
	local current = props(self).Parent
	while current do
		if props(current).ClassName == className then
			return current
		end
		current = props(current).Parent
	end
	return nil
end
function methods.FindFirstAncestorWhichIsA(self, className)
	local current = props(self).Parent
	while current do
		if isA(props(current).ClassName, className) then
			return current
		end
		current = props(current).Parent
	end
	return nil
end
function methods.FindFirstAncestor(self, name)
	local current = props(self).Parent
	while current do
		if props(current).Name == name then
			return current
		end
		current = props(current).Parent
	end
	return nil
end
function methods.WaitForChild(self, name, timeout)
	local found = self:FindFirstChild(name)
	if found then
		return found
	end
	local deadline = now + (timeout or 5)
	while now < deadline or timeout == nil do
		task.wait(1 / 30)
		found = self:FindFirstChild(name)
		if found then
			return found
		end
		if timeout == nil and now > deadline then
			warn(`Infinite yield possible on '{self:GetFullName()}:WaitForChild("{name}")'`)
			deadline = math.huge
		end
	end
	return nil
end
function methods.IsDescendantOf(self, ancestor)
	return isDescendantOf(self, ancestor)
end
function methods.IsAncestorOf(self, descendant)
	return isDescendantOf(descendant, self)
end
function methods.GetFullName(self)
	local names = {}
	local current = self
	while current and props(current).ClassName ~= "DataModel" do
		table.insert(names, 1, props(current).Name)
		current = props(current).Parent
	end
	return table.concat(names, ".")
end
function methods.SetAttribute(self, name, value)
	assert(
		type(name) == "string"
			and #name <= 100
			and string.match(name, "^[%w_]+$")
			and string.sub(name, 1, 3) ~= "RBX",
		`SetAttribute: invalid attribute name {tostring(name)}`
	)
	local t = typeof(value)
	assert(
		value == nil
			or t == "number"
			or t == "string"
			or t == "boolean"
			or t == "Vector3"
			or t == "CFrame"
			or t == "Color3"
			or t == "UDim2"
			or t == "NumberRange"
			or t == "Vector2",
		`SetAttribute {name}: unsupported type {t}`
	)
	if type(value) == "number" then
		assert(value == value, `SetAttribute {name}: NaN`)
	end
	local attrs = rawget(self, "__attributes")
	if attrs[name] ~= value then
		attrs[name] = value
		local sig = rawget(self, "__attrSignals")[name]
		if sig then
			sig:Fire()
		end
		local ac = rawget(self, "__events").AttributeChanged
		if ac then
			ac:Fire(name)
		end
	end
end
function methods.GetAttribute(self, name)
	return rawget(self, "__attributes")[name]
end
function methods.GetAttributes(self)
	return table.clone(rawget(self, "__attributes"))
end
function methods.GetAttributeChangedSignal(self, name)
	local sigs = rawget(self, "__attrSignals")
	sigs[name] = sigs[name] or newSignal()
	return sigs[name]
end
function methods.GetPropertyChangedSignal(self, name)
	local sigs = rawget(self, "__propSignals")
	sigs[name] = sigs[name] or newSignal()
	return sigs[name]
end
function methods.AddTag(self, tag)
	local tags = rawget(self, "__tags")
	if not tags[tag] then
		tags[tag] = true
		tagIndex[tag] = tagIndex[tag] or {}
		table.insert(tagIndex[tag], self)
		if tagSignals[tag] then
			tagSignals[tag]:Fire(self)
		end
	end
end
function methods.RemoveTag(self, tag)
	local tags = rawget(self, "__tags")
	if tags[tag] then
		tags[tag] = nil
		local list = tagIndex[tag]
		local index = list and table.find(list, self)
		if index then
			table.remove(list, index)
		end
	end
end
function methods.HasTag(self, tag)
	return rawget(self, "__tags")[tag] == true
end
function methods.GetTags(self)
	local result = {}
	for tag in rawget(self, "__tags") do
		table.insert(result, tag)
	end
	return result
end
function methods.ClearAllChildren(self)
	for _, child in table.clone(rawget(self, "__children")) do
		child:Destroy()
	end
end
function methods.Destroy(self)
	if rawget(self, "__destroyed") then
		return
	end
	event(self, "Destroying"):Fire()
	for _, child in table.clone(rawget(self, "__children")) do
		child:Destroy()
	end
	self.Parent = nil
	rawset(self, "__destroyed", true)
	for tag in table.clone(rawget(self, "__tags")) do
		methods.RemoveTag(self, tag)
	end
	for _, sig in rawget(self, "__events") do
		sig.handlers = {}
	end
end
function methods.Remove(self)
	self.Parent = nil
end
function methods.Clone(self)
	if props(self).Archivable == false then
		return nil
	end
	local copy = newInstance(props(self).ClassName)
	for k, val in props(self) do
		if k ~= "Parent" then
			props(copy)[k] = val
		end
	end
	for k, val in rawget(self, "__attributes") do
		rawget(copy, "__attributes")[k] = val
	end
	for tag in rawget(self, "__tags") do
		methods.AddTag(copy, tag)
	end
	for _, child in rawget(self, "__children") do
		local c = child:Clone()
		if c then
			c.Parent = copy
		end
	end
	return copy
end

-- BasePart
function methods.CanSetNetworkOwnership(self)
	return not props(self).Anchored, nil
end
function methods.SetNetworkOwner(self, owner)
	rawset(self, "__owner", owner)
end
function methods.GetNetworkOwner(self)
	return rawget(self, "__owner")
end
function methods.SetNetworkOwnershipAuto(self) end
function methods.ApplyImpulse(self, impulse)
	props(self).AssemblyLinearVelocity = props(self).AssemblyLinearVelocity + impulse
end
function methods.GetMass(self)
	return 1
end
function methods.GetConnectedParts(self)
	return { self }
end
function methods.GetTouchingParts(self)
	return {}
end

-- Model
local function modelPivotPart(self)
	local p = props(self)
	return p.PrimaryPart
		or self:FindFirstChild("HumanoidRootPart")
		or self:FindFirstChildWhichIsA("BasePart", true)
end
function methods.GetPivot(self)
	local className = props(self).ClassName
	if isA(className, "BasePart") then
		return props(self).CFrame
	end
	local pivotPart = modelPivotPart(self)
	return if pivotPart then props(pivotPart).CFrame else props(self).WorldPivot
end
function methods.PivotTo(self, target)
	local className = props(self).ClassName
	if isA(className, "BasePart") then
		moveAssembly(self, target)
		return
	end
	local current = self:GetPivot()
	local delta = target * current:Inverse()
	for _, d in descendants(self, {}) do
		if isA(props(d).ClassName, "BasePart") then
			props(d).CFrame = delta * props(d).CFrame
		end
	end
	props(self).WorldPivot = target
end
function methods.ScaleTo(self, scale)
	local old = rawget(self, "__scale") or 1
	local factor = scale / old
	rawset(self, "__scale", scale)
	local pivot = self:GetPivot()
	for _, d in descendants(self, {}) do
		if isA(props(d).ClassName, "BasePart") then
			local p = props(d)
			p.Size = p.Size * factor
			local offset = pivot:PointToObjectSpace(p.CFrame.p) * factor
			p.CFrame = cf(pivot * offset, p.CFrame.m)
		end
	end
	local humanoid = self:FindFirstChildOfClass("Humanoid")
	if humanoid then
		props(humanoid).HipHeight *= factor
	end
end
function methods.GetScale(self)
	return rawget(self, "__scale") or 1
end
function methods.GetBoundingBox(self)
	local minV, maxV = v3(math.huge, math.huge, math.huge), v3(-math.huge, -math.huge, -math.huge)
	for _, d in descendants(self, {}) do
		if isA(props(d).ClassName, "BasePart") then
			local p = props(d)
			minV = minV:Min(p.CFrame.p - p.Size / 2)
			maxV = maxV:Max(p.CFrame.p + p.Size / 2)
		end
	end
	if minV.X == math.huge then
		return CFrame.new(), v3(0, 0, 0)
	end
	return CFrame.new((minV + maxV) / 2), maxV - minV
end
function methods.GetExtentsSize(self)
	local _, size = self:GetBoundingBox()
	return size
end
function methods.SetPrimaryPartCFrame(self, target)
	self:PivotTo(target)
end
function methods.GetPrimaryPartCFrame(self)
	return self:GetPivot()
end

-- Humanoid
function methods.TakeDamage(self, amount)
	assert(props(self).ClassName == "Humanoid", "TakeDamage on non-Humanoid")
	assert(type(amount) == "number" and amount == amount, "TakeDamage: bad amount")
	local model = props(self).Parent
	if model and model:FindFirstChildOfClass("ForceField") then
		return
	end
	self.Health = props(self).Health - amount
end
function methods.GetState(self)
	if props(self).ClassName ~= "Humanoid" then
		error("GetState is not a valid member", 2)
	end
	return props(self).__state or E.enum("HumanoidStateType", "Running")
end
function methods.ChangeState(self, state)
	if state == E.enum("HumanoidStateType", "Dead") then
		props(self).Health = 0
		humanoidDie(self)
		return
	end
	if not rawget(self, "__dead") then
		props(self).__state = state
	end
end
function methods.SetStateEnabled() end
function methods.GetStateEnabled()
	return true
end
function methods.MoveTo(self, position, part)
	assert(typeof(position) == "Vector3", "MoveTo expects a Vector3")
	rawset(self, "__moveTarget", position)
	rawset(self, "__moveStarted", now)
	rawset(self, "__moveDir", nil)
end
function methods.Move(self, direction)
	rawset(self, "__moveDir", direction)
	rawset(self, "__moveTarget", nil)
end
function methods.LoadAnimation(self)
	return E.fakeTrack()
end
function methods.GetPlayingAnimationTracks()
	return {}
end
function methods.ApplyDescription() end
function methods.GetAppliedDescription()
	return newInstance("HumanoidDescription")
end
function methods.UnequipTools() end
function methods.EquipTool() end
function methods.BuildRigFromAttachments() end

function E.fakeTrack()
	local track = {
		Length = 1,
		IsPlaying = false,
		Looped = false,
		Priority = nil,
		Stopped = newSignal(),
		Ended = newSignal(),
	}
	function track.Play(t)
		t.IsPlaying = true
	end
	function track.Stop(t)
		t.IsPlaying = false
	end
	function track.AdjustSpeed() end
	function track.AdjustWeight() end
	function track.GetMarkerReachedSignal()
		return newSignal()
	end
	return track
end

-- Remotes
function methods.FireClient(self, player, ...)
	assert(props(player).ClassName == "Player", `{self.Name}:FireClient needs a Player`)
	E.onRemote(self, player, ...)
end
function methods.FireAllClients(self, ...)
	E.onRemote(self, "all", ...)
end
function methods.FireServer(self, ...)
	E.onRemote(self, "server", ...)
end
function methods.Fire(self, ...)
	event(self, "Event"):Fire(...)
end

-- Player
function methods.Kick(self, message)
	report("warn", `PLAYER KICKED: {message}`)
	E.kicked = message
end
function methods.LoadCharacter(self)
	E.loadCharacter(self)
end
function methods.GetMouse() end
function methods.GetRankInGroup()
	return 0
end
function methods.IsInGroup()
	return false
end

-- Terrain (no-op geometry; collision handled as a plane at E.groundY)
for _, name in
	{
		"FillBlock",
		"FillBall",
		"FillCylinder",
		"FillWedge",
		"FillRegion",
		"Clear",
		"ReplaceMaterial",
		"SetMaterialColor",
		"WriteVoxels",
		"FillRegion",
	}
do
	methods[name] = function(self)
		assert(props(self).ClassName == "Terrain", name .. " only exists on Terrain")
	end
end

Instance = {
	new = function(className, parent)
		if E.api and not E.api.classes[className] then
			error(`Unable to create an Instance of type "{className}"`, 2)
		end
		return newInstance(className, parent)
	end,
}

---------------------------------------------------------------------------
-- Spatial queries
---------------------------------------------------------------------------
E.groundY = 0 -- terrain surface (a horizontal plane)
E.workspaceRoot = nil

local function allParts()
	local result = {}
	for _, d in descendants(E.workspaceRoot, {}) do
		if isA(props(d).ClassName, "BasePart") and props(d).ClassName ~= "Terrain" then
			table.insert(result, d)
		end
	end
	return result
end
E.allParts = allParts

local function filtered(part, params)
	local list = params.FilterDescendantsInstances or {}
	local inList = false
	for _, inst in list do
		if part == inst or isDescendantOf(part, inst) then
			inList = true
			break
		end
	end
	if params.FilterType == E.enum("RaycastFilterType", "Include") then
		return not inList
	end
	return inList
end

-- Ray vs oriented box (slab test in object space). Returns t in [0,1] or nil.
local function rayBox(origin, dir, part)
	local p = props(part)
	local o = p.CFrame:PointToObjectSpace(origin)
	local d = p.CFrame:VectorToObjectSpace(dir)
	local h = p.Size / 2
	local tmin, tmax = 0, 1
	local normalAxis, normalSign = nil, 1
	for _, axis in { "X", "Y", "Z" } do
		local oa, da, ha = o[axis], d[axis], h[axis]
		if math.abs(da) < 1e-9 then
			if oa < -ha or oa > ha then
				return nil
			end
		else
			local t1, t2 = (-ha - oa) / da, (ha - oa) / da
			local sign = -1
			if t1 > t2 then
				t1, t2 = t2, t1
				sign = 1
			end
			if t1 > tmin then
				tmin = t1
				normalAxis, normalSign = axis, sign
			end
			tmax = math.min(tmax, t2)
			if tmin > tmax then
				return nil
			end
		end
	end
	if not normalAxis then
		return nil -- origin inside the box: Roblox ignores the part it starts in
	end
	local n = v3(0, 0, 0)
	if normalAxis == "X" then
		n = v3(normalSign, 0, 0)
	elseif normalAxis == "Y" then
		n = v3(0, normalSign, 0)
	else
		n = v3(0, 0, normalSign)
	end
	return tmin, p.CFrame:VectorToWorldSpace(n)
end

E.raycastCount = 0
function E.raycast(origin, direction, params)
	E.raycastCount += 1
	params = params or RaycastParams.new()
	local bestT, bestPart, bestNormal = math.huge, nil, nil
	for _, part in E.allParts() do
		local p = props(part)
		if
			p.CanQuery ~= false
			and not (params.RespectCanCollide and not p.CanCollide)
			and not filtered(part, params)
		then
			local t, n = rayBox(origin, direction, part)
			if t and t < bestT then
				bestT, bestPart, bestNormal = t, part, n
			end
		end
	end
	-- terrain plane
	if direction.Y ~= 0 then
		local t = (E.groundY - origin.Y) / direction.Y
		if t >= 0 and t <= 1 and t < bestT and origin.Y >= E.groundY - 0.01 then
			bestT, bestPart, bestNormal = t, E.terrain, v3(0, 1, 0)
		end
	end
	if not bestPart then
		return nil
	end
	local position = origin + direction * bestT
	return setmetatable({
		Instance = bestPart,
		Position = position,
		Normal = bestNormal,
		Distance = (direction * bestT).Magnitude,
		Material = if bestPart == E.terrain then E.enum("Material", "Grass") else props(bestPart).Material,
	}, { __type = "RaycastResult" })
end

-- Oriented box overlap (separating axis theorem).
local function boxAxes(cfv)
	return { cfv.RightVector, cfv.UpVector, -cfv.LookVector }
end
local function overlapOBB(cfA, sizeA, cfB, sizeB)
	local axesA, axesB = boxAxes(cfA), boxAxes(cfB)
	local ha, hb = sizeA / 2, sizeB / 2
	local extA = { ha.X, ha.Y, ha.Z }
	local extB = { hb.X, hb.Y, hb.Z }
	local d = cfB.p - cfA.p
	local axes = {}
	for _, a in axesA do
		table.insert(axes, a)
	end
	for _, b in axesB do
		table.insert(axes, b)
	end
	for _, a in axesA do
		for _, b in axesB do
			local c = a:Cross(b)
			if c.Magnitude > 1e-6 then
				table.insert(axes, c.Unit)
			end
		end
	end
	for _, axis in axes do
		local ra, rb = 0, 0
		for i = 1, 3 do
			ra += extA[i] * math.abs(axesA[i]:Dot(axis))
			rb += extB[i] * math.abs(axesB[i]:Dot(axis))
		end
		if math.abs(d:Dot(axis)) > ra + rb then
			return false
		end
	end
	return true
end
E.overlapOBB = overlapOBB

function E.partsInBox(cframe, size, params)
	params = params or OverlapParams.new()
	local result = {}
	for _, part in E.allParts() do
		local p = props(part)
		if
			p.CanQuery ~= false
			and not (params.RespectCanCollide and not p.CanCollide)
			and not filtered(part, params)
		then
			if overlapOBB(cframe, size, p.CFrame, p.Size) then
				table.insert(result, part)
			end
		end
	end
	return result
end

function E.partsInRadius(position, radius, params)
	params = params or OverlapParams.new()
	local result = {}
	for _, part in E.allParts() do
		local p = props(part)
		if
			p.CanQuery ~= false
			and not (params.RespectCanCollide and not p.CanCollide)
			and not filtered(part, params)
		then
			local local_ = p.CFrame:PointToObjectSpace(position)
			local h = p.Size / 2
			local closest = v3(
				math.clamp(local_.X, -h.X, h.X),
				math.clamp(local_.Y, -h.Y, h.Y),
				math.clamp(local_.Z, -h.Z, h.Z)
			)
			if (closest - local_).Magnitude <= radius then
				table.insert(result, part)
			end
		end
	end
	return result
end

---------------------------------------------------------------------------
-- Tag service helpers
---------------------------------------------------------------------------
function E.getTagged(tag)
	return table.clone(tagIndex[tag] or {})
end
function E.tagAddedSignal(tag)
	tagSignals[tag] = tagSignals[tag] or newSignal()
	return tagSignals[tag]
end

function E.installApi(api)
	E.api = api
	Enum = setmetatable({}, {
		__index = function(_, enumName)
			local items = api.enums[enumName]
			if not items then
				error(`{enumName} is not a valid EnumItem type`, 2)
			end
			return setmetatable({}, {
				__index = function(_, item)
					if item == "GetEnumItems" then
						return function()
							local list = {}
							for name in items do
								table.insert(list, E.enum(enumName, name))
							end
							return list
						end
					end
					local legacy = api.legacy and api.legacy[enumName]
					if items[item] == nil and not (legacy and legacy[item]) then
						error(`{item} is not a valid member of "Enum.{enumName}"`, 2)
					end
					return E.enum(enumName, item)
				end,
			})
		end,
	})
end
E.isA = isA
E.getters = getters
E.Classes = Classes
E.methods = methods
E.props = props
E.descendants = descendants
E.isDescendantOf = isDescendantOf
E.cf = cf
E.v3 = v3

return E
