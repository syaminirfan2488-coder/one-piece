--[[
	Client Bootstrap
	Waits for the server to finish booting (ReplicatedStorage.ServerReady),
	then loads controllers in dependency order, runs Init on all, then Start
	on all. Errors always name the controller that failed.

	To add a controller: create Controllers/<Name>.luau with optional
	Init/Start and insert its name into ORDER after everything it requires.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig =
	require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("GameConfig"))

local Controllers = script.Parent:WaitForChild("Controllers")

local ORDER = {
	"InputController",
	"AnimationController",
	"AudioController",
	"VFXController",
	"CameraController",
	"MovementController",
	"TouchController",
	"UIController",
	"CombatController",
	"EncounterController",
	"QuestController",
}

-- Wait for the server, but never forever: warn and continue after the timeout.
if not ReplicatedStorage:GetAttribute("ServerReady") then
	local deadline = os.clock() + GameConfig.ClientReadyTimeout
	while not ReplicatedStorage:GetAttribute("ServerReady") and os.clock() < deadline do
		task.wait(0.1)
	end
	if not ReplicatedStorage:GetAttribute("ServerReady") then
		warn("[Bootstrap] Server did not report ready in time; starting client anyway")
	end
end

local function run(name: string, phase: string, fn: () -> ())
	local ok, err = xpcall(fn, debug.traceback)
	if not ok then
		error(`[Bootstrap] {name}:{phase} failed - client boot aborted\n{err}`, 0)
	end
end

local loaded = {}
for _, name in ORDER do
	local module = Controllers:FindFirstChild(name)
	assert(module and module:IsA("ModuleScript"), `[Bootstrap] missing controller {name}`)
	run(name, "require", function()
		loaded[name] = require(module)
	end)
end

for _, name in ORDER do
	local controller = loaded[name]
	if controller.Init then
		run(name, "Init", function()
			controller:Init()
		end)
	end
end

for _, name in ORDER do
	local controller = loaded[name]
	if controller.Start then
		task.spawn(function()
			local ok, err = xpcall(controller.Start, debug.traceback, controller)
			if not ok then
				warn(`[Bootstrap] {name}:Start failed\n{err}`)
			end
		end)
	end
end

if GameConfig.Debug.VerboseBoot then
	print(`[Bootstrap] client ready (server v{ReplicatedStorage:GetAttribute("GameVersion") or "?"})`)
end
