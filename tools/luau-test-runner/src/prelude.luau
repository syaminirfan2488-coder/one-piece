-- Engine stand-ins for pure-logic modules. Anything that needs real engine
-- behaviour (physics, instances, networking) is out of scope for these tests.

local clock = 0
os.clock = function()
	return clock
end
function __advance(seconds)
	clock += seconds
end

Vector3 = {}
Vector3.__index = Vector3
function Vector3.new(x, y, z)
	return setmetatable({ X = x or 0, Y = y or 0, Z = z or 0 }, Vector3)
end
Vector3.one = Vector3.new(1, 1, 1)
Vector3.zero = Vector3.new(0, 0, 0)

Color3 = {}
function Color3.fromRGB(r, g, b)
	return { R = r / 255, G = g / 255, B = b / 255 }
end
function Color3.new(r, g, b)
	return { R = r, G = g, B = b }
end

-- Just enough of `game` for config modules that ask RunService:IsStudio().
local fakeServices = {
	RunService = {
		IsStudio = function()
			return false
		end,
	},
	-- ModelUtil requires it at load time; tag lookups are never made in tests.
	CollectionService = {
		HasTag = function()
			return false
		end,
	},
}
game = {
	GetService = function(_, name)
		return fakeServices[name] or error("service not stubbed: " .. tostring(name))
	end,
}

-- Enum.KeyCode.Q etc. become unique strings like "KeyCode.Q".
Enum = setmetatable({}, {
	__index = function(_, enumName)
		return setmetatable({}, {
			__index = function(_, item)
				return enumName .. "." .. item
			end,
		})
	end,
})

task = {
	spawn = function(fn, ...)
		if type(fn) == "thread" then
			return coroutine.resume(fn, ...)
		end
		return fn(...)
	end,
	defer = function(fn, ...)
		return fn(...)
	end,
}

-- Virtual instance tree over src/shared, mounted like Rojo does.
local Node = {}
Node.__index = function(self, key)
	local raw = rawget(Node, key)
	if raw then
		return raw
	end
	local path = rawget(self, "__path") .. "/" .. key
	if __exists(path .. ".luau") then
		return setmetatable({ Name = key, Parent = self, __path = path, __file = path .. ".luau" }, Node)
	elseif __exists(path) then
		return setmetatable({ Name = key, Parent = self, __path = path }, Node)
	end
	error("no child " .. key .. " under " .. rawget(self, "__path"), 2)
end

local sharedRoot = setmetatable({ Name = "Shared", __path = __SHARED_ROOT }, Node)
SHARED = sharedRoot
-- Pure server modules (server/AI/BossLogic, server/Utilities/RewardCalculator).
SERVER = setmetatable({ Name = "Server", __path = __SERVER_ROOT }, Node)
-- Server modules reach shared code through ReplicatedStorage.Shared.
fakeServices.ReplicatedStorage = { Shared = sharedRoot }

local cache = {}
local nativeRequire = require
function require(target)
	if type(target) == "table" and rawget(target, "__file") then
		local file = rawget(target, "__file")
		if cache[file] == nil then
			local chunk = __compile(__readFile(file), file)
			-- Each module sees its own `script`.
			local env = setmetatable({ script = target }, { __index = _G })
			setfenv(chunk, env)
			cache[file] = chunk()
		end
		return cache[file]
	end
	return nativeRequire(target)
end

-- Tiny test framework ------------------------------------------------------

__results = { passed = 0, failed = 0 }
local currentSuite = ""

function describe(name, fn)
	currentSuite = name
	fn()
end

function it(name, fn)
	local ok, err = pcall(fn)
	if ok then
		__results.passed += 1
		print("  PASS  " .. currentSuite .. " :: " .. name)
	else
		__results.failed += 1
		print("  FAIL  " .. currentSuite .. " :: " .. name .. "\n        " .. tostring(err))
	end
end

function expectEqual(actual, expected, label)
	if actual ~= expected then
		error(string.format("%s: expected %s, got %s", label or "value", tostring(expected), tostring(actual)), 2)
	end
end
