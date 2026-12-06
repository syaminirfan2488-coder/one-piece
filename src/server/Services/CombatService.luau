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

	Signals for other systems (quests, rewards, bosses, AI):
	  HitResolved(attackerState, victimState, damage, result, attackId?)
	  Killed(victimState, killerState?)
	  PoiseBroken(victimState, attackerState)   hyper-armour broken: stagger it
	  AttackStarted(state, attackId, windup, direction)   AI reads player swings

	NPC-only entry points (Stage 3):
	  RequestNamedAttack  a specific attack id from AttackRegistry (boss moves)
	  ExecuteShapedAttack telegraphed ground areas (circles / lanes) that resolve
	                      through the same ApplyHit -> DefenseResolver path
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AttackResolver = require(ReplicatedStorage.Shared.Combat.AttackResolver)
local DefenseResolver = require(ReplicatedStorage.Shared.Combat.DefenseResolver)
local CombatConfig = require(ReplicatedStorage.Shared.Config.CombatConfig)
local ModelUtil = require(ReplicatedStorage.Shared.Utilities.ModelUtil)
local Net = require(ReplicatedStorage.Shared.Utilities.Net)
local Physics = require(ReplicatedStorage.Shared.Combat.Physics)
local Signal = require(ReplicatedStorage.Shared.Utilities.Signal)
local Time = require(ReplicatedStorage.Shared.Utilities.Time)
local Types = require(ReplicatedStorage.Shared.Types)

local CombatState = require(script.Parent.Parent.Combat.CombatState)
local Hitbox = require(script.Parent.Parent.Combat.Hitbox)
local Telegraph = require(script.Parent.Parent.Combat.Telegraph)
local Validate = require(script.Parent.Parent.Utilities.Validate)
local AntiExploitService = require(script.Parent.AntiExploitService)

type State = CombatState.State
type AttackData = Types.AttackData

local CombatService = {}
CombatService.HitResolved = Signal.new()
CombatService.Killed = Signal.new()
CombatService.PoiseBroken = Signal.new()
CombatService.AttackStarted = Signal.new()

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

-- Studio debugging (CombatConfig.Debug.LogHits): one Output line per resolved hit.
local function logHit(attacker: State, victim: State, attackId: string?, result: string, damage: number)
	if CombatConfig.Debug.LogHits then
		print(
			`[Combat] {attacker.model.Name} -> {victim.model.Name} {attackId or "?"}: {result} {string.format(
				"%.1f",
				damage
			)} dmg, health {string.format("%.0f", victim.humanoid.Health)}/{victim.humanoid.MaxHealth}`
		)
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
	-- Defense (player level) is applied here, on the server, for every source.
	amount *= victim.damageTakenMultiplier or 1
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

local function guardBreak(attacker: State, victim: State, attack: AttackData, damageScale: number)
	CombatState.SetBlocking(victim, false)
	CombatState.SetGuard(victim, 0)
	victim.lastGuardDamage = Time.now()
	CombatState.Stun(victim, Block.GuardBreakStun)
	local damage = dealDamage(attacker, victim, attack.Damage * attacker.damageMultiplier * damageScale)
	Net.VFX:FireAllClients(VFX.GuardBreak, attacker.model, victim.model, damage)
	logHit(attacker, victim, nil, "GuardBreak", damage)
	CombatService.HitResolved:Fire(attacker, victim, damage, "GuardBreak")
end

-- Seconds of ping we wait for before resolving a hit on this victim (players only).
local function latencyAllowance(state: State): number
	local player = state.player
	if not player then
		return 0
	end
	local ok, ping = pcall(player.GetNetworkPing, player)
	if not ok or type(ping) ~= "number" or ping ~= ping then
		return 0
	end
	return math.clamp(ping, 0, CombatConfig.Network.MaxLatencyCompensation)
end

-- Applies a verdict from DefenseResolver. hitTime is when the hitbox connected.
function CombatService:_resolveHit(
	attacker: State,
	victim: State,
	attackId: string,
	attack: AttackData,
	hitTime: number
)
	if not CombatState.IsAlive(victim) or not attacker.model.Parent then
		return
	end
	local now = Time.now()
	if victim.invulnerable then
		Net.VFX:FireAllClients(VFX.Dodged, attacker.model, victim.model)
		logHit(attacker, victim, attackId, "Invulnerable", 0)
		return
	end

	local toAttacker = ModelUtil.flat(attacker.root.Position - victim.root.Position)
	local pushDirection = -toAttacker
	if pushDirection == Vector3.zero then
		pushDirection = ModelUtil.flat(attacker.root.CFrame.LookVector)
	end

	local verdict = DefenseResolver.resolve(attack, {
		now = hitTime,
		iframesUntil = victim.iframesUntil,
		blocking = victim.blocking,
		blockStart = victim.blockStart,
		guard = victim.guard,
		facingDot = ModelUtil.flat(victim.root.CFrame.LookVector):Dot(toAttacker),
	})

	if verdict.result == "Dodged" then
		Net.VFX:FireAllClients(VFX.Dodged, attacker.model, victim.model)
		logHit(attacker, victim, attackId, "Dodged", 0)
		self.HitResolved:Fire(attacker, victim, 0, "Dodged", attackId)
		return
	end

	if verdict.result == "PerfectBlock" then
		-- Attacker is staggered, defender earns a counter.
		CombatState.Stun(attacker, Block.PerfectAttackerStun)
		attacker.comboIndex = 0
		victim.counterUntil = now + Block.CounterWindow
		victim.model:SetAttribute("CounterUntil", victim.counterUntil)
		if victim.player then
			Net.Combat:FireClient(victim.player, Net.CombatEvents.CounterReady, victim.counterUntil)
		end
		Net.VFX:FireAllClients(VFX.PerfectBlock, attacker.model, victim.model)
		logHit(attacker, victim, attackId, "PerfectBlock", 0)
		self.HitResolved:Fire(attacker, victim, 0, "PerfectBlock", attackId)
		return
	end

	if verdict.result == "GuardBreak" then
		guardBreak(attacker, victim, attack, verdict.damageScale)
		return
	end

	if verdict.result == "Block" then
		CombatState.SetGuard(victim, verdict.guardAfter)
		victim.lastGuardDamage = now
		local chip =
			dealDamage(attacker, victim, attack.Damage * attacker.damageMultiplier * verdict.damageScale)
		push(victim, pushDirection * attack.Knockback * Block.BlockedKnockbackScale, 0.12)
		Net.VFX:FireAllClients(VFX.Block, attacker.model, victim.model, chip)
		logHit(attacker, victim, attackId, "Block", chip)
		self.HitResolved:Fire(attacker, victim, chip, "Block", attackId)
		return
	end

	-- Clean hit
	local damage = dealDamage(attacker, victim, attack.Damage * attacker.damageMultiplier)
	local stun = DefenseResolver.resolveStun(damage, {
		now = now,
		chainHits = victim.chainHits,
		lastHitTaken = victim.lastHitTaken,
		stunImmuneUntil = victim.stunImmuneUntil,
		poise = victim.poise,
		maxPoise = victim.maxPoise,
	})
	victim.chainHits = stun.chainHits
	victim.lastHitTaken = now
	victim.stunImmuneUntil = stun.stunImmuneUntil
	if stun.poise ~= nil then
		CombatState.SetPoise(victim, stun.poise)
	end

	if stun.stunned and CombatState.IsAlive(victim) then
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

	Net.VFX:FireAllClients(VFX.Hit, attacker.model, victim.model, attackId, damage, not stun.stunned)
	logHit(attacker, victim, attackId, "Hit", damage)
	self.HitResolved:Fire(attacker, victim, damage, "Hit", attackId)
	if stun.poiseBroken and CombatState.IsAlive(victim) then
		self.PoiseBroken:Fire(victim, attacker)
	end
end

-- Resolves one attack connecting with one victim. Hits on players wait out
-- their ping first (favour the defender); NPC victims resolve immediately.
function CombatService:ApplyHit(attacker: State, victim: State, attackId: string, attack: AttackData)
	if not CombatState.IsAlive(victim) or not canDamage(attacker, victim) then
		return
	end
	local hitTime = Time.now()
	local allowance = latencyAllowance(victim)
	if allowance > 0.01 then
		task.delay(allowance, self._resolveHit, self, attacker, victim, attackId, attack, hitTime)
	else
		self:_resolveHit(attacker, victim, attackId, attack, hitTime)
	end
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
	local windup = attack.Windup * state.windupScale
	CombatState.SetBusy(
		state,
		windup
			+ attack.Recovery * (state.recoveryScale or 1)
			+ (if attack.EndsCombo then CombatConfig.ComboEndLag else 0)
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

	-- Clients get the real windup so telegraphs and poses match the hit timing.
	Net.VFX:FireAllClients(VFX.Attack, state.model, attackId, windup)
	self.AttackStarted:Fire(state, attackId, windup, direction)

	task.delay(windup, function()
		if state.attackToken ~= token or not CombatState.IsAlive(state) then
			return -- interrupted (stunned, died) during windup
		end
		local origin = state.root.Position
		local cframe, size = Hitbox.MeleeBox(
			origin,
			direction,
			attack.HitboxOffset,
			attack.HitboxSize,
			CombatConfig.HitboxBehindReach
		)
		local models = Hitbox.QueryBox(cframe, size, { state.model })
		if #models == 0 and CombatConfig.Debug.LogHits and state.isPlayer then
			print(`[Combat] {state.model.Name} {attackId}: hitbox found no combatant`)
		end
		for _, model in models do
			local victim = CombatState.Get(model)
			if victim then
				self:ApplyHit(state, victim, attackId, attack)
			end
		end
	end)
end

-- Public entry point for players (via remote) and AI. Returns the attack used.
-- fromQueue: internal, marks a retry of a queued input (never re-queued).
function CombatService:RequestAttack(
	state: State,
	input: Types.AttackInput,
	aim: Vector3?,
	fromQueue: boolean?
): string?
	local ok, why = CombatState.CanAct(state)
	if not ok then
		-- Arrived a hair early (network jitter): hold it until the swing ends.
		if why == "busy" and not fromQueue and not state.queuedAttack then
			local remaining = state.busyUntil - Time.now()
			if remaining <= CombatConfig.Network.ServerInputGrace then
				local queued = { input = input, aim = aim }
				state.queuedAttack = queued
				task.delay(remaining + 0.005, function()
					if state.queuedAttack == queued then
						state.queuedAttack = nil
						self:RequestAttack(state, input, aim, true)
					end
				end)
				return nil
			end
		end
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

-- NPC entry point for a specific registered attack (boss moves, scripted swings).
-- Same legality checks as RequestAttack; never reachable from a client remote.
function CombatService:RequestNamedAttack(state: State, attackId: string, aim: Vector3?): boolean
	assert(not state.isPlayer, "RequestNamedAttack is NPC-only")
	local attack = AttackResolver.get(attackId)
	if not attack then
		warn(`[Combat] unknown attack {attackId}`)
		return false
	end
	if not CombatState.CanAct(state) or state.blocking or not CombatState.IsReady(state, attackId) then
		return false
	end
	self:ExecuteAttack(state, attackId, aim, 0)
	return true
end

export type ShapedOptions = {
	onImpact: ((shape: Telegraph.Shape, index: number) -> ())?, -- e.g. move the boss on a charge
	extraBusy: number?, -- added to the busy time (pauses between impacts)
}

-- Telegraphed area attack for NPCs. Every shape shows a ground marker for its
-- windup, then hits everything inside it through ApplyHit (so dodge i-frames,
-- block, perfect block and guard break all work exactly as for melee).
-- Cancelled like any attack: stagger / stun / death removes the markers.
-- Returns the total time until the last impact.
function CombatService:ExecuteShapedAttack(
	state: State,
	attackId: string,
	shapes: { Telegraph.Shape },
	options: ShapedOptions?
): number?
	local attack = AttackResolver.get(attackId)
	if not attack or #shapes == 0 then
		return nil
	end
	if not CombatState.CanAct(state) or state.blocking then
		return nil
	end
	local opts = options or {}
	local windup = attack.Windup * state.windupScale
	local lastImpact = 0
	for _, shape in shapes do
		lastImpact = math.max(lastImpact, (shape.delay or 0) + windup)
	end

	CombatState.SetBusy(
		state,
		lastImpact + attack.Recovery * (state.recoveryScale or 1) + (opts.extraBusy or 0)
	)
	CombatState.TagCombat(state)
	if attack.Cooldown then
		CombatState.SetCooldown(state, attackId, attack.Cooldown)
	end
	state.attackToken += 1
	local token = state.attackToken
	local function isLive()
		return state.attackToken == token and CombatState.IsAlive(state)
	end

	local first = shapes[1]
	local facing = ModelUtil.flat(
		if first.kind == "Lane" and first.direction
			then first.direction
			else first.position - state.root.Position
	)
	if facing ~= Vector3.zero then
		local position = state.root.Position
		state.root.CFrame = CFrame.lookAt(position, position + facing.Unit)
	end
	Net.VFX:FireAllClients(VFX.Attack, state.model, attackId, windup)
	self.AttackStarted:Fire(state, attackId, windup, facing)

	local now = Time.now()
	for index, shape in shapes do
		local delay = shape.delay or 0
		task.delay(delay, function()
			if not isLive() then
				return
			end
			Telegraph.Show(shape, windup, now + delay + windup, isLive, { state.model })
			task.wait(windup)
			if not isLive() then
				return
			end
			if opts.onImpact then
				opts.onImpact(shape, index)
			end
			local victims
			if shape.kind == "Circle" then
				victims = Hitbox.QueryRadius(shape.position, shape.radius or 1, { state.model })
			else
				local size = Vector3.new(shape.width or 1, 12, shape.length or 1)
				victims = Hitbox.QueryBox(Telegraph.LaneCFrame(shape), size, { state.model })
			end
			for _, model in victims do
				local victim = CombatState.Get(model)
				if victim then
					self:ApplyHit(state, victim, attackId, attack)
				end
			end
			local radius = shape.radius or (shape.width or 4)
			local centre = if shape.kind == "Circle"
				then shape.position
				else shape.position + (shape.direction or Vector3.zero) * (shape.length or 0)
			Net.VFX:FireAllClients(VFX.Shockwave, centre, radius, attackId)
		end)
	end
	return lastImpact
end

-- Cancels whatever this combatant is winding up (telegraphs vanish with it).
function CombatService:CancelAttack(state: State)
	state.attackToken += 1
	state.queuedAttack = nil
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
	state.queuedAttack = nil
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
