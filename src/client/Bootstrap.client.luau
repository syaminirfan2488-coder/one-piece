--[[
	Client Bootstrap
	Waits for the server to finish booting (ReplicatedStorage.ServerReady),
	then loads controllers in dependency order, runs Init on all, then Start
	on all. Errors always name the controller that failed; a failed
	controller is skipped and the rest keep working.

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

-- A failing controller is reported in red and skipped; the others still run,
-- so e.g. a broken visual effect can never take combat input down with it.
local failed: { [string]: boolean } = {}
local function run(name: string, phase: string, fn: () -> ())
	local ok, err = xpcall(fn, debug.traceback)
	if not ok then
		failed[name] = true
		task.spawn(error, `[Bootstrap] {name}:{phase} FAILED - this controller is disabled\n{err}`, 0)
	end
end

local loaded = {}
for _, name in ORDER do
	local module = Controllers:FindFirstChild(name)
	if not (module and module:IsA("ModuleScript")) then
		failed[name] = true
		task.spawn(error, `[Bootstrap] missing controller {name}`, 0)
		continue
	end
	run(name, "require", function()
		loaded[name] = require(module)
	end)
end

for _, name in ORDER do
	local controller = loaded[name]
	if controller and not failed[name] and controller.Init then
		run(name, "Init", function()
			controller:Init()
		end)
	end
end

for _, name in ORDER do
	local controller = loaded[name]
	if controller and not failed[name] and controller.Start then
		task.spawn(run, name, "Start", function()
			controller:Start()
		end)
	end
end

if GameConfig.Debug.VerboseBoot then
	print(`[Bootstrap] client ready (server v{ReplicatedStorage:GetAttribute("GameVersion") or "?"})`)
end
