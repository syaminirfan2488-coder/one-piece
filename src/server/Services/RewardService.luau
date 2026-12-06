--[[
	RewardService
	The only place that pays players for defeating enemies. Server-side
	validation (nothing here can be triggered by a client):

	  * paid at most once per enemy instance (weak-keyed ledger),
	  * only to players who dealt >= MinContributionShare of all player
	    damage (CombatService attribution in state.damageBy),
	  * only to players still in the server with loaded data,
	  * enemies that leash home heal and clear their attribution, so damage
	    from before a reset never counts,
	  * boss rewards (BossService) additionally require the player to have
	    been an arena participant, and add a first-clear bonus once.

	Normal enemies: RewardService listens to EnemyService.Died itself.
	Bosses: BossService calls Grant() with its participant filter.

	Signals:
	  EnemyDefeated(player, archetypeName)   for QuestService (Step 10)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local EnemyConfig = require(ReplicatedStorage.Shared.Config.EnemyConfig)
local PlayerConfig = require(ReplicatedStorage.Shared.Config.PlayerConfig)
local Net = require(ReplicatedStorage.Shared.Utilities.Net)
local Signal = require(ReplicatedStorage.Shared.Utilities.Signal)

local RewardCalculator = require(script.Parent.Parent.Utilities.RewardCalculator)
local CharacterService = require(script.Parent.CharacterService)
local EnemyService = require(script.Parent.EnemyService)
local PlayerDataService = require(script.Parent.PlayerDataService)

local RewardService = {}
RewardService.EnemyDefeated = Signal.new()

export type GrantOptions = {
	kind: "Enemy" | "Boss",
	base: RewardCalculator.Reward,
	firstClearBonus: RewardCalculator.Reward?,
	minShare: number,
	filter: ((Player) -> boolean)?, -- extra eligibility (boss: was a participant)
	heal: number?, -- share of max health restored for each paid player
}

local paid: { [Model]: boolean } = setmetatable({}, { __mode = "k" }) :: any

local function isPlayer(key: any): boolean
	return typeof(key) == "Instance" and key:IsA("Player")
end

local function isPresent(key: any): boolean
	return key.Parent == Players
end

-- Pays every eligible contributor of a dead enemy. Returns the players paid.
function RewardService:Grant(enemy: EnemyService.Enemy, options: GrantOptions): { Player }
	if paid[enemy.model] then
		return {}
	end
	paid[enemy.model] = true

	local eligible = RewardCalculator.eligible(enemy.state.damageBy, options.minShare, isPlayer, isPresent)
	local result = {}
	for _, player: Player in eligible do
		if (options.filter and not options.filter(player)) or not PlayerDataService:IsLoaded(player) then
			continue
		end
		local data = PlayerDataService:Get(player)
		local firstClear = options.kind == "Boss" and data ~= nil and data.Stats.BossesDefeated == 0
		local reward = RewardCalculator.total(options.base, options.firstClearBonus, firstClear)

		PlayerDataService:Update(player, function(profile)
			if options.kind == "Boss" then
				profile.Stats.BossesDefeated += 1
			else
				profile.Stats.EnemiesDefeated += 1
			end
		end)
		-- Heal first: a level-up from AddExp then tops the player up fully.
		if options.heal and options.heal > 0 then
			CharacterService:Heal(player, options.heal)
		end
		PlayerDataService:AddExp(player, reward.Exp)
		PlayerDataService:AddCoins(player, reward.Coins)

		Net.UI:FireClient(player, Net.UIEvents.Reward, {
			kind = options.kind,
			name = enemy.config.Rig.Name,
			exp = reward.Exp,
			coins = reward.Coins,
			firstClear = firstClear,
		})
		self.EnemyDefeated:Fire(player, enemy.archetype)
		table.insert(result, player)
	end
	return result
end

function RewardService:Init()
	EnemyService.Died:Connect(function(enemy)
		local config = enemy.config
		if config.Boss or not config.Rewards then
			return -- bosses are paid by BossService; dummies pay nothing
		end
		self:Grant(enemy, {
			kind = "Enemy",
			base = config.Rewards,
			minShare = EnemyConfig.MinContributionShare,
			heal = if config.HealOnKill then PlayerConfig.Healing.OnKill else nil,
		})
	end)
end

return RewardService
