--[[
	Server Bootstrap
	Loads services in dependency order, then runs Init (wire-up, no yielding
	work that depends on other services) and Start (begin loops/listeners).
	See docs/ARCHITECTURE.md for the dependency map.
]]

local Services = script.Parent:WaitForChild("Services")

local ORDER = {
	"AntiExploitService",
	"PlayerDataService",
	"MapService",
	"CharacterService",
	"CombatService",
	"EnemyService",
}

local loaded = {}
for _, name in ORDER do
	local module = Services:FindFirstChild(name)
	assert(module, `[Bootstrap] missing service {name}`)
	loaded[name] = require(module)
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
		service:Init()
		if os.clock() - start > 1 then
			warn(`[Bootstrap] {name}:Init took {string.format("%.2f", os.clock() - start)}s`)
		end
	end
end

for _, name in ORDER do
	local service = loaded[name]
	if service.Start then
		task.spawn(service.Start, service)
	end
end

print("[Bootstrap] Server ready:", table.concat(ORDER, ", "))
