--[[
	MovementController
	Responsive third-person movement for the local character:
	  walk / run / sprint speeds, combat-state speed limits (attacking,
	  blocking, stunned), dodge bursts, received knockback and knockdown,
	  hard-landing feedback and lock-on facing.

	The client owns its character's physics in Roblox, so movement is applied
	here. The server still validates speed (AntiExploitService) and owns all
	combat outcomes (stun deadlines, i-frames, cooldowns).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CombatConfig = require(ReplicatedStorage.Shared.Config.CombatConfig)
local ModelUtil = require(ReplicatedStorage.Shared.Utilities.ModelUtil)
local Physics = require(ReplicatedStorage.Shared.Combat.Physics)
local Time = require(ReplicatedStorage.Shared.Utilities.Time)

local AnimationController = require(script.Parent.AnimationController)
local AudioController = require(script.Parent.AudioController)
local CameraController = require(script.Parent.CameraController)
local InputController = require(script.Parent.InputController)
local VFXController = require(script.Parent.VFXController)

local MovementController = {}

local player = Players.LocalPlayer
local Move = CombatConfig.Movement

local character: Model? = nil
local humanoid: Humanoid? = nil
local root: BasePart? = nil

local attackLockUntil = 0 -- local prediction of the server's BusyUntil
local blocking = false
local knockedDownUntil = 0
local sprintToggled = false -- touch sprint button toggles instead of holding
local minFallVelocity = 0

local function isStunned(): boolean
	local deadline = character and character:GetAttribute("StunnedUntil")
	return type(deadline) == "number" and Time.now() < deadline
end

function MovementController:IsKnockedDown(): boolean
	return os.clock() < knockedDownUntil
end

function MovementController:IsGrounded(): boolean
	return humanoid ~= nil and humanoid.FloorMaterial ~= Enum.Material.Air
end

function MovementController:GetCharacter(): (Model?, Humanoid?, BasePart?)
	return character, humanoid, root
end

function MovementController:SetAttackLock(untilServerTime: number)
	attackLockUntil = math.max(attackLockUntil, untilServerTime)
end

function MovementController:SetBlocking(value: boolean)
	blocking = value
end

function MovementController:ToggleSprint()
	sprintToggled = not sprintToggled
end

function MovementController:Lunge(direction: Vector3, speed: number, duration: number)
	if root and speed > 0 and self:IsGrounded() then
		Physics.Burst(root, direction * speed, duration)
	end
end

-- Local, predicted dodge burst. Returns false if the character can't move now.
function MovementController:Dodge(direction: Vector3): boolean
	if not root or not humanoid or humanoid.Health <= 0 then
		return false
	end
	Physics.Burst(root, direction * CombatConfig.Dodge.Speed, CombatConfig.Dodge.Duration)
	AnimationController:Play(character, "Dodge")
	VFXController:Dust(root.Position - Vector3.new(0, 2.5, 0), 5)
	AudioController:Play("Dodge", root.Position)
	return true
end

-- Server-ordered knockback (the server cannot move a client-owned character itself).
function MovementController:ApplyKnockback(velocity: Vector3, duration: number, knockdownTime: number)
	if not root or not humanoid then
		return
	end
	if typeof(velocity) ~= "Vector3" or type(duration) ~= "number" then
		return
	end
	Physics.Burst(root, velocity, math.clamp(duration, 0, 1))
	if type(knockdownTime) == "number" and knockdownTime > 0 then
		knockedDownUntil = os.clock() + knockdownTime
		local h = humanoid
		h.PlatformStand = true
		task.delay(knockdownTime, function()
			if h.Parent and h.Health > 0 then
				h.PlatformStand = false
				h:ChangeState(Enum.HumanoidStateType.GettingUp)
			end
		end)
	end
end

local function desiredSpeed(): (number, boolean)
	if isStunned() or MovementController:IsKnockedDown() then
		return 0, false
	end
	if Time.now() < attackLockUntil then
		return Move.AttackWalkSpeed, false
	end
	if blocking then
		return CombatConfig.Block.WalkSpeed, false
	end
	local wantsSprint = InputController:IsHeld("Sprint") or sprintToggled
	if wantsSprint and humanoid and humanoid.MoveDirection.Magnitude > 0.1 then
		return Move.SprintSpeed, true
	end
	if InputController:IsHeld("Walk") then
		return Move.WalkSpeed, false
	end
	return Move.RunSpeed, false
end

local function onStep(dt: number)
	local h = humanoid
	local r = root
	if not h or not r or h.Health <= 0 then
		CameraController:SetSprinting(false)
		return
	end

	local speed, isSprinting = desiredSpeed()
	-- Accelerate smoothly into faster speeds, cut instantly to slower ones.
	if speed > h.WalkSpeed then
		h.WalkSpeed = math.min(speed, h.WalkSpeed + (speed - h.WalkSpeed) * (1 - math.exp(-dt * 12)) + 0.5)
	else
		h.WalkSpeed = speed
	end
	CameraController:SetSprinting(isSprinting)

	local canJump = not isStunned()
		and not MovementController:IsKnockedDown()
		and Time.now() >= attackLockUntil
	h.JumpHeight = if canJump then Move.JumpHeight else 0

	-- Lock-on: face the target (unless knocked down).
	local target = CameraController:GetLockTarget()
	local targetRoot = ModelUtil.getRoot(target)
	if targetRoot and not MovementController:IsKnockedDown() then
		h.AutoRotate = false
		local flat = Vector3.new(targetRoot.Position.X, r.Position.Y, targetRoot.Position.Z)
		if (flat - r.Position).Magnitude > 0.5 then
			local goal = CFrame.lookAt(r.Position, flat)
			r.CFrame = r.CFrame:Lerp(goal, 1 - math.exp(-dt * 18))
		end
	else
		h.AutoRotate = true
	end

	-- Track fall speed for landing feedback.
	if h.FloorMaterial == Enum.Material.Air then
		minFallVelocity = math.min(minFallVelocity, r.AssemblyLinearVelocity.Y)
	end
end

local function onLanded()
	local impact = -minFallVelocity
	minFallVelocity = 0
	if not root or impact < Move.HardLandingVelocity then
		return
	end
	local strength = math.clamp((impact - Move.HardLandingVelocity) / 60, 0, 1)
	CameraController:Dip(0.25 + strength * 0.5)
	CameraController:AddTrauma(0.1 + strength * 0.2)
	VFXController:Dust(root.Position - Vector3.new(0, 2.8, 0), 6 + strength * 8)
	AnimationController:Play(character, "Land")
	AudioController:Play("Land", root.Position)
end

local function bindCharacter(newCharacter: Model)
	character = newCharacter
	humanoid = newCharacter:WaitForChild("Humanoid") :: Humanoid
	root = newCharacter:WaitForChild("HumanoidRootPart") :: BasePart
	attackLockUntil = 0
	blocking = false
	knockedDownUntil = 0
	minFallVelocity = 0

	local h = humanoid :: Humanoid
	h.UseJumpPower = false
	h.JumpHeight = Move.JumpHeight
	h.StateChanged:Connect(function(_, new)
		if new == Enum.HumanoidStateType.Landed then
			onLanded()
		end
	end)
end

function MovementController:Init() end

function MovementController:Start()
	if player.Character then
		task.spawn(bindCharacter, player.Character)
	end
	player.CharacterAdded:Connect(bindCharacter)
	RunService.Heartbeat:Connect(onStep)
end

return MovementController
