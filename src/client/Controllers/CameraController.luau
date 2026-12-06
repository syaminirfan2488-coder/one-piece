--[[
	CameraController
	  * Trauma-based camera shake (decays smoothly, capped, scaled by quality).
	    The shake offset is removed before Roblox's camera updates and re-applied
	    after, so it never accumulates into drift.
	  * Target lock-on: picks the combatant nearest the centre of view, frames
	    player and target over the shoulder, highlights the target.
	  * FOV: sprint widening and short impact punches.
	  * Landing dip.
	  * Focus: briefly turns the view towards a point of interest (boss intro,
	    phase change, defeat) without ever taking control from the player.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ModelUtil = require(ReplicatedStorage.Shared.Utilities.ModelUtil)
local Signal = require(ReplicatedStorage.Shared.Utilities.Signal)
local Theme = require(ReplicatedStorage.Shared.Config.Theme)
local VFXConfig = require(ReplicatedStorage.Shared.Config.VFXConfig)

local CameraController = {}
CameraController.LockChanged = Signal.new() -- (target: Model?)

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local BASE_FOV = 70
local SPRINT_FOV = 78
local LOCK_RANGE = 70
local LOCK_BREAK_RANGE = 95
local LOCK_MAX_ANGLE = math.rad(55)

local trauma = 0
local shakeScale = 1
local shakeEnabled = true
local appliedOffset = CFrame.identity
local dipOffset = 0
local fovPunch = 0
local sprinting = false
local currentFov = BASE_FOV

local lockTarget: Model? = nil
local lockHighlight: Highlight? = nil
local lockReticle: BillboardGui? = nil
local lockCFrame: CFrame? = nil

local focusTarget: Model? = nil
local focusStart, focusEnd = 0, 0

local function noise(seed: number, t: number): number
	return math.noise(seed, t * 18) -- -1..1
end

local function clearLockVisuals()
	if lockHighlight then
		lockHighlight:Destroy()
		lockHighlight = nil
	end
	if lockReticle then
		lockReticle:Destroy()
		lockReticle = nil
	end
end

local function makeLockVisuals(target: Model)
	clearLockVisuals()
	local highlight = Instance.new("Highlight")
	highlight.FillTransparency = 1
	highlight.OutlineColor = Theme.Gold
	highlight.OutlineTransparency = 0.2
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	highlight.Adornee = target
	highlight.Parent = target
	lockHighlight = highlight

	local root = ModelUtil.getRoot(target)
	if root then
		local gui = Instance.new("BillboardGui")
		gui.Name = "LockReticle"
		gui.Size = UDim2.fromOffset(22, 22)
		gui.AlwaysOnTop = true
		gui.Adornee = root
		local diamond = Instance.new("Frame")
		diamond.AnchorPoint = Vector2.new(0.5, 0.5)
		diamond.Position = UDim2.fromScale(0.5, 0.5)
		diamond.Size = UDim2.fromOffset(12, 12)
		diamond.Rotation = 45
		diamond.BackgroundTransparency = 1
		local stroke = Instance.new("UIStroke")
		stroke.Color = Theme.GoldBright
		stroke.Thickness = 2
		stroke.Parent = diamond
		diamond.Parent = gui
		gui.Parent = player:WaitForChild("PlayerGui")
		lockReticle = gui
	end
end

local function findLockCandidate(): Model?
	local character = player.Character
	local root = ModelUtil.getRoot(character)
	if not root then
		return nil
	end
	local look = camera.CFrame.LookVector
	local best, bestScore = nil, math.huge
	for _, model in CollectionService:GetTagged(ModelUtil.COMBATANT_TAG) do
		if model == character or not model:IsA("Model") or not ModelUtil.isAlive(model) then
			continue
		end
		local targetRoot = ModelUtil.getRoot(model)
		if not targetRoot then
			continue
		end
		local offset = targetRoot.Position - root.Position
		local distance = offset.Magnitude
		if distance > LOCK_RANGE or distance < 0.5 then
			continue
		end
		local angle =
			math.acos(math.clamp(look:Dot((targetRoot.Position - camera.CFrame.Position).Unit), -1, 1))
		if angle > LOCK_MAX_ANGLE then
			continue
		end
		local score = angle * 40 + distance -- favour the centre of the screen
		if score < bestScore then
			best, bestScore = model, score
		end
	end
	return best
end

-- Public API ------------------------------------------------------------

function CameraController:AddTrauma(amount: number)
	if not shakeEnabled then
		return
	end
	trauma = math.min(VFXConfig.MaxTrauma, trauma + amount * shakeScale)
end

function CameraController:SetShakeEnabled(enabled: boolean)
	shakeEnabled = enabled
	if not enabled then
		trauma = 0
	end
end

function CameraController:SetShakeScale(scale: number)
	shakeScale = scale
end

function CameraController:Dip(amount: number)
	dipOffset = math.max(dipOffset, amount)
end

function CameraController:PunchFov(amount: number)
	fovPunch = math.max(fovPunch, amount)
end

function CameraController:SetSprinting(value: boolean)
	sprinting = value
end

function CameraController:GetLockTarget(): Model?
	return lockTarget
end

function CameraController:SetLockTarget(target: Model?)
	if target == lockTarget then
		return
	end
	lockTarget = target
	if target then
		makeLockVisuals(target)
		lockCFrame = camera.CFrame
		camera.CameraType = Enum.CameraType.Scriptable
	else
		clearLockVisuals()
		lockCFrame = nil
		camera.CameraType = Enum.CameraType.Custom
	end
	self.LockChanged:Fire(target)
end

function CameraController:ToggleLock()
	if lockTarget then
		self:SetLockTarget(nil)
	else
		self:SetLockTarget(findLockCandidate())
	end
end

local function updateLock(dt: number)
	local target = lockTarget
	if not target then
		return
	end
	local character = player.Character
	local root = ModelUtil.getRoot(character)
	local targetRoot = ModelUtil.getRoot(target)
	if
		not root
		or not targetRoot
		or not ModelUtil.isAlive(target)
		or not ModelUtil.isAlive(character)
		or (targetRoot.Position - root.Position).Magnitude > LOCK_BREAK_RANGE
	then
		CameraController:SetLockTarget(nil)
		return
	end

	local toTarget = ModelUtil.flat(targetRoot.Position - root.Position)
	if toTarget == Vector3.zero then
		toTarget = ModelUtil.flat(root.CFrame.LookVector)
	end
	local right = toTarget:Cross(Vector3.yAxis)
	local focus = root.Position:Lerp(targetRoot.Position, 0.45) + Vector3.new(0, 1.5, 0)
	local desired = root.Position - toTarget * 13 + Vector3.new(0, 5.5, 0) + right * 2.5

	-- Keep the camera out of walls.
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character :: Model, target }
	local from = root.Position + Vector3.new(0, 2, 0)
	local hit = workspace:Raycast(from, desired - from, params)
	if hit then
		desired = hit.Position + hit.Normal * 0.8
	end

	local goal = CFrame.lookAt(desired, focus)
	local alpha = 1 - math.exp(-dt * 10)
	lockCFrame = if lockCFrame then lockCFrame:Lerp(goal, alpha) else goal
	camera.CFrame = lockCFrame :: CFrame
end

-- Eases the view towards `target` for `duration` seconds (strongest in the
-- middle). The player can still move and steer; lock-on takes priority.
function CameraController:Focus(target: Model?, duration: number)
	focusTarget = target
	focusStart = os.clock()
	focusEnd = focusStart + math.max(0.1, duration)
end

local function updateFocus()
	local target = focusTarget
	if not target or lockTarget then
		return
	end
	local now = os.clock()
	local root = ModelUtil.getRoot(target)
	if now >= focusEnd or not root then
		focusTarget = nil
		return
	end
	-- 0 -> 1 -> 0 over the duration (sine bump).
	local weight = math.sin(math.pi * (now - focusStart) / (focusEnd - focusStart)) * 0.7
	local from = camera.CFrame.Position
	local goal = CFrame.lookAt(from, root.Position + Vector3.new(0, 2, 0))
	camera.CFrame = camera.CFrame:Lerp(goal, weight)
end

function CameraController:Init()
	shakeScale = 1
end

function CameraController:Start()
	-- Remove last frame's shake before the default camera reads camera.CFrame.
	RunService:BindToRenderStep("PGL_ShakeRemove", Enum.RenderPriority.Camera.Value - 1, function()
		if appliedOffset ~= CFrame.identity then
			camera.CFrame = camera.CFrame * appliedOffset:Inverse()
			appliedOffset = CFrame.identity
		end
	end)

	RunService:BindToRenderStep("PGL_CameraPost", Enum.RenderPriority.Camera.Value + 1, function(dt)
		updateLock(dt)
		updateFocus()

		-- FOV
		local targetFov = (if sprinting then SPRINT_FOV else BASE_FOV) + fovPunch
		currentFov += (targetFov - currentFov) * (1 - math.exp(-dt * 8))
		camera.FieldOfView = currentFov
		fovPunch = math.max(0, fovPunch - dt * 30)

		-- Shake (trauma^2 feels better than linear) and landing dip.
		trauma = math.max(0, trauma - VFXConfig.TraumaDecay * dt)
		dipOffset = math.max(0, dipOffset - dt * 4)
		local shake = trauma * trauma
		if shake > 0.0001 or dipOffset > 0.001 then
			local t = os.clock()
			local angle = VFXConfig.ShakeMaxAngle * shake
			local move = VFXConfig.ShakeMaxOffset * shake
			appliedOffset = CFrame.new(noise(1, t) * move, noise(2, t) * move - dipOffset, 0)
				* CFrame.Angles(noise(3, t) * angle, noise(4, t) * angle, noise(5, t) * angle * 0.5)
			camera.CFrame = camera.CFrame * appliedOffset
		end
	end)

	player.CharacterAdded:Connect(function()
		self:SetLockTarget(nil)
	end)
end

return CameraController
