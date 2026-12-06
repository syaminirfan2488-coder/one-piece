--[[
	EnemyBrain ("Melee")
	Generic pirate AI, configured entirely by EnemyConfig.Archetypes[x].AI.

	States
	  Idle     stand or patrol around home (PatrolRadius)
	  Chase    run at the target while it is inside the leash
	  Engage   in range: run attack patterns, pause, re-position
	  Wait     in range but the player already has MaxAttackers on them:
	           circle at a distance until a slot frees up
	  Return   target lost or leash broken: walk home, heal, forget damage

	Reactions (from EnemyService):
	  OnThreat  a player started a swing nearby -> maybe block, or time a
	            perfect block (ReactiveBlockChance) on the real windup
	  OnDamaged count clean hits; DodgeAfterHits -> back-step when free

	Every action goes through CombatService (RequestAttack / SetBlock /
	RequestDodge) so enemies follow exactly the player rules: they can be
	stunned out of windups, perfect-blocked, guard broken, etc.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatConfig = require(ReplicatedStorage.Shared.Config.CombatConfig)
local Time = require(ReplicatedStorage.Shared.Utilities.Time)

local CombatState = require(script.Parent.Parent.Combat.CombatState)
local CombatService = require(script.Parent.Parent.Services.CombatService)
local AIUtil = require(script.Parent.AIUtil)

local EnemyBrain = {}

local HIT_MEMORY = 2 -- seconds DodgeAfterHits counts over
local RETURN_DONE = 3 -- studs from home that count as "home"

local random = Random.new()

local function randomBetween(range: { number }): number
	return random:NextNumber(range[1], range[2])
end

local function setState(enemy, name: string)
	local memory = enemy.memory
	if memory.mode == name then
		return
	end
	if memory.mode == "Engage" and memory.target then
		AIUtil.disengage(enemy.model, memory.target.model)
	end
	memory.mode = name
	memory.pattern = nil
	enemy.model:SetAttribute("AIState", name) -- visible in Studio's Properties for debugging
end

local function dropTarget(enemy)
	AIUtil.disengage(enemy.model)
	enemy.memory.target = nil
end

local function withinLeash(enemy, position: Vector3): boolean
	return AIUtil.flatDistance(position, enemy.home.Position) <= enemy.config.AI.LeashRange
end

local function findTarget(enemy)
	local ai = enemy.config.AI
	return AIUtil.nearestPlayer(enemy.state.root.Position, ai.DetectRange, function(candidate)
		return withinLeash(enemy, candidate.root.Position) and AIUtil.hasLineOfSight(enemy.state, candidate)
	end)
end

local function tickIdle(enemy)
	local state, memory, ai = enemy.state, enemy.memory, enemy.config.AI
	if ai.PatrolRadius <= 0 then
		AIUtil.stop(state)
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
	AIUtil.moveTo(state, home, enemy.config.AI.ChaseSpeed)
	if AIUtil.flatDistance(state.root.Position, home) <= RETURN_DONE then
		-- Reset: full heal, forget who hurt it (no reward farming via leash).
		state.humanoid.Health = state.humanoid.MaxHealth
		table.clear(state.damageBy)
		if state.maxPoise then
			CombatState.SetPoise(state, state.maxPoise)
		end
		setState(enemy, "Idle")
	end
end

local function tickEngage(enemy, target)
	local state, memory, ai = enemy.state, enemy.memory, enemy.config.AI
	local now = Time.now()
	local position, targetPosition = state.root.Position, target.root.Position
	local distance = AIUtil.flatDistance(position, targetPosition)

	if not AIUtil.engage(enemy.model, target.model, ai.MaxAttackers) then
		-- Wait for a slot: hold a ring around the player, facing them.
		local away = AIUtil.directionTo(targetPosition, position)
		local side = Vector3.new(-away.Z, 0, away.X) * (if enemy.model:GetAttribute("Side") then 1 else -1)
		AIUtil.moveTo(state, targetPosition + away * (ai.AttackRange + 6) + side * 3, ai.PatrolSpeed + 2)
		AIUtil.face(state, targetPosition)
		enemy.model:SetAttribute("AIState", "Wait")
		return
	end
	enemy.model:SetAttribute("AIState", "Engage")

	if distance > ai.AttackRange and not memory.pattern then
		AIUtil.moveTo(state, targetPosition, ai.ChaseSpeed)
		return
	end
	AIUtil.stop(state)
	if not CombatState.CanAct(state) or state.blocking then
		return
	end
	AIUtil.face(state, targetPosition)

	-- Back-step after taking several hits (Duelist).
	if memory.pendingDodge then
		memory.pendingDodge = false
		CombatService:RequestDodge(state, AIUtil.directionTo(targetPosition, position))
		memory.nextPatternAt = now + randomBetween(ai.PatternPause) * 0.5
		return
	end

	if not memory.pattern then
		if now < (memory.nextPatternAt or 0) then
			return
		end
		memory.pattern = ai.Patterns[random:NextInteger(1, #ai.Patterns)]
		memory.step = 1
	end
	local input = memory.pattern[memory.step]
	if distance > ai.AttackRange + 2 then
		memory.pattern = nil -- target slipped away mid-pattern: chase again
		return
	end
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

function EnemyBrain.OnSpawn(enemy)
	enemy.state.humanoid.AutoRotate = true
	enemy.model:SetAttribute("Side", random:NextNumber() < 0.5)
	enemy.memory.hits = {}
	setState(enemy, "Idle")
end

function EnemyBrain.Tick(enemy)
	local state, memory = enemy.state, enemy.memory
	local _, why = CombatState.CanAct(state)
	if why == "stunned" or why == "knocked down" then
		AIUtil.stop(state) -- no movement while stunned, staggered or knocked down
		return
	end

	local target = memory.target
	if target and (not CombatState.IsAlive(target) or not withinLeash(enemy, target.root.Position)) then
		dropTarget(enemy)
		target = nil
		setState(enemy, "Return")
	end
	if memory.mode == "Return" and not withinLeash(enemy, state.root.Position) then
		tickReturn(enemy)
		return
	end
	if not target then
		target = findTarget(enemy)
		memory.target = target
	end

	if target then
		setState(enemy, "Engage")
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

function EnemyBrain.OnDamaged(enemy, _attacker, result: string)
	local ai, memory = enemy.config.AI, enemy.memory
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
