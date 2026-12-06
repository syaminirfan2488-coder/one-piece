--[[
	TouchController
	On-screen controls for phones and tablets:

	  Virtual joystick  dynamic: touch anywhere in the left joystick zone and
	                    the stick appears under your thumb. It rests, faded,
	                    at a home spot. Push it to the rim to sprint.
	  Button cluster    ATTACK (big, bottom-right), HEAVY / BLOCK / DODGE on
	                    the inner ring, skills 1-4, LOCK and JUMP outside.

	Positions come from Shared/UI/UILayout (UIController passes the layout),
	so the same maths the tests check is what players get.

	Buttons drive InputController:Press/Release with the same action names as
	keys, so combat logic is shared by every platform. The joystick replaces
	Roblox's default thumbstick: the PlayerModule's controls are disabled
	while touch is active and the character is moved with Humanoid:Move. If
	the PlayerModule can't be reached, Roblox's own thumbstick and jump stay
	and ours are hidden (UIConfig.CustomJoystick = false does the same).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Theme = require(ReplicatedStorage.Shared.Config.Theme)
local UIConfig = require(ReplicatedStorage.Shared.Config.UIConfig)

local CameraController = require(script.Parent.CameraController)
local InputController = require(script.Parent.InputController)
local MovementController = require(script.Parent.MovementController)

local TouchController = {}

local player = Players.LocalPlayer
local T = UIConfig.Touch
local J = T.Joystick

type Button = {
	action: string,
	frame: TextButton,
	text: TextLabel,
	stroke: UIStroke,
	touch: InputObject?,
}

local gui: ScreenGui? = nil
local buttons: { [string]: Button } = {}
local zone: Frame? = nil
local base: Frame? = nil
local knob: Frame? = nil
local currentLayout: any = nil

local enabled = false
local controls: any = nil -- PlayerModule ControlModule, if reachable
local customJoystick = UIConfig.CustomJoystick

local stickTouch: InputObject? = nil
local stickOrigin = Vector2.zero
local moveVector = Vector2.zero -- x right, y down; magnitude 0..1
local sprinting = false

local function create(className: string, props: { [string]: any }, children: { Instance }?): any
	local instance = Instance.new(className)
	for key, value in props do
		if key ~= "Parent" then
			(instance :: any)[key] = value
		end
	end
	for _, child in children or {} do
		child.Parent = instance
	end
	instance.Parent = props.Parent
	return instance
end

local function round(): UICorner
	return create("UICorner", { CornerRadius = UDim.new(1, 0) })
end

-- Joystick -----------------------------------------------------------------

local function setSprint(on: boolean)
	if on == sprinting then
		return
	end
	sprinting = on
	if on then
		InputController:Press("Sprint")
	else
		InputController:Release("Sprint")
	end
	if base then
		local s = base:FindFirstChildOfClass("UIStroke")
		if s then
			s.Color = if on then Theme.GoldBright else Theme.Gold
			s.Thickness = if on then 3 else 2
		end
	end
end

local function placeStick(centre: Vector2, knobOffset: Vector2, active: boolean)
	if not base or not knob then
		return
	end
	-- Frames live in the ScreenGui's space; centre is in that space too.
	base.Position = UDim2.fromOffset(centre.X, centre.Y)
	knob.Position = UDim2.new(0.5, knobOffset.X, 0.5, knobOffset.Y)
	base.BackgroundTransparency = if active then 0.35 else J.IdleTransparency + 0.2
	knob.BackgroundTransparency = if active then 0.15 else J.IdleTransparency
end

local function resetStick()
	stickTouch = nil
	moveVector = Vector2.zero
	setSprint(false)
	local _, humanoid = MovementController:GetCharacter()
	if humanoid and enabled and customJoystick then
		humanoid:Move(Vector3.zero, true)
	end
	if currentLayout and currentLayout.joystick then
		local home = currentLayout.joystick.home
		placeStick(Vector2.new(home.x, home.y), Vector2.zero, false)
	end
end

local function updateStick(position: Vector2)
	if not currentLayout or not currentLayout.joystick or not gui then
		return
	end
	local radius = currentLayout.joystick.radius
	local local_ = position - gui.AbsolutePosition
	local delta = local_ - stickOrigin
	local distance = delta.Magnitude
	local clamped = if distance > radius then delta.Unit * radius else delta
	placeStick(stickOrigin, clamped, true)

	local amount = math.min(distance / radius, 1)
	if amount < J.DeadZone or distance < 1e-3 then
		moveVector = Vector2.zero
	else
		local scaled = (amount - J.DeadZone) / (1 - J.DeadZone)
		moveVector = delta.Unit * scaled
	end
	if sprinting then
		setSprint(amount >= J.SprintRelease)
	else
		setSprint(amount >= J.SprintThreshold)
	end
end

local function beginStick(input: InputObject)
	if stickTouch or not currentLayout or not currentLayout.joystick or not gui then
		return
	end
	local j = currentLayout.joystick
	local z, radius = j.zone, j.radius
	local p = Vector2.new(input.Position.X, input.Position.Y) - gui.AbsolutePosition
	-- Keep the whole base inside the zone so it never slides under a button.
	stickOrigin = Vector2.new(
		math.clamp(p.X, z.x + radius, math.max(z.x + radius, z.x + z.w - radius)),
		math.clamp(p.Y, z.y + radius, math.max(z.y + radius, z.y + z.h - radius))
	)
	stickTouch = input
	updateStick(Vector2.new(input.Position.X, input.Position.Y))
end

local function onRenderStep()
	if not enabled or not customJoystick then
		return
	end
	local _, humanoid = MovementController:GetCharacter()
	if humanoid and stickTouch then
		-- Camera-relative, exactly like Roblox's own thumbstick.
		humanoid:Move(Vector3.new(moveVector.X, 0, moveVector.Y), true)
	end
end

-- Buttons ----------------------------------------------------------------------

local function refreshButton(button: Button)
	local action = button.action
	local held = button.touch ~= nil
	local active = held
	if action == "LockOn" then
		active = CameraController:GetLockTarget() ~= nil
	end
	local locked = string.sub(action, 1, 5) == "Skill" and player:GetAttribute("PowerUnlocked") ~= true
	button.frame.BackgroundColor3 = if held then Theme.NavyLight elseif active then Theme.Gold else Theme.Navy
	button.text.TextColor3 = if active and not held
		then Theme.Navy
		elseif locked then Theme.TextDim
		else Theme.Text
	button.stroke.Transparency = if locked then 0.6 else 0.15
	local lockLabel = button.frame:FindFirstChild("Lock")
	if lockLabel then
		(lockLabel :: TextLabel).Visible = locked
	end
	button.frame.BackgroundTransparency = if locked then 0.45 else 0.2
end

local function press(button: Button, input: InputObject)
	if button.touch then
		return
	end
	button.touch = input
	if button.action == "Jump" then
		local _, humanoid = MovementController:GetCharacter()
		if humanoid then
			humanoid.Jump = true
		end
	else
		InputController:Press(button.action)
	end
	refreshButton(button)
end

local function release(button: Button)
	if not button.touch then
		return
	end
	button.touch = nil
	if button.action ~= "Jump" then
		InputController:Release(button.action)
	end
	refreshButton(button)
end

local function buildButton(
	parent: Instance,
	action: string,
	registerCooldown: (string, Frame, TextLabel) -> ()
): Button
	local frame = create("TextButton", {
		Name = action,
		Text = "",
		AutoButtonColor = false,
		BackgroundColor3 = Theme.Navy,
		BackgroundTransparency = 0.2,
		Parent = parent,
	}, { round() })
	local s = create("UIStroke", {
		Color = Theme.Gold,
		Thickness = 2,
		Transparency = 0.15,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Parent = frame,
	})
	local text = create("TextLabel", {
		Text = T.Labels[action] or action,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.72, 0.5),
		BackgroundTransparency = 1,
		TextScaled = true,
		Font = Theme.FontBold,
		TextColor3 = Theme.Text,
		Parent = frame,
	}, { create("UITextSizeConstraint", { MaxTextSize = 22, MinTextSize = 8 }) })
	if string.sub(action, 1, 5) == "Skill" then
		create("TextLabel", {
			Name = "Lock",
			Text = "LOCKED",
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0.7),
			Size = UDim2.fromScale(0.7, 0.16),
			BackgroundTransparency = 1,
			TextScaled = true,
			Font = Theme.FontBold,
			TextColor3 = Theme.TextDim,
			Parent = frame,
		})
	end

	local overlay = create("Frame", {
		Name = "Cooldown",
		Size = UDim2.fromScale(1, 1),
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.4,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 3,
		Parent = frame,
	}, { round() })
	local cdText = create("TextLabel", {
		Text = "",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.6, 0.45),
		BackgroundTransparency = 1,
		TextScaled = true,
		Font = Theme.FontDisplay,
		TextColor3 = Theme.Text,
		ZIndex = 4,
		Parent = frame,
	})
	registerCooldown(action, overlay, cdText)

	local button: Button = { action = action, frame = frame, text = text, stroke = s, touch = nil }
	frame.InputBegan:Connect(function(input)
		if
			input.UserInputType == Enum.UserInputType.Touch
			and input.UserInputState == Enum.UserInputState.Begin
		then
			press(button, input)
		end
	end)
	frame.InputEnded:Connect(function(input)
		if input == button.touch then
			release(button)
		end
	end)
	return button
end

-- Public API -------------------------------------------------------------------

-- Builds the controls into `parent`. registerCooldown lets UIController drive
-- the cooldown sweep on these buttons along with the keyboard action bar.
function TouchController:Build(parent: ScreenGui, registerCooldown: (string, Frame, TextLabel) -> ())
	gui = parent
	for _, action in
		{ "M1", "Heavy", "Block", "Dodge", "Jump", "LockOn", "Skill1", "Skill2", "Skill3", "Skill4" }
	do
		buttons[action] = buildButton(parent, action, registerCooldown)
	end

	-- Active so touches on the zone don't also rotate the camera.
	local zoneFrame: Frame = create("Frame", {
		Name = "JoystickZone",
		BackgroundTransparency = 1,
		Active = true,
		Parent = parent,
	})
	zone = zoneFrame
	base = create("Frame", {
		Name = "Joystick",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = Theme.Navy,
		BackgroundTransparency = 0.6,
		Parent = parent,
	}, {
		round(),
		create("UIStroke", { Color = Theme.Gold, Thickness = 2, Transparency = 0.2 }),
	})
	knob = create("Frame", {
		Name = "Knob",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = Theme.Text,
		BackgroundTransparency = J.IdleTransparency,
		Parent = base,
	}, { round() })
	zoneFrame.InputBegan:Connect(function(input)
		if
			input.UserInputType == Enum.UserInputType.Touch
			and input.UserInputState == Enum.UserInputState.Begin
		then
			beginStick(input)
		end
	end)
	UserInputService.TouchMoved:Connect(function(input)
		if input == stickTouch then
			updateStick(Vector2.new(input.Position.X, input.Position.Y))
		end
	end)
	UserInputService.TouchEnded:Connect(function(input)
		if input == stickTouch then
			resetStick()
		end
		-- A finger that slid off its button still releases it.
		for _, button in buttons do
			if button.touch == input then
				release(button)
			end
		end
	end)

	player:GetAttributeChangedSignal("PowerUnlocked"):Connect(function()
		for _, button in buttons do
			refreshButton(button)
		end
	end)
	CameraController.LockChanged:Connect(function()
		refreshButton(buttons.LockOn)
	end)
	for _, button in buttons do
		refreshButton(button)
	end
	RunService:BindToRenderStep("GrandLineJoystick", Enum.RenderPriority.Input.Value + 1, onRenderStep)
end

function TouchController:ApplyLayout(layout: any)
	currentLayout = layout
	if not gui or not layout.touch then
		return
	end
	for action, button in buttons do
		local r = layout.buttons[action]
		button.frame.Visible = r ~= nil and (action ~= "Jump" or customJoystick)
		if r then
			button.frame.Position = UDim2.fromOffset(r.x, r.y)
			button.frame.Size = UDim2.fromOffset(r.w, r.h)
		end
	end
	local j = layout.joystick
	if j and zone and base and knob then
		zone.Position = UDim2.fromOffset(j.zone.x, j.zone.y)
		zone.Size = UDim2.fromOffset(j.zone.w, j.zone.h)
		base.Size = UDim2.fromOffset(j.radius * 2, j.radius * 2)
		knob.Size = UDim2.fromOffset(j.knobRadius * 2, j.knobRadius * 2)
		zone.Visible = customJoystick
		base.Visible = customJoystick
		if not stickTouch then
			resetStick()
		end
	end
end

-- Switches between our controls and Roblox's default ones.
function TouchController:SetEnabled(on: boolean)
	enabled = on
	if controls then
		if on and customJoystick then
			controls:Disable()
		else
			controls:Enable()
		end
	end
	if not on then
		resetStick()
		for _, button in buttons do
			release(button)
		end
	end
end

function TouchController:IsCustomJoystick(): boolean
	return customJoystick
end

function TouchController:Init() end

function TouchController:Start()
	if not customJoystick then
		return
	end
	-- Roblox's PlayerModule owns default movement; we disable its controls on
	-- touch so the stock thumbstick and jump button don't sit under ours.
	local scripts = player:WaitForChild("PlayerScripts", 10)
	local module = scripts and scripts:WaitForChild("PlayerModule", 10)
	local ok, result = pcall(function()
		return (require(module :: ModuleScript) :: any):GetControls()
	end)
	if ok and result then
		controls = result
		self:SetEnabled(enabled)
	else
		warn("[TouchController] PlayerModule unavailable; using Roblox's default touch controls")
		customJoystick = false
		if currentLayout then
			self:ApplyLayout(currentLayout)
		end
	end
end

return TouchController
