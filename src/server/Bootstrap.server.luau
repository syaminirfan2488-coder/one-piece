--[[
	Server Bootstrap
	Loads services in dependency order, then runs Init (wire-up; no work that
	depends on another service having started) and Start (loops, listeners).

	* A require/Init/Start failure is reported in red in Output with the
	  service name, and the OTHER services still boot. (It used to abort the
	  whole boot: one broken system then disabled enemies, combat and
	  everything else, which looks like "nothing works".) A service that
	  failed to require or Init is not started.
	* ReplicatedStorage.BootErrors counts the failures (0 = clean boot).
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

local bootErrors = 0
local failed: { [string]: boolean } = {}

-- Runs one boot step; on failure prints the error in red and carries on.
local function run(name: string, phase: string, fn: () -> ()): boolean
	local ok, err = xpcall(fn, debug.traceback)
	if not ok then
		bootErrors += 1
		failed[name] = true
		ReplicatedStorage:SetAttribute("BootErrors", bootErrors)
		task.spawn(
			error,
			`[Bootstrap] {name}:{phase} FAILED - this system is disabled, others keep running\n{err}`,
			0
		)
	end
	return ok
end

local loaded = {}
for _, name in ORDER do
	local module = Services:FindFirstChild(name)
	if not (module and module:IsA("ModuleScript")) then
		bootErrors += 1
		failed[name] = true
		task.spawn(error, `[Bootstrap] missing service {name}`, 0)
		continue
	end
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
	if service and not failed[name] and service.Init then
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
	if service and not failed[name] and service.Start then
		task.spawn(run, name, "Start", function()
			service:Start()
		end)
	end
end

ReplicatedStorage:SetAttribute("GameVersion", GameConfig.Version)
ReplicatedStorage:SetAttribute("BootErrors", bootErrors)
ReplicatedStorage:SetAttribute("ServerReady", true)

print(
	`[Bootstrap] {GameConfig.Codename} v{GameConfig.Version} server ready in `
		.. `{string.format("%.2f", os.clock() - bootStart)}s: {table.concat(ORDER, ", ")}`
		.. (if bootErrors > 0 then ` ({bootErrors} FAILED - see the red errors above)` else "")
)
