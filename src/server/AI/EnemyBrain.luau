--[[
	EnemyBrain ("Melee")
	Generic pirate AI, configured entirely by EnemyConfig.Archetypes[x].AI.

	Modes (the decisions themselves live in the pure, tested MeleeLogic):
	  Idle     stand or patrol around home (PatrolRadius); look for a visible
	           player inside DetectRange (line of sight required)
	  Engage   has a target. Each tick MeleeLogic.decideEngage picks one of
	           Chase / Attack / Recover / Reassess / Wait / Dodge / Blocking /
	           Stunned (shown in the model's AIState attribute)
	  Return   target dead, past the leash, or out of sight and range for
	           MeleeLogic.LoseSightTime: walk home, heal, forget damage.
	           A visible player inside the leash is re-acquired on the way.

	Reactions (from EnemyService):
	  OnThreat  a player started a swing nearby -> maybe block, or time a
	            perfect block (ReactiveBlockChance) on the real windup
	  OnDamaged always targets whoever hit it (if it has no live target);
	            counts clean hits; DodgeAfterHits -> back-step when free

	Every action goes through CombatService (RequestAttack / SetBlock /
	RequestDodge) so enemies follow exactly the player rules: they can be
	stunned out of windups, perfect-blocked, guard broken, etc.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatConfig = require(ReplicatedStorage.Shared.Config.CombatConfig)
local EnemyConfig = require(ReplicatedStorage.Shared.Config.EnemyConfig)
local Time = require(ReplicatedStorage.Shared.Utilities.Time)

local CombatState = require(script.Parent.Parent.Combat.CombatState)
local CombatService = require(script.Parent.Parent.Services.CombatService)
local AIUtil = require(script.Parent.AIUtil)
local MeleeLogic = require(script.Parent.MeleeLogic)

local EnemyBrain = {}

local HIT_MEMORY = 2 -- seconds DodgeAfterHits counts over

local random = Random.new()

local function randomBetween(range: { number }): number
	return random:NextNumber(range[1], range[2])
end

local function debugLog(enemy, message: string)
	if EnemyConfig.Debug.LogAI then
		print(`[AI] {enemy.model.Name}: {message}`)
	end
end

-- mode: Idle | Engage | Return (what the brain is doing overall).
-- action: the MeleeLogic action inside Engage (Chase, Attack, Recover, ...).
-- The attribute AIState shows the action (or the mode) in Studio's Properties.
local function setState(enemy, mode: string, action: string?)
	local memory = enemy.memory
	if memory.mode ~= mode then
		if memory.mode == "Engage" and memory.target then
			AIUtil.disengage(enemy.model, memory.target.model)
		end
		memory.mode = mode
		memory.pattern = nil
		debugLog(enemy, `mode {mode}`)
	end
	local label = action or mode
	if memory.label ~= label then
		memory.label = label
		enemy.model:SetAttribute("AIState", label)
	end
end

local function dropTarget(enemy)
	AIUtil.disengage(enemy.model)
	enemy.memory.target = nil
end

local function distanceFromHome(enemy, position: Vector3): number
	return AIUtil.flatDistance(position, enemy.home.Position)
end

-- Takes `candidate` as the current target (detection, or being attacked).
local function acquire(enemy, candidate, reason: string)
	local memory = enemy.memory
	if memory.target == candidate then
		memory.lastSeenAt = Time.now()
		return
	end
	if memory.target then
		AIUtil.disengage(enemy.model, memory.target.model)
	end
	memory.target = candidate
	memory.lastSeenAt = Time.now()
	memory.pattern = nil
	debugLog(enemy, `target {candidate.model.Name} ({reason})`)
end

local function findTarget(enemy)
	local ai = enemy.config.AI
	local position = enemy.state.root.Position
	return AIUtil.nearestPlayer(position, ai.DetectRange + 1, function(candidate)
		local candidatePosition = candidate.root.Position
		return MeleeLogic.canAcquire(
			AIUtil.flatDistance(position, candidatePosition),
			distanceFromHome(enemy, candidatePosition),
			AIUtil.hasLineOfSight(enemy.state, candidate),
			ai
		)
	end)
end

local function tickIdle(enemy)
	local state, memory, ai = enemy.state, enemy.memory, enemy.config.AI
	if ai.PatrolRadius <= 0 then
		-- Guards stand still at home, facing their spawn direction.
		if distanceFromHome(enemy, state.root.Position) > MeleeLogic.ReturnDoneDistance then
			AIUtil.moveTo(state, enemy.home.Position, ai.PatrolSpeed)
		else
			AIUtil.stop(state)
		end
		return
	end
	local now = Time.now()
	if not memory.patrolPoint or now >= (memory.nextPatrolAt or 0) then
		local angle = random:NextNumber(0, math.pi * 2)
		local distance = random:NextNumber(0, ai.PatrolRadius)
		memory.patrolPoint = enemy.home.Position + Vector3.new(math.cos(angle), 0, math.sin(angle)) * distance
		memory.nextPatrolAt = now + random:NextNumber(3, 6)
	end
	AIUtil.moveTo(state, memory.patrolPoint, ai.PatrolSpeed)
end

local function tickReturn(enemy)
	local state = enemy.state
	local home = enemy.home.Position
	if MeleeLogic.isHome(distanceFromHome(enemy, state.root.Position)) then
		-- Reset: full heal, forget who hurt it (no reward farming via leash).
		state.humanoid.Health = state.humanoid.MaxHealth
		table.clear(state.damageBy)
		if state.maxPoise then
			CombatState.SetPoise(state, state.maxPoise)
		end
		AIUtil.stop(state)
		setState(enemy, "Idle")
		return
	end
	AIUtil.moveTo(state, home, enemy.config.AI.ChaseSpeed)
end

local function tickEngage(enemy, target)
	local state, memory, ai = enemy.state, enemy.memory, enemy.config.AI
	local now = Time.now()
	local position, targetPosition = state.root.Position, target.root.Position
	local distance = AIUtil.flatDistance(position, targetPosition)
	local canAct, why = CombatState.CanAct(state)

	local action = MeleeLogic.decideEngage({
		now = now,
		distance = distance,
		hasSlot = AIUtil.engage(enemy.model, target.model, ai.MaxAttackers),
		canAct = canAct,
		stunned = why == "stunned" or why == "knocked down",
		blocking = state.blocking,
		patternActive = memory.pattern ~= nil,
		pendingDodge = memory.pendingDodge == true,
		nextPatternAt = memory.nextPatternAt or 0,
	}, ai)
	setState(enemy, "Engage", action)

	if action == "Stunned" or action == "Blocking" or action == "Recover" then
		AIUtil.stop(state) -- stand still: stunned, guarding, or the punish window after a swing
	elseif action == "Wait" then
		-- Another enemy has this player: hold a ring around them, facing them.
		local away = AIUtil.directionTo(targetPosition, position)
		local side = Vector3.new(-away.Z, 0, away.X) * (if enemy.model:GetAttribute("Side") then 1 else -1)
		AIUtil.moveTo(state, targetPosition + away * (ai.AttackRange + 6) + side * 3, ai.PatrolSpeed + 2)
		AIUtil.face(state, targetPosition)
	elseif action == "Chase" then
		memory.pattern = nil
		AIUtil.moveTo(state, targetPosition, ai.ChaseSpeed)
	elseif action == "Dodge" then
		memory.pendingDodge = false
		AIUtil.face(state, targetPosition)
		CombatService:RequestDodge(state, AIUtil.directionTo(targetPosition, position))
		memory.nextPatternAt = now + randomBetween(ai.PatternPause) * 0.5
	elseif action == "Reassess" then
		AIUtil.stop(state)
		AIUtil.face(state, targetPosition)
	elseif action == "Attack" then
		AIUtil.stop(state)
		AIUtil.face(state, targetPosition)
		if not memory.pattern then
			memory.pattern = ai.Patterns[random:NextInteger(1, #ai.Patterns)]
			memory.step = 1
		end
		local input = memory.pattern[memory.step]
		if CombatService:RequestAttack(state, input, AIUtil.directionTo(position, targetPosition)) then
			memory.step += 1
			if memory.step > #memory.pattern then
				memory.pattern = nil
				memory.nextPatternAt = now + randomBetween(ai.PatternPause)
			end
		else
			memory.pattern = nil -- cooldown or rejected: pick again after a short pause
			memory.nextPatternAt = now + 0.4
		end
	end
end

function EnemyBrain.OnSpawn(enemy)
	enemy.state.humanoid.AutoRotate = true
	enemy.model:SetAttribute("Side", random:NextNumber() < 0.5)
	enemy.memory.hits = {}
	setState(enemy, "Idle")
end

function EnemyBrain.Tick(enemy)
	local state, memory, ai = enemy.state, enemy.memory, enemy.config.AI
	local now = Time.now()

	local _, why = CombatState.CanAct(state)
	if why == "stunned" or why == "knocked down" then
		AIUtil.stop(state) -- no movement while stunned, staggered or knocked down
		setState(enemy, memory.mode or "Idle", "Stunned")
		return
	end

	-- Re-check the current target: lost, dead or past the leash -> go home.
	local target = memory.target
	if target then
		local visible = CombatState.IsAlive(target) and AIUtil.hasLineOfSight(state, target)
		if visible then
			memory.lastSeenAt = now
		end
		local drop, reason = MeleeLogic.shouldDropTarget({
			now = now,
			alive = CombatState.IsAlive(target),
			distance = AIUtil.flatDistance(state.root.Position, target.root.Position),
			targetFromHome = distanceFromHome(enemy, target.root.Position),
			visible = visible,
			lastSeenAt = memory.lastSeenAt or now,
		}, ai)
		if drop then
			debugLog(enemy, `dropped target ({reason})`)
			dropTarget(enemy)
			target = nil
			setState(enemy, "Return")
		end
	end

	-- Look for a (new) target: idle, or on the way home but still inside the leash.
	if not target then
		local candidate = findTarget(enemy)
		if candidate then
			acquire(enemy, candidate, "detected")
			target = candidate
		end
	end

	if target then
		tickEngage(enemy, target)
	elseif memory.mode == "Return" then
		tickReturn(enemy)
	else
		setState(enemy, "Idle")
		tickIdle(enemy)
	end
end

function EnemyBrain.OnThreat(enemy, attacker, _attackId: string, windup: number)
	local state, ai = enemy.state, enemy.config.AI
	-- A player swinging at an idle enemy right next to it is noticed at once.
	if not enemy.memory.target and AIUtil.hasLineOfSight(state, attacker) then
		acquire(enemy, attacker, "threatened")
	end
	if enemy.memory.target ~= attacker or not CombatState.CanAct(state) then
		return
	end
	local roll = random:NextNumber()
	if roll < ai.ReactiveBlockChance then
		-- Raise guard just inside the perfect-block window before the hit lands.
		local lead = math.min(CombatConfig.Block.PerfectWindow * 0.5, windup)
		task.wait(math.max(0, windup - lead))
		if CombatService:SetBlock(state, true) then
			task.wait(lead + 0.25)
			CombatService:SetBlock(state, false)
		end
	elseif roll < ai.ReactiveBlockChance + ai.BlockChance then
		if CombatService:SetBlock(state, true) then
			task.wait(windup + 0.35)
			CombatService:SetBlock(state, false)
		end
	end
end

function EnemyBrain.OnDamaged(enemy, attacker, result: string)
	local ai, memory = enemy.config.AI, enemy.memory
	-- Always fight back against whoever hits it (even from behind a wall),
	-- unless it is already busy with another player who is still alive.
	if attacker.isPlayer and (not memory.target or not CombatState.IsAlive(memory.target)) then
		acquire(enemy, attacker, "attacked")
	elseif memory.target == attacker then
		memory.lastSeenAt = Time.now()
	end
	if result ~= "Hit" or ai.DodgeAfterHits <= 0 then
		return
	end
	local now = Time.now()
	local hits = memory.hits
	table.insert(hits, now)
	while hits[1] and now - hits[1] > HIT_MEMORY do
		table.remove(hits, 1)
	end
	if #hits >= ai.DodgeAfterHits then
		table.clear(hits)
		memory.pendingDodge = true
	end
end

function EnemyBrain.OnDespawn(enemy)
	AIUtil.disengage(enemy.model)
end

return EnemyBrain
