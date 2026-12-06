--[[
	BossLogic
	Pure decision functions for the Iron Captain (no Roblox instances), so
	they run in the unit tests:
	  phaseFor(healthRatio)                      -> phase index
	  choosePattern(phaseIndex, distance, now, cooldowns, rng) -> pattern name?
	  effectiveWindup(attackId, phaseIndex)      -> seconds (fairness checks)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BossConfig = require(ReplicatedStorage.Shared.Config.BossConfig)

local BossLogic = {}

function BossLogic.phaseFor(healthRatio: number): number
	for index, phase in BossConfig.Phases do
		if healthRatio > phase.HealthAbove then
			return index
		end
	end
	return #BossConfig.Phases
end

-- Phases never go backwards (healing between phases does not undo one).
function BossLogic.nextPhase(current: number, healthRatio: number): number
	return math.max(current, BossLogic.phaseFor(healthRatio))
end

-- Weighted pick among patterns allowed in this phase, in range and off cooldown.
-- rng(total) must return a number in [0, total).
function BossLogic.choosePattern(
	phaseIndex: number,
	distance: number,
	now: number,
	readyAt: { [string]: number },
	rng: (total: number) -> number
): string?
	local phase = BossConfig.Phases[phaseIndex]
	local candidates, total = {}, 0
	for _, name in phase.Patterns do
		local pattern = BossConfig.Patterns[name]
		if
			pattern
			and distance >= pattern.MinRange
			and distance <= pattern.MaxRange
			and now >= (readyAt[name] or 0)
		then
			table.insert(candidates, name)
			total += pattern.Weight
		end
	end
	if #candidates == 0 then
		return nil
	end
	local roll = rng(total)
	for _, name in candidates do
		roll -= BossConfig.Patterns[name].Weight
		if roll < 0 then
			return name
		end
	end
	return candidates[#candidates]
end

function BossLogic.effectiveWindup(attackId: string, phaseIndex: number): number
	return BossConfig.Attacks[attackId].Windup * BossConfig.Phases[phaseIndex].WindupScale
end

return BossLogic
