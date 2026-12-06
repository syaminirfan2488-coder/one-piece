--[[
	RewardCalculator
	Pure reward rules (unit-tested in tests/RewardCalculator.spec.luau).

	Who is paid for a defeated enemy:
	  * only players (attribution keys that are Players / pass isPlayer),
	  * still in the server (isPresent),
	  * who dealt at least minShare of all player damage to it.
	Every eligible player receives the full reward (co-op is never punished,
	leeching with one hit is).
]]

local RewardCalculator = {}

export type Reward = { Exp: number, Coins: number }

function RewardCalculator.eligible(
	damageBy: { [any]: number },
	minShare: number,
	isPlayer: (key: any) -> boolean,
	isPresent: (key: any) -> boolean
): { any }
	local total = 0
	for key, amount in damageBy do
		if isPlayer(key) and type(amount) == "number" and amount > 0 then
			total += amount
		end
	end
	local result = {}
	if total <= 0 then
		return result
	end
	for key, amount in damageBy do
		if isPlayer(key) and type(amount) == "number" and amount > 0 and isPresent(key) then
			if amount / total >= minShare then
				table.insert(result, key)
			end
		end
	end
	return result
end

-- Base reward plus a one-time bonus when this is the player's first clear.
function RewardCalculator.total(base: Reward, bonus: Reward?, firstClear: boolean): Reward
	local exp, coins = base.Exp, base.Coins
	if firstClear and bonus then
		exp += bonus.Exp
		coins += bonus.Coins
	end
	return { Exp = math.max(0, math.floor(exp)), Coins = math.max(0, math.floor(coins)) }
end

return RewardCalculator
