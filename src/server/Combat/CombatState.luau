--[[
	CombatState
	Server-owned combat state for every combatant (players AND NPCs). The client
	never writes any of this; it only reads the replicated attributes:

	  Blocking      boolean   currently holding block
	  Guard         number    remaining guard meter
	  StunnedUntil  number    server timestamp; stunned while now < value
	  IFramesUntil  number    server timestamp; invulnerable while now < value
	  CounterUntil  number    server timestamp; counter attack available
	  BusyUntil     number    server timestamp; attacking/recovering
	  InCombatUntil number    server timestamp; combat stance / no regen
	  Poise/MaxPoise number   NPC hyper-armour (only on armoured enemies/boss)
	  Invulnerable  boolean   boss intro / phase transition: hits are ignored
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatConfig = require(ReplicatedStorage.Shared.Config.CombatConfig)
local ModelUtil = require(ReplicatedStorage.Shared.Utilities.ModelUtil)
local Time = require(ReplicatedStorage.Shared.Utilities.Time)

export type State = {
	model: Model,
	humanoid: Humanoid,
	root: BasePart,
	player: Player?,
	isPlayer: boolean,

	comboIndex: number,
	lastM1Time: number,
	busyUntil: number,
	cooldowns: { [string]: number },
	attackToken: number, -- bumped to cancel an attack still in windup

	blocking: boolean,
	blockStart: number,
	lastBlockEnd: number,
	guard: number,
	lastGuardDamage: number,

	stunnedUntil: number,
	iframesUntil: number,
	counterUntil: number,
	lastDodgeTime: number,
	stunImmuneUntil: number,
	chainHits: number,
	lastHitTaken: number,
	knockedDownUntil: number,

	damageMultiplier: number,
	windupScale: number, -- >1 slows windups (NPC telegraphs); clients are told the real windup
	recoveryScale: number, -- >1 lengthens recovery after each attack (NPC punish windows)
	damageTakenMultiplier: number, -- <1 reduces incoming damage (player defense from level)
	queuedAttack: { input: string, aim: Vector3? }?, -- one attack waiting out network jitter
	poise: number?, -- NPC/boss hyper-armour; nil = none
	maxPoise: number?,
	invulnerable: boolean, -- scripted invulnerability (boss intro / phase transition)
	damageBy: { [any]: number }, -- attribution for shared rewards
	lastAttacker: Model?,
}

local CombatState = {}

local states: { [Model]: State } = {}

function CombatState.Register(model: Model, player: Player?): State?
	local humanoid = ModelUtil.getHumanoid(model)
	local root = ModelUtil.getRoot(model)
	if not humanoid or not root then
		warn(`[CombatState] {model:GetFullName()} has no Humanoid/HumanoidRootPart`)
		return nil
	end

	local state: State = {
		model = model,
		humanoid = humanoid,
		root = root,
		player = player,
		isPlayer = player ~= nil,

		comboIndex = 0,
		lastM1Time = 0,
		busyUntil = 0,
		cooldowns = {},
		attackToken = 0,

		blocking = false,
		blockStart = 0,
		lastBlockEnd = 0,
		guard = CombatConfig.Block.MaxGuard,
		lastGuardDamage = 0,

		stunnedUntil = 0,
		iframesUntil = 0,
		counterUntil = 0,
		lastDodgeTime = 0,
		stunImmuneUntil = 0,
		chainHits = 0,
		lastHitTaken = 0,
		knockedDownUntil = 0,

		damageMultiplier = 1,
		windupScale = 1,
		recoveryScale = 1,
		damageTakenMultiplier = 1,
		queuedAttack = nil,
		poise = nil,
		maxPoise = nil,
		invulnerable = false,
		damageBy = {},
		lastAttacker = nil,
	}
	states[model] = state

	model:SetAttribute("Blocking", false)
	model:SetAttribute("Guard", state.guard)
	model:SetAttribute("StunnedUntil", 0)
	model:SetAttribute("IFramesUntil", 0)
	model:SetAttribute("CounterUntil", 0)
	model:SetAttribute("BusyUntil", 0)
	model:SetAttribute("InCombatUntil", 0)
	CollectionService:AddTag(model, ModelUtil.COMBATANT_TAG)

	model.Destroying:Once(function()
		states[model] = nil
	end)
	humanoid.Died:Once(function()
		state.blocking = false
		model:SetAttribute("Blocking", false)
	end)

	return state
end

function CombatState.Unregister(model: Model)
	states[model] = nil
	CollectionService:RemoveTag(model, ModelUtil.COMBATANT_TAG)
end

function CombatState.Get(model: Model?): State?
	if not model then
		return nil
	end
	return states[model]
end

function CombatState.All(): { [Model]: State }
	return states
end

-- Helpers -----------------------------------------------------------------

function CombatState.IsAlive(state: State): boolean
	return state.model.Parent ~= nil and state.humanoid.Health > 0
end

function CombatState.IsStunned(state: State): boolean
	return Time.now() < state.stunnedUntil
end

function CombatState.IsBusy(state: State): boolean
	return Time.now() < state.busyUntil
end

function CombatState.CanAct(state: State): (boolean, string?)
	if not CombatState.IsAlive(state) then
		return false, "dead"
	end
	if CombatState.IsStunned(state) then
		return false, "stunned"
	end
	if Time.now() < state.knockedDownUntil then
		return false, "knocked down"
	end
	if CombatState.IsBusy(state) then
		return false, "busy"
	end
	return true, nil
end

function CombatState.IsReady(state: State, key: string): boolean
	return Time.now() >= (state.cooldowns[key] or 0)
end

function CombatState.SetCooldown(state: State, key: string, duration: number)
	state.cooldowns[key] = Time.now() + duration
end

function CombatState.SetBusy(state: State, duration: number)
	state.busyUntil = math.max(state.busyUntil, Time.now() + duration)
	state.model:SetAttribute("BusyUntil", state.busyUntil)
end

function CombatState.SetBlocking(state: State, blocking: boolean)
	if state.blocking == blocking then
		return
	end
	local now = Time.now()
	state.blocking = blocking
	if blocking then
		-- Spam protection: re-raising block too quickly gives no perfect window.
		if now - state.lastBlockEnd < CombatConfig.Block.MinHoldBetweenTaps then
			state.blockStart = -math.huge
		else
			state.blockStart = now
		end
	else
		state.lastBlockEnd = now
	end
	state.model:SetAttribute("Blocking", blocking)
end

function CombatState.Stun(state: State, duration: number)
	local deadline = Time.now() + duration
	if deadline > state.stunnedUntil then
		state.stunnedUntil = deadline
		state.model:SetAttribute("StunnedUntil", deadline)
	end
	-- Being stunned interrupts anything in windup, drops block and any queued input.
	state.attackToken += 1
	state.queuedAttack = nil
	CombatState.SetBlocking(state, false)
end

function CombatState.SetGuard(state: State, value: number)
	state.guard = math.clamp(value, 0, CombatConfig.Block.MaxGuard)
	state.model:SetAttribute("Guard", math.floor(state.guard + 0.5))
end

-- Gives (or removes, with nil) hyper-armour. Replicated for the boss poise bar.
function CombatState.SetPoise(state: State, value: number?, max: number?)
	if max ~= nil then
		state.maxPoise = max
		state.model:SetAttribute("MaxPoise", max)
	end
	state.poise = if value ~= nil and state.maxPoise then math.clamp(value, 0, state.maxPoise) else value
	state.model:SetAttribute("Poise", if state.poise then math.floor(state.poise + 0.5) else nil)
end

function CombatState.SetInvulnerable(state: State, invulnerable: boolean)
	state.invulnerable = invulnerable
	state.model:SetAttribute("Invulnerable", invulnerable)
end

function CombatState.TagCombat(state: State)
	local deadline = Time.now() + CombatConfig.Movement.CombatTagDuration
	state.model:SetAttribute("InCombatUntil", deadline)
end

-- Guard regeneration for everyone, one loop for all combatants.
function CombatState.Tick(dt: number)
	local now = Time.now()
	local block = CombatConfig.Block
	for _, state in states do
		if
			not state.blocking
			and state.guard < block.MaxGuard
			and now - state.lastGuardDamage > block.GuardRegenDelay
		then
			CombatState.SetGuard(state, state.guard + block.GuardRegenPerSecond * dt)
		end
	end
end

return CombatState
