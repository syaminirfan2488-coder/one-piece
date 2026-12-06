--[[
	AttackResolver
	Maps an attack input plus context to a concrete attack id. Shared so the
	client predicts exactly what the server will decide.

	Rules (in priority order):
	  1. Counter     - any attack input while a perfect-block counter is ready
	  2. AirSlam     - any attack input while airborne
	  3. DashStrike  - M1 within DashAttackWindow after a dodge (if off cooldown)
	  4. M1_1..M1_4  - the basic chain; M1_4 is the finisher
	  5. Launcher    - Heavy pressed while an M1 chain (hits 1-3) is live
	  6. Heavy       - standalone heavy
]]

local AttackRegistry = require(script.Parent.AttackRegistry)
local CombatConfig = require(script.Parent.Parent.Config.CombatConfig)
local Types = require(script.Parent.Parent.Types)

local AttackResolver = {}

-- Returns the chain index the next M1 would use.
function AttackResolver.nextComboIndex(lastIndex: number, lastTime: number, now: number): number
	if lastIndex <= 0 or lastIndex >= 4 or now - lastTime > CombatConfig.ComboResetTime then
		return 1
	end
	return lastIndex + 1
end

function AttackResolver.isChainLive(ctx: Types.ResolveContext): boolean
	return ctx.comboIndex >= 1
		and ctx.comboIndex <= 3
		and ctx.now - ctx.lastM1Time <= CombatConfig.ComboResetTime
end

-- Returns attackId (or nil if nothing can be used) and the new combo index
-- (0 means the chain is reset after this attack).
function AttackResolver.resolve(input: Types.AttackInput, ctx: Types.ResolveContext): (string?, number)
	if ctx.counterReady then
		return "Counter", 0
	end

	if ctx.airborne then
		if ctx.isReady("AirSlam") then
			return "AirSlam", 0
		end
		return nil, ctx.comboIndex
	end

	if input == "M1" then
		if ctx.now - ctx.lastDodgeTime <= CombatConfig.DashAttackWindow and ctx.isReady("DashStrike") then
			return "DashStrike", 0
		end
		local index = AttackResolver.nextComboIndex(ctx.comboIndex, ctx.lastM1Time, ctx.now)
		local attackId = "M1_" .. index
		local attack = CombatConfig.Attacks[attackId]
		return attackId, if attack.EndsCombo then 0 else index
	end

	if AttackResolver.isChainLive(ctx) then
		return "Launcher", 0
	end
	if ctx.isReady("Heavy") then
		return "Heavy", 0
	end
	return nil, ctx.comboIndex
end

-- Any attack in the game (player, enemy, boss): see AttackRegistry.
function AttackResolver.get(attackId: string): Types.AttackData?
	return AttackRegistry.get(attackId)
end

return AttackResolver
