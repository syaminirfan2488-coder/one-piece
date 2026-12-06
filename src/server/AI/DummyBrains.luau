--[[
	DummyBrains
	Training-ring brains (moved from the Stage 2 EnemyService unchanged in
	behaviour):
	  Passive  - stands still: combos, launchers, damage numbers
	  Guard    - always blocks: chip damage, guard break, Heavy
	  Sparring - throws a 3-hit M1 chain every 2.2s: block / perfect block /
	             counter / dodge practice
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Time = require(ReplicatedStorage.Shared.Utilities.Time)

local CombatState = require(script.Parent.Parent.Combat.CombatState)
local CombatService = require(script.Parent.Parent.Services.CombatService)
local AIUtil = require(script.Parent.AIUtil)

local DummyBrains = {}

DummyBrains.Passive = {
	OnSpawn = function(enemy)
		enemy.state.humanoid.AutoRotate = false
	end,
	Tick = function() end,
}

DummyBrains.Guard = {
	OnSpawn = function(enemy)
		enemy.state.humanoid.AutoRotate = false
	end,
	Tick = function(enemy)
		local state = enemy.state
		local target = AIUtil.nearestPlayer(state.root.Position, 30)
		if target then
			AIUtil.face(state, target.root.Position)
		end
		-- Re-raise guard whenever free (after a guard break stun ends).
		if not state.blocking and CombatState.CanAct(state) then
			CombatService:SetBlock(state, true)
		end
	end,
}

DummyBrains.Sparring = {
	OnSpawn = function(enemy)
		enemy.state.humanoid.AutoRotate = false
	end,
	Tick = function(enemy)
		local state, memory = enemy.state, enemy.memory
		local now = Time.now()
		local target = AIUtil.nearestPlayer(state.root.Position, 11)
		if not target then
			memory.chain = 0
			return
		end
		AIUtil.face(state, target.root.Position)

		-- Pattern: pause 2.2s, then a 3-hit chain (telegraphed by the pause).
		memory.nextChainAt = memory.nextChainAt or now + 2.2
		memory.chain = memory.chain or 0
		if memory.chain == 0 and now >= memory.nextChainAt then
			memory.chain = 3
		end
		if memory.chain > 0 and CombatState.CanAct(state) then
			local direction = AIUtil.directionTo(state.root.Position, target.root.Position)
			if CombatService:RequestAttack(state, "M1", direction) then
				memory.chain -= 1
				if memory.chain == 0 then
					memory.nextChainAt = now + 2.2
				end
			end
		end
	end,
}

return DummyBrains
