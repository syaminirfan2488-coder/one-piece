--[[
	Server Bootstrap
	Loads services in dependency order, then runs Init (wire-up; no work that
	depends on another service having started) and Start (loops, listeners).

	* Any require/Init failure stops the boot with the service name in the
	  error, so a half-started server never accepts players silently.
	* A Start failure is reported with the service name; other services keep
	  running.
	* When Init has finished everywhere, ReplicatedStorage gets the attributes
	  ServerReady = true and GameVersion, which clients wait for.

	To add a service: create Services/<Name>.luau with optional Init/Start
	methods and insert its name into ORDER after everything it requires.
	See docs/ARCHITECTURE.md (dependency map) and docs/DEVELOPMENT.md.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)

local Services = script.Parent:WaitForChild("Services")

local ORDER = {
	"AntiExploitService",
	"PlayerDataService",
	"MapService",
	"CharacterService",
	"CombatService",
	"EnemyService",
	"RewardService",
	"BossService",
	"NPCService",
	"QuestService",
}

local bootStart = os.clock()

local function run(name: string, phase: string, fn: () -> ())
	local ok, err = xpcall(fn, debug.traceback)
	if not ok then
		error(`[Bootstrap] {name}:{phase} failed - server boot aborted\n{err}`, 0)
	end
end

local loaded = {}
for _, name in ORDER do
	local module = Services:FindFirstChild(name)
	assert(module and module:IsA("ModuleScript"), `[Bootstrap] missing service {name}`)
	run(name, "require", function()
		loaded[name] = require(module)
	end)
end

for _, child in Services:GetChildren() do
	if child:IsA("ModuleScript") and not table.find(ORDER, child.Name) then
		warn(`[Bootstrap] {child.Name} is not in the load order and was not started`)
	end
end

for _, name in ORDER do
	local service = loaded[name]
	if service.Init then
		local start = os.clock()
		run(name, "Init", function()
			service:Init()
		end)
		local elapsed = os.clock() - start
		if elapsed > 1 then
			warn(`[Bootstrap] {name}:Init took {string.format("%.2f", elapsed)}s`)
		elseif GameConfig.Debug.VerboseBoot then
			print(`[Bootstrap] {name}:Init {string.format("%.1f", elapsed * 1000)}ms`)
		end
	end
end

for _, name in ORDER do
	local service = loaded[name]
	if service.Start then
		task.spawn(function()
			local ok, err = xpcall(service.Start, debug.traceback, service)
			if not ok then
				warn(`[Bootstrap] {name}:Start failed\n{err}`)
			end
		end)
	end
end

ReplicatedStorage:SetAttribute("GameVersion", GameConfig.Version)
ReplicatedStorage:SetAttribute("ServerReady", true)

print(
	`[Bootstrap] {GameConfig.Codename} v{GameConfig.Version} server ready in `
		.. `{string.format("%.2f", os.clock() - bootStart)}s: {table.concat(ORDER, ", ")}`
)
