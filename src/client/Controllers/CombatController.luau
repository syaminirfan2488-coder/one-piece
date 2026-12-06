--[[
	CombatController
	Client side of combat. Two jobs:

	1. PREDICT the local player's actions so they feel instant: resolve the
	   attack with the same shared AttackResolver the server uses, play the
	   animation, trail, sound and lunge immediately, and send the request.
	   The server re-validates everything and decides all outcomes.

	2. PRESENT what the server broadcasts for everyone: other characters'
	   attacks, hits, blocks, perfect blocks, guard breaks and dodges, with
	   hit-stop, camera shake, impact VFX and damage numbers.

	Input feel: one attack press is buffered for CombatConfig.InputBuffer
	seconds while busy, and holding M1 keeps the chain going.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AttackResolver = require(ReplicatedStorage.Shared.Combat.AttackResolver)
local CombatConfig = require(ReplicatedStorage.Shared.Config.CombatConfig)
local EnemyConfig = require(ReplicatedStorage.Shared.Config.EnemyConfig)
local ModelUtil = require(ReplicatedStorage.Shared.Utilities.ModelUtil)
local Net = require(ReplicatedStorage.Shared.Utilities.Net)
local Physics = require(ReplicatedStorage.Shared.Combat.Physics)
local Theme = require(ReplicatedStorage.Shared.Config.Theme)
local Time = require(ReplicatedStorage.Shared.Utilities.Time)
local VFXConfig = require(ReplicatedStorage.Shared.Config.VFXConfig)

local AnimationController = require(script.Parent.AnimationController)
local AudioController = require(script.Parent.AudioController)
local CameraController = require(script.Parent.CameraController)
local InputController = require(script.Parent.InputController)
local MovementController = require(script.Parent.MovementController)
local UIController = require(script.Parent.UIController)
local VFXController = require(script.Parent.VFXController)

local CombatController = {}

local player = Players.LocalPlayer
local VFX = Net.VFXEvents

-- Predicted local state (mirrors the server's CombatState for this player).
local state = {
	comboIndex = 0,
	lastM1Time = 0,
	lastDodgeTime = 0,
	busyUntil = 0,
	cooldowns = {} :: { [string]: number },
	blocking = false,
	counterUntil = 0,
	buffered = nil :: string?,
	bufferedAt = 0,
}

local function myCharacter(): Model?
	return player.Character
end

local function isStunned(): boolean
	local character = myCharacter()
	local deadline = character and character:GetAttribute("StunnedUntil")
	return type(deadline) == "number" and Time.now() < deadline
end

local function canAct(): boolean
	local character = myCharacter()
	if not character or not ModelUtil.isAlive(character) then
		return false
	end
	return not isStunned() and not MovementController:IsKnockedDown() and Time.now() >= state.busyUntil
end

local function aimDirection(): Vector3
	local _, _, root = MovementController:GetCharacter()
	local targetRoot = ModelUtil.getRoot(CameraController:GetLockTarget())
	if root and targetRoot then
		local flat = ModelUtil.flat(targetRoot.Position - root.Position)
		if flat ~= Vector3.zero then
			return flat
		end
	end
	if root then
		return ModelUtil.flat(root.CFrame.LookVector)
	end
	return Vector3.new(0, 0, -1)
end

-- Local actions ------------------------------------------------------------

-- windupOverride: the server's actual windup (NPC telegraphs can be slower).
local function playAttackPresentation(model: Model, attackId: string, windupOverride: number?)
	local attack = AttackResolver.get(attackId)
	local root = ModelUtil.getRoot(model)
	if not attack or not root then
		return
	end
	local windup = attack.Windup
	if type(windupOverride) == "number" and windupOverride > 0 and windupOverride < 3 then
		windup = windupOverride
	end
	AnimationController:Play(model, attack.Animation, windup)
	VFXController:Trail(model, windup + 0.18)
	AudioController:Play(attack.Sound, root.Position)
	task.delay(windup, function()
		if root.Parent then
			VFXController:Slash(root, attackId)
		end
	end)
end

function CombatController:TryAttack(input: "M1" | "Heavy"): boolean
	if not canAct() then
		-- Buffer one press if we will be free soon.
		if Time.now() + CombatConfig.InputBuffer >= state.busyUntil then
			state.buffered = input
			state.bufferedAt = os.clock()
		end
		return false
	end
	local now = Time.now()
	if state.blocking then
		if now < state.counterUntil then
			-- Attacking out of a perfect block: drop guard, then counter.
			-- BlockEnd and the attack travel on the same ordered remote.
			CombatController:EndBlock()
		else
			return false
		end
	end

	local character = myCharacter() :: Model
	local attackId, newIndex = AttackResolver.resolve(input, {
		now = now,
		comboIndex = state.comboIndex,
		lastM1Time = state.lastM1Time,
		lastDodgeTime = state.lastDodgeTime,
		airborne = not MovementController:IsGrounded(),
		counterReady = now < state.counterUntil,
		isReady = function(id)
			return now >= (state.cooldowns[id] or 0)
		end,
	})
	if not attackId then
		return false
	end
	local attack = AttackResolver.get(attackId) :: any

	-- Commit locally exactly as the server will.
	if attackId == "Counter" then
		state.counterUntil = 0
		UIController:HideCounterPrompt()
	end
	if string.sub(attackId, 1, 3) == "M1_" then
		state.lastM1Time = now
	end
	state.comboIndex = newIndex
	if attack.Cooldown then
		state.cooldowns[attackId] = now + attack.Cooldown
		if attackId == "Heavy" then
			UIController:StartCooldown("Heavy", attack.Cooldown)
		end
	end
	local lock = attack.Windup + attack.Recovery + (if attack.EndsCombo then CombatConfig.ComboEndLag else 0)
	state.busyUntil = now + lock
	MovementController:SetAttackLock(state.busyUntil)

	local direction = aimDirection()
	Net.Combat:FireServer(input, { dir = direction })

	playAttackPresentation(character, attackId)
	if attackId == "AirSlam" then
		local _, _, root = MovementController:GetCharacter()
		if root then
			Physics.Burst(root, direction * attack.Lunge + Vector3.new(0, -55, 0), 0.1)
		end
	else
		MovementController:Lunge(direction, attack.Lunge, 0.12)
	end
	return true
end

function CombatController:StartBlock()
	if state.blocking or not canAct() then
		return
	end
	state.blocking = true
	MovementController:SetBlocking(true)
	AnimationController:SetBlocking(myCharacter(), true)
	Net.Combat:FireServer("BlockStart")
end

function CombatController:EndBlock()
	if not state.blocking then
		return
	end
	state.blocking = false
	MovementController:SetBlocking(false)
	AnimationController:SetBlocking(myCharacter(), false)
	Net.Combat:FireServer("BlockEnd")
end

function CombatController:TryDodge()
	local now = Time.now()
	if not canAct() or now < (state.cooldowns.Dodge or 0) then
		return
	end
	if not CombatConfig.Dodge.AirDodgeAllowed and not MovementController:IsGrounded() then
		return
	end
	local _, humanoid, root = MovementController:GetCharacter()
	if not humanoid or not root then
		return
	end

	self:EndBlock()
	local direction = ModelUtil.flat(humanoid.MoveDirection)
	if direction == Vector3.zero then
		direction = -ModelUtil.flat(root.CFrame.LookVector)
	end
	state.cooldowns.Dodge = now + CombatConfig.Dodge.Cooldown
	state.lastDodgeTime = now
	UIController:StartCooldown("Dodge", CombatConfig.Dodge.Cooldown)
	MovementController:Dodge(direction)
	Net.Combat:FireServer("Dodge", { dir = direction })
end

-- Server broadcasts ---------------------------------------------------------

local function involvesMe(...: Model?): boolean
	local character = myCharacter()
	for _, model in { ... } do
		if model ~= nil and model == character then
			return true
		end
	end
	return false
end

local function hitPoint(attacker: Model?, victim: Model): Vector3?
	local victimRoot = ModelUtil.getRoot(victim)
	if not victimRoot then
		return nil
	end
	local attackerRoot = ModelUtil.getRoot(attacker)
	if attackerRoot then
		local toward = ModelUtil.flat(attackerRoot.Position - victimRoot.Position)
		return victimRoot.Position + toward * 1.2 + Vector3.new(0, 0.8, 0)
	end
	return victimRoot.Position
end

local handlers = {}

handlers[VFX.Attack] = function(attacker: Model?, attackId: string, windup: number?)
	if not attacker or attacker == myCharacter() or type(attackId) ~= "string" then
		return -- our own attacks were already predicted
	end
	playAttackPresentation(attacker, attackId, windup)
	-- Enemy telegraph: a glint at the start of every readable windup.
	-- Gold = blockable, red = guard break (dodge it).
	if
		type(windup) == "number"
		and windup >= EnemyConfig.GlintThreshold
		and Players:GetPlayerFromCharacter(attacker) == nil
	then
		local attack = AttackResolver.get(attackId)
		VFXController:Glint(attacker, attack ~= nil and attack.GuardBreak == true)
	end
end

handlers[VFX.Stagger] = function(model: Model?, duration: number)
	local root = ModelUtil.getRoot(model)
	if not model or not root then
		return
	end
	AnimationController:Play(model, "Stagger")
	VFXController:Ring(root.Position, 16, Theme.GoldBright)
	VFXController:DamageNumber(root.Position + Vector3.new(0, 2, 0), "STAGGER", Theme.GoldBright, true)
	AudioController:Play("Finisher", root.Position)
	local mine = myCharacter()
	local myRoot = ModelUtil.getRoot(mine)
	if myRoot and (myRoot.Position - root.Position).Magnitude < 40 then
		CameraController:AddTrauma(0.35)
		UIController:Notify(
			`{model.Name} is staggered! ({string.format("%.1f", duration or 0)}s)`,
			Theme.GoldBright
		)
	end
end

handlers[VFX.Shockwave] = function(position: Vector3, radius: number, attackId: string)
	if typeof(position) ~= "Vector3" or type(radius) ~= "number" then
		return
	end
	local roar = attackId == "Roar"
	VFXController:Shockwave(position, radius, if roar then Theme.GoldBright else nil)
	if not roar then
		AudioController:Play("Heavy", position)
	end
	local myRoot = ModelUtil.getRoot(myCharacter())
	if myRoot then
		local distance = (myRoot.Position - position).Magnitude
		if distance < radius * 3 then
			CameraController:AddTrauma(math.clamp(0.55 - distance / (radius * 6), 0.1, 0.55))
		end
	end
end

handlers[VFX.Hit] = function(
	attacker: Model?,
	victim: Model?,
	attackId: string,
	damage: number,
	armoured: boolean
)
	if not victim or type(attackId) ~= "string" then
		return
	end
	local attack = AttackResolver.get(attackId)
	if not attack then
		return
	end
	local position = hitPoint(attacker, victim)
	if not position then
		return
	end
	local heavy = attack.Knockdown == true or attack.GuardBreak == true

	VFXController:Impact(position, if heavy then VFXConfig.HeavySlashColor else nil, if heavy then 1.8 else 1)
	if heavy then
		local root = ModelUtil.getRoot(victim)
		if root then
			VFXController:Ring(root.Position - Vector3.new(0, 2.6, 0), 14, VFXConfig.HeavySlashColor)
		end
	end
	if type(damage) == "number" and damage > 0 then
		local color = if heavy then Theme.DamageColors.Heavy else Theme.DamageColors.Hit
		VFXController:DamageNumber(position, tostring(math.floor(damage + 0.5)), color, heavy)
	end
	AudioController:Play("Impact", position)
	AnimationController:HitStop({ attacker, victim }, attack.HitStop)
	if not armoured then
		-- Hit from behind pitches forward instead of back.
		local victimRoot, attackerRoot = ModelUtil.getRoot(victim), ModelUtil.getRoot(attacker)
		local fromBehind = victimRoot ~= nil
			and attackerRoot ~= nil
			and ModelUtil.flat(victimRoot.CFrame.LookVector)
					:Dot(ModelUtil.flat(attackerRoot.Position - victimRoot.Position))
				< -0.3
		AnimationController:Play(victim, if fromBehind then "HitReactBack" else "HitReact")
	end

	if attacker and attacker == myCharacter() then
		CameraController:AddTrauma(attack.Shake)
		if heavy then
			CameraController:PunchFov(4)
		end
		UIController:RegisterComboHit()
	elseif victim == myCharacter() then
		CameraController:AddTrauma(attack.Shake * 1.3)
		UIController:Flash(Theme.Health, 0.12)
		-- The server interrupted us: drop local block/attack state.
		state.comboIndex = 0
		if state.blocking then
			CombatController:EndBlock()
		end
	end
end

handlers[VFX.Block] = function(attacker: Model?, victim: Model?, _chip: number)
	if not victim then
		return
	end
	local position = hitPoint(attacker, victim)
	if not position then
		return
	end
	VFXController:Impact(position, VFXConfig.BlockColor, 0.8)
	VFXController:DamageNumber(position, "BLOCK", Theme.DamageColors.Block)
	AudioController:Play("Block", position)
	AnimationController:Play(victim, "BlockImpact")
	task.delay(0.06, function()
		if victim:GetAttribute("Blocking") == true then
			AnimationController:SetBlocking(victim, true) -- return to the held guard
		end
	end)
	if involvesMe(attacker, victim) then
		CameraController:AddTrauma(0.1)
	end
end

handlers[VFX.PerfectBlock] = function(attacker: Model?, victim: Model?)
	if not victim then
		return
	end
	local position = hitPoint(attacker, victim)
	if not position then
		return
	end
	VFXController:Impact(position, VFXConfig.PerfectBlockColor, 2.2)
	VFXController:Ring(position, 10, VFXConfig.PerfectBlockColor)
	VFXController:DamageNumber(position, "PERFECT", Theme.DamageColors.PerfectBlock, true)
	AudioController:Play("PerfectBlock", position)
	AnimationController:HitStop({ attacker, victim }, 0.12)
	if attacker then
		AnimationController:Play(attacker, "Stagger")
	end
	if victim == myCharacter() then
		UIController:Flash(VFXConfig.PerfectBlockColor, 0.3)
		CameraController:AddTrauma(0.2)
	elseif attacker == myCharacter() then
		CameraController:AddTrauma(0.3)
		state.comboIndex = 0
	end
end

handlers[VFX.GuardBreak] = function(attacker: Model?, victim: Model?, _damage: number)
	if not victim then
		return
	end
	local position = hitPoint(attacker, victim)
	if not position then
		return
	end
	VFXController:Impact(position, Theme.DamageColors.GuardBreak, 2)
	VFXController:DamageNumber(position, "GUARD BREAK", Theme.DamageColors.GuardBreak, true)
	AudioController:Play("GuardBreak", position)
	AnimationController:Play(victim, "Stagger")
	if victim == myCharacter() then
		CombatController:EndBlock()
		CameraController:AddTrauma(0.4)
	elseif attacker == myCharacter() then
		CameraController:AddTrauma(0.3)
	end
end

handlers[VFX.Dodge] = function(model: Model?)
	if not model or model == myCharacter() then
		return
	end
	local root = ModelUtil.getRoot(model)
	AnimationController:Play(model, "Dodge")
	if root then
		VFXController:Dust(root.Position - Vector3.new(0, 2.5, 0), 5)
		AudioController:Play("Dodge", root.Position)
	end
end

handlers[VFX.Dodged] = function(_attacker: Model?, victim: Model?)
	local root = ModelUtil.getRoot(victim)
	if root then
		-- Boss intro / phase change: hits are ignored, say so instead of "MISS".
		local text = if victim and victim:GetAttribute("Invulnerable") == true then "IMMUNE" else "MISS"
		VFXController:DamageNumber(root.Position, text, Theme.DamageColors.Dodged)
	end
end

local combatHandlers = {}

combatHandlers[Net.CombatEvents.Knockback] = function(
	velocity: Vector3,
	duration: number,
	knockdownTime: number
)
	MovementController:ApplyKnockback(velocity, duration, knockdownTime)
end

combatHandlers[Net.CombatEvents.CounterReady] = function(untilTime: number)
	if type(untilTime) ~= "number" then
		return
	end
	state.counterUntil = untilTime
	UIController:ShowCounterPrompt(untilTime)
end

combatHandlers[Net.CombatEvents.Rejected] = function(_reason: string)
	-- Server disagreed with a prediction (latency, stun we had not seen yet).
	-- Restart the chain so the next press matches the server again.
	state.comboIndex = 0
end

-- Other combatants' guard stance follows their replicated Blocking attribute.
local function watchCombatant(model: Instance)
	if not model:IsA("Model") then
		return
	end
	model:GetAttributeChangedSignal("Blocking"):Connect(function()
		if model ~= myCharacter() then
			AnimationController:SetBlocking(model, model:GetAttribute("Blocking") == true)
		end
	end)
	if model ~= myCharacter() and model:GetAttribute("Blocking") == true then
		AnimationController:SetBlocking(model, true)
	end
	-- Death: collapse pose for enemies (players use Roblox's own death).
	local humanoid = ModelUtil.getHumanoid(model)
	if humanoid and not Players:GetPlayerFromCharacter(model) then
		humanoid.Died:Once(function()
			AnimationController:SetBlocking(model, false)
			AnimationController:Play(model, "Death")
		end)
	end
end

-- Lifecycle ------------------------------------------------------------------

local function resetState()
	state.comboIndex = 0
	state.lastM1Time = 0
	state.lastDodgeTime = 0
	state.busyUntil = 0
	table.clear(state.cooldowns)
	state.blocking = false
	state.counterUntil = 0
	state.buffered = nil
end

local function onStep()
	-- Server stun overrides local block.
	if state.blocking and isStunned() then
		state.blocking = false
		MovementController:SetBlocking(false)
		AnimationController:SetBlocking(myCharacter(), false)
	end

	if not canAct() then
		return
	end

	-- Buffered press, then held-M1 auto chain, then held block resume.
	if state.buffered and os.clock() - state.bufferedAt <= CombatConfig.InputBuffer * 2 then
		local input = state.buffered :: any
		state.buffered = nil
		CombatController:TryAttack(input)
		return
	end
	state.buffered = nil

	if InputController:IsHeld("M1") and not state.blocking then
		CombatController:TryAttack("M1")
	elseif InputController:IsHeld("Block") and not state.blocking then
		CombatController:StartBlock()
	end
end

function CombatController:Init()
	CameraController:SetShakeScale(VFXController:GetShakeScale())
end

function CombatController:Start()
	InputController.ActionBegan:Connect(function(action)
		if action == "M1" then
			self:TryAttack("M1")
		elseif action == "Heavy" then
			self:TryAttack("Heavy")
		elseif action == "Block" then
			self:StartBlock()
		elseif action == "Dodge" then
			self:TryDodge()
		elseif action == "LockOn" then
			CameraController:ToggleLock()
		elseif string.sub(action, 1, 5) == "Skill" then
			if player:GetAttribute("PowerUnlocked") == true then
				UIController:Notify(
					"Tidecaller awakened - its skills arrive in the next update",
					Theme.GoldBright
				)
			else
				UIController:Notify("Elemental power not yet awakened", Theme.TextDim)
			end
		end
	end)
	InputController.ActionEnded:Connect(function(action)
		if action == "Block" then
			self:EndBlock()
		end
	end)

	Net.VFX.OnClientEvent:Connect(function(kind, ...)
		local handler = handlers[kind]
		if handler then
			handler(...)
		end
	end)
	Net.Combat.OnClientEvent:Connect(function(kind, ...)
		local handler = combatHandlers[kind]
		if handler then
			handler(...)
		end
	end)

	CollectionService:GetInstanceAddedSignal(ModelUtil.COMBATANT_TAG):Connect(watchCombatant)
	for _, model in CollectionService:GetTagged(ModelUtil.COMBATANT_TAG) do
		watchCombatant(model)
	end

	player.CharacterAdded:Connect(resetState)
	RunService.Heartbeat:Connect(onStep)
end

return CombatController
