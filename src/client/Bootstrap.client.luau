--[[
	Client Bootstrap
	Loads controllers in dependency order, runs Init on all, then Start on all.
	See docs/ARCHITECTURE.md for the dependency map.
]]

local Controllers = script.Parent:WaitForChild("Controllers")

local ORDER = {
	"InputController",
	"AnimationController",
	"AudioController",
	"VFXController",
	"CameraController",
	"MovementController",
	"UIController",
	"CombatController",
}

local loaded = {}
for _, name in ORDER do
	local module = Controllers:FindFirstChild(name)
	assert(module, `[Bootstrap] missing controller {name}`)
	loaded[name] = require(module)
end

for _, name in ORDER do
	local controller = loaded[name]
	if controller.Init then
		controller:Init()
	end
end

for _, name in ORDER do
	local controller = loaded[name]
	if controller.Start then
		task.spawn(controller.Start, controller)
	end
end
