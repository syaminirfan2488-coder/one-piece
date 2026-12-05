--[[
	InputController
	Turns keyboard, mouse, gamepad and on-screen touch buttons into named
	actions ("M1", "Block", ...). Gameplay code listens to ActionBegan /
	ActionEnded and never reads raw input, so every platform behaves the same.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local InputConfig = require(ReplicatedStorage.Shared.Config.InputConfig)
local Signal = require(ReplicatedStorage.Shared.Utilities.Signal)

local InputController = {}
InputController.ActionBegan = Signal.new() -- (action)
InputController.ActionEnded = Signal.new() -- (action)
InputController.PlatformChanged = Signal.new() -- ("KeyboardMouse" | "Gamepad" | "Touch")

local bindings: { [any]: string } = {} -- KeyCode/UserInputType -> action
local held: { [string]: boolean } = {}
local platform = "KeyboardMouse"

local function platformFor(inputType: Enum.UserInputType): string?
	if inputType == Enum.UserInputType.Touch then
		return "Touch"
	elseif string.find(inputType.Name, "Gamepad") then
		return "Gamepad"
	elseif inputType == Enum.UserInputType.Keyboard or string.find(inputType.Name, "Mouse") then
		return "KeyboardMouse"
	end
	return nil
end

local function actionFor(input: InputObject): string?
	if input.KeyCode ~= Enum.KeyCode.Unknown then
		local action = bindings[input.KeyCode]
		if action then
			return action
		end
	end
	return bindings[input.UserInputType]
end

function InputController:Press(action: string)
	if held[action] then
		return
	end
	held[action] = true
	self.ActionBegan:Fire(action)
end

function InputController:Release(action: string)
	if not held[action] then
		return
	end
	held[action] = nil
	self.ActionEnded:Fire(action)
end

function InputController:IsHeld(action: string): boolean
	return held[action] == true
end

function InputController:ReleaseAll()
	for action in table.clone(held) do
		self:Release(action)
	end
end

function InputController:GetPlatform(): string
	return platform
end

function InputController:IsTouch(): boolean
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

function InputController:Init()
	for action, binding in InputConfig do
		for _, key in binding.Keys do
			bindings[key] = action
		end
		for _, key in binding.Gamepad do
			bindings[key] = action
		end
	end

	if self:IsTouch() then
		platform = "Touch"
	end
end

function InputController:Start()
	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed then
			return
		end
		local action = actionFor(input)
		if action then
			self:Press(action)
		end
	end)

	-- Releases are honoured even when processed, so keys never get stuck.
	UserInputService.InputEnded:Connect(function(input)
		local action = actionFor(input)
		if action then
			self:Release(action)
		end
	end)

	UserInputService.WindowFocusReleased:Connect(function()
		self:ReleaseAll()
	end)

	UserInputService.LastInputTypeChanged:Connect(function(inputType)
		local newPlatform = platformFor(inputType)
		if newPlatform and newPlatform ~= platform then
			platform = newPlatform
			self.PlatformChanged:Fire(platform)
		end
	end)
end

return InputController
