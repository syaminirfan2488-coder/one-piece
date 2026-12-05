--[[
	CombatService
	Server-authoritative melee combat for players and NPCs alike.

	Clients only ask ("I pressed M1 facing this way"). The server decides
	whether the action is legal, which attack it becomes, when the hitbox is
	tested, who was hit, and every consequence: damage, block, perfect block,
	guard break, dodge i-frames, stun, stun resistance, knockback, knockdown
	and damage attribution.

	NPC AI calls the same RequestAttack / SetBlock / RequestDodge functions,
	so enemies obey exactly the same rules as players.

	Signals for other systems (quests, rewards, bosses):
	  HitResolved(attackerState, victimState, damage, result)
	  Killed(victimState, killerState?)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AttackResolver = require(ReplicatedStorage.Shared.Combat.AttackResolver)
local CombatConfig = require(ReplicatedStorage.Shared.Config.CombatConfig)
local ModelUtil = require(ReplicatedStorage.Shared.Utilities.ModelUtil)
local Net = require(ReplicatedStorage.Shared.Utilities.Net)
local Physics = require(ReplicatedStorage.Shared.Combat.Physics)
local Signal = require(ReplicatedStorage.Shared.Utilities.Signal)
local Time = require(ReplicatedStorage.Shared.Utilities.Time)
local Types = require(ReplicatedStorage.Shared.Types)

local CombatState = require(script.Parent.Parent.Combat.CombatState)
local Hitbox = require(script.Parent.Parent.Combat.Hitbox)
local Validate = require(script.Parent.Parent.Utilities.Validate)
local AntiExploitService = require(script.Parent.AntiExploitService)

type State = CombatState.State
type AttackData = Types.AttackData

local CombatService = {}
CombatService.HitResolved = Signal.new()
CombatService.Killed = Signal.new()

local VFX = Net.VFXEvents
local Block = CombatConfig.Block
local Resist = CombatConfig.StunResistance

local killedFlags: { [Model]: boolean } = setmetatable({}, { __mode = "k" }) :: any

local function reject(state: State, reason: string)
	if CombatConfig.Debug.LogRejections then
		print(`[Combat] rejected {state.model.Name}: {reason}`)
	end
	if state.player then
		Net.Combat:FireClient(state.player, Net.CombatEvents.Rejected, reason)
	end
end

local function canDamage(attacker: State, victim: State): boolean
	if attacker == victim then
		return false
	end
	if attacker.isPlayer and victim.isPlayer then
		return CombatConfig.PvPEnabled
	end
	return attacker.isPlayer ~= victim.isPlayer
end

local function attributionKey(state: State): any
	return state.player or state.model
end

-- Physics owner applies movement: server for NPCs, the client for players.
local function push(state: State, velocity: Vector3, duration: number, knockdownTime: number?)
	if state.player then
		AntiExploitService:Exempt(state.player, duration + (knockdownTime or 0) + 0.5)
		Net.Combat:FireClient(
			state.player,
			Net.CombatEvents.Knockback,
			velocity,
			duration,
			knockdownTime or 0
		)
		return
	end
	Physics.Burst(state.root, velocity, duration)
	if knockdownTime and knockdownTime > 0 then
		local humanoid = state.humanoid
		humanoid.PlatformStand = true
		task.delay(knockdownTime, function()
			if humanoid.Parent and humanoid.Health > 0 then
				humanoid.PlatformStand = false
				humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
			end
		end)
	end
end

local function dealDamage(attacker: State, victim: State, amount: number): number
	if amount <= 0 or not CombatState.IsAlive(victim) then
		return 0
	end
	local before = victim.humanoid.Health
	victim.humanoid:TakeDamage(amount)
	local dealt = before - victim.humanoid.Health
	if dealt <= 0 then
		return 0 -- e.g. ForceField
	end

	local key = attributionKey(attacker)
	victim.damageBy[key] = (victim.damageBy[key] or 0) + dealt
	victim.lastAttacker = attacker.model
	CombatState.TagCombat(attacker)
	CombatState.TagCombat(victim)

	if victim.humanoid.Health <= 0 and not killedFlags[victim.model] then
		killedFlags[victim.model] = true
		CombatService.Killed:Fire(victim, attacker)
	end
	return dealt
end

local function guardBreak(attacker: State, victim: State, attack: AttackData)
	CombatState.SetBlocking(victim, false)
	CombatState.SetGuard(victim, 0)
	victim.lastGuardDamage = Time.now()
	CombatState.Stun(victim, Block.GuardBreakStun)
	local damage = dealDamage(attacker, victim, attack.Damage * attacker.damageMultiplier * 0.5)
	Net.VFX:FireAllClients(VFX.GuardBreak, attacker.model, victim.model, damage)
	CombatService.HitResolved:Fire(attacker, victim, damage, "GuardBreak")
end

-- Resolves one attack connecting with one victim.
function CombatService:ApplyHit(attacker: State, victim: State, attackId: string, attack: AttackData)
	if not CombatState.IsAlive(victim) or not canDamage(attacker, victim) then
		return
	end
	local now = Time.now()

	-- 1. Dodge i-frames
	if now < victim.iframesUntil then
		Net.VFX:FireAllClients(VFX.Dodged, attacker.model, victim.model)
		self.HitResolved:Fire(attacker, victim, 0, "Dodged")
		return
	end

	local toAttacker = ModelUtil.flat(attacker.root.Position - victim.root.Position)
	local pushDirection = -toAttacker
	if pushDirection == Vector3.zero then
		pushDirection = ModelUtil.flat(attacker.root.CFrame.LookVector)
	end
	local facingAttacker = ModelUtil.flat(victim.root.CFrame.LookVector):Dot(toAttacker) > Block.FrontAngleDot

	-- 2. Blocking (only from the front)
	if victim.blocking and facingAttacker then
		if now - victim.blockStart <= Block.PerfectWindow then
			-- Perfect block: attacker is staggered, defender earns a counter.
			CombatState.Stun(attacker, Block.PerfectAttackerStun)
			victim.counterUntil = now + Block.CounterWindow
			victim.model:SetAttribute("CounterUntil", victim.counterUntil)
			if victim.player then
				Net.Combat:FireClient(victim.player, Net.CombatEvents.CounterReady, victim.counterUntil)
			end
			Net.VFX:FireAllClients(VFX.PerfectBlock, attacker.model, victim.model)
			self.HitResolved:Fire(attacker, victim, 0, "PerfectBlock")
			return
		end

		if attack.GuardBreak then
			guardBreak(attacker, victim, attack)
			return
		end

		CombatState.SetGuard(victim, victim.guard - attack.Damage * Block.GuardDamageMultiplier)
		victim.lastGuardDamage = now
		if victim.guard <= 0 then
			guardBreak(attacker, victim, attack)
			return
		end

		local chip =
			dealDamage(attacker, victim, attack.Damage * attacker.damageMultiplier * Block.ChipDamage)
		push(victim, pushDirection * attack.Knockback * Block.BlockedKnockbackScale, 0.12)
		Net.VFX:FireAllClients(VFX.Block, attacker.model, victim.model, chip)
		self.HitResolved:Fire(attacker, victim, chip, "Block")
		return
	end

	-- 3. Clean hit
	local damage = dealDamage(attacker, victim, attack.Damage * attacker.damageMultiplier)

	if now - victim.lastHitTaken > Resist.ChainWindow then
		victim.chainHits = 0
	end
	victim.chainHits += 1
	victim.lastHitTaken = now

	local immune = now < victim.stunImmuneUntil
	if not immune and victim.chainHits >= Resist.MaxChainHits then
		victim.stunImmuneUntil = now + Resist.ImmunityDuration
		victim.chainHits = 0
		immune = true
	end

	-- Poise (hyper-armour) for elites and bosses: absorbs stun until broken.
	local armoured = false
	if victim.poise ~= nil then
		victim.poise -= damage
		if victim.poise > 0 then
			armoured = true
		else
			victim.poise = victim.model:GetAttribute("MaxPoise") or 0
		end
	end

	if not immune and not armoured and CombatState.IsAlive(victim) then
		local velocity = pushDirection * attack.Knockback + Vector3.new(0, attack.Lift, 0)
		if attack.Knockdown then
			local downTime = Resist.KnockdownTime
			CombatState.Stun(victim, attack.Stun + downTime * 0.5)
			victim.knockedDownUntil = now + downTime
			victim.stunImmuneUntil = now + downTime + Resist.GetUpProtection
			push(victim, velocity, 0.2, downTime)
		else
			CombatState.Stun(victim, attack.Stun)
			push(victim, velocity, 0.12)
		end
		victim.comboIndex = 0
	end

	Net.VFX:FireAllClients(VFX.Hit, attacker.model, victim.model, attackId, damage, immune or armoured)
	self.HitResolved:Fire(attacker, victim, damage, "Hit")
end

-- Commits to an attack: locks the attacker, broadcasts it, tests the hitbox after windup.
function CombatService:ExecuteAttack(state: State, attackId: string, aim: Vector3?, newComboIndex: number)
	local attack = AttackResolver.get(attackId)
	if not attack then
		return
	end
	local now = Time.now()

	if attackId == "Counter" then
		state.counterUntil = 0
		state.model:SetAttribute("CounterUntil", 0)
	end
	if string.sub(attackId, 1, 3) == "M1_" then
		state.lastM1Time = now
	end
	state.comboIndex = newComboIndex
	if attack.Cooldown then
		CombatState.SetCooldown(state, attackId, attack.Cooldown)
	end
	CombatState.SetBusy(
		state,
		attack.Windup + attack.Recovery + (if attack.EndsCombo then CombatConfig.ComboEndLag else 0)
	)
	CombatState.TagCombat(state)

	state.attackToken += 1
	local token = state.attackToken

	-- Direction: the client's aim if it is plausible, otherwise current facing.
	local facing = ModelUtil.flat(state.root.CFrame.LookVector)
	local direction = facing
	if aim then
		local flatAim = ModelUtil.flat(aim)
		if
			flatAim ~= Vector3.zero
			and (not state.isPlayer or flatAim:Dot(facing) >= CombatConfig.MaxAttackDirectionDeviation)
		then
			direction = flatAim
		end
	end
	if direction == Vector3.zero then
		direction = Vector3.new(0, 0, -1)
	end

	if not state.isPlayer then
		local position = state.root.Position
		state.root.CFrame = CFrame.lookAt(position, position + direction)
		if attack.Lunge > 0 then
			Physics.Burst(state.root, direction * attack.Lunge, 0.12)
		end
	end

	Net.VFX:FireAllClients(VFX.Attack, state.model, attackId)

	task.delay(attack.Windup, function()
		if state.attackToken ~= token or not CombatState.IsAlive(state) then
			return -- interrupted (stunned, died) during windup
		end
		local origin = state.root.Position
		local cframe = CFrame.lookAt(origin, origin + direction) * CFrame.new(0, 0, -attack.HitboxOffset)
		for _, model in Hitbox.QueryBox(cframe, attack.HitboxSize, { state.model }) do
			local victim = CombatState.Get(model)
			if victim then
				self:ApplyHit(state, victim, attackId, attack)
			end
		end
	end)
end

-- Public entry point for players (via remote) and AI. Returns the attack used.
function CombatService:RequestAttack(state: State, input: Types.AttackInput, aim: Vector3?): string?
	local ok, why = CombatState.CanAct(state)
	if not ok then
		reject(state, why or "cannot act")
		return nil
	end
	if state.blocking then
		reject(state, "blocking")
		return nil
	end

	local now = Time.now()
	local attackId, newIndex = AttackResolver.resolve(input, {
		now = now,
		comboIndex = state.comboIndex,
		lastM1Time = state.lastM1Time,
		lastDodgeTime = state.lastDodgeTime,
		airborne = not Hitbox.IsGrounded(state.model),
		counterReady = now < state.counterUntil,
		isReady = function(id)
			return CombatState.IsReady(state, id)
		end,
	})
	if not attackId then
		reject(state, "cooldown")
		return nil
	end

	self:ExecuteAttack(state, attackId, aim, newIndex)
	return attackId
end

function CombatService:SetBlock(state: State, blocking: boolean): boolean
	if not blocking then
		CombatState.SetBlocking(state, false)
		return true
	end
	local ok, why = CombatState.CanAct(state)
	if not ok then
		reject(state, why or "cannot block")
		return false
	end
	CombatState.SetBlocking(state, true)
	CombatState.TagCombat(state)
	return true
end

function CombatService:RequestDodge(state: State, direction: Vector3?): boolean
	local ok, why = CombatState.CanAct(state)
	if not ok then
		reject(state, why or "cannot dodge")
		return false
	end
	if not CombatState.IsReady(state, "Dodge") then
		reject(state, "dodge cooldown")
		return false
	end
	if not CombatConfig.Dodge.AirDodgeAllowed and not Hitbox.IsGrounded(state.model) then
		reject(state, "airborne")
		return false
	end

	local now = Time.now()
	CombatState.SetBlocking(state, false)
	CombatState.SetCooldown(state, "Dodge", CombatConfig.Dodge.Cooldown)
	state.iframesUntil = now + CombatConfig.Dodge.IFrames
	state.lastDodgeTime = now
	state.model:SetAttribute("IFramesUntil", state.iframesUntil)

	local flat = if direction then ModelUtil.flat(direction) else Vector3.zero
	if flat == Vector3.zero then
		flat = -ModelUtil.flat(state.root.CFrame.LookVector)
	end

	if state.player then
		AntiExploitService:Exempt(state.player, CombatConfig.Dodge.Duration + 0.4)
	else
		Physics.Burst(state.root, flat * CombatConfig.Dodge.Speed, CombatConfig.Dodge.Duration)
	end
	Net.VFX:FireAllClients(VFX.Dodge, state.model, flat)
	return true
end

-- Remote handling ----------------------------------------------------------

local function onCombatRemote(player: Player, action: any, payload: any)
	if not Validate.string(action, 16) or Net.CombatActions[action] ~= action then
		return
	end
	if not AntiExploitService:CheckRemote(player, action) then
		return
	end
	local state = CombatState.Get(player.Character)
	if not state then
		return
	end

	if action == "M1" or action == "Heavy" then
		CombatService:RequestAttack(state, action, Validate.optionalDirection(payload, "dir"))
	elseif action == "BlockStart" then
		CombatService:SetBlock(state, true)
	elseif action == "BlockEnd" then
		CombatService:SetBlock(state, false)
	elseif action == "Dodge" then
		CombatService:RequestDodge(state, Validate.optionalDirection(payload, "dir"))
	end
end

function CombatService:Init()
	Net.Combat.OnServerEvent:Connect(onCombatRemote)
	Players.PlayerRemoving:Connect(function(player)
		-- Drop attribution entries keyed by the leaving player.
		for _, state in CombatState.All() do
			state.damageBy[player] = nil
		end
	end)
end

function CombatService:Start() end

return CombatService
