--[[
	QuestConfig
	Data for quests (implemented in Step 10 by QuestService). Stages run in
	order; the server advances them from gameplay events and grants rewards
	exactly once. Progress is stored in PlayerData.Quests[questId].

	Stage kinds:
	  Talk        interact with NpcId
	  Defeat      defeat Count enemies of EnemyType (credited by damage share)
	  Discover    touch/interact with the tagged location Target
	  Enter       enter the tagged zone Target
	  DefeatBoss  take part in defeating BossId
]]

local QuestConfig = {}

-- stylua: ignore start
QuestConfig.Quests = {
	FirstVoyage = {
		DisplayName = "The First Voyage",
		GiverNpc = "HarborMasterWren",
		Stages = {
			{ Kind = "Talk", NpcId = "HarborMasterWren", Text = "Talk to Harbor Master Wren" },
			{ Kind = "Defeat", EnemyType = "Deckhand", Count = 5, Text = "Defeat pirate Deckhands" },
			{ Kind = "Discover", Target = "HiddenTreasure", Text = "Find the hidden treasure" },
			{ Kind = "Enter", Target = "BossArena", Text = "Enter the wreck of the flagship" },
			{ Kind = "DefeatBoss", BossId = "IronCaptain", Text = "Defeat the Iron Captain" },
			{ Kind = "Talk", NpcId = "HarborMasterWren", Text = "Return to Harbor Master Wren" },
		},
		Rewards = { Exp = 600, Coins = 500, UnlockPower = "Tidecaller" },
	},
}
-- stylua: ignore end

-- Minimum share of a boss's damage a player must deal to be credited.
QuestConfig.MinContributionShare = 0.05

return QuestConfig
