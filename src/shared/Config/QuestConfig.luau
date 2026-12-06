--[[
	QuestConfig
	Quest data. QuestService runs it on the server: stages advance in order
	from gameplay events, progress is saved in PlayerData.Quests[questId],
	and every reward is granted exactly once (see Quest/QuestLogic).

	Stage kinds (and the event that advances them):
	  Talk        interact with NPC NpcId                  (NPCService prompt)
	  Train       land AttackId on enemy type Target, Count times (CombatService.HitResolved)
	  Defeat      be credited with Count kills of EnemyType (RewardService.EnemyDefeated)
	  Discover    open the quest object Target             (ProximityPrompt on the object)
	  Enter       walk into the zone Target                (QuestService zone check)
	  DefeatBoss  be credited with defeating BossId        (RewardService.EnemyDefeated)

	Optional stage fields:
	  Waypoint  IslandLayout.QuestPoints id shown as the on-screen marker
	  Dialogue  lines the NPC speaks when a Talk stage completes
	  Reward    { Exp, Coins } paid when the stage completes
	  Done      toast shown when the stage completes
]]

local QuestConfig = {}

-- stylua: ignore start
QuestConfig.Quests = {
	FirstVoyage = {
		DisplayName = "The First Voyage",
		GiverNpc = "HarborMasterWren",
		AutoStart = true, -- every new player starts here
		Stages = {
			{
				Kind = "Talk", NpcId = "HarborMasterWren", Waypoint = "HarborMasterWren",
				Text = "Talk to Harbor Master Wren at the harbor",
				Dialogue = {
					"Another ship washed in on the morning tide... and you're the only one who walked off it.",
					"Name's Wren. I keep the harbor of Saltmere Isle, or what's left of it.",
					"The Iron Captain's crew took the west shore. They raid our boats and hold the old arena to the north.",
					"If you mean to stand against them, warm up that sword arm at the training ring first.",
				},
			},
			{
				Kind = "Train", Target = "TrainingDummy", AttackId = "M1_4", Count = 1, Waypoint = "TrainingRing",
				Text = "Finish a full 4-hit combo on a Training Dummy",
				Reward = { Exp = 60, Coins = 0 },
				Done = "Good form. Now the pirate camp to the west - their Veteran is waiting.",
			},
			{
				Kind = "Defeat", EnemyType = "Veteran", Count = 1, Waypoint = "PirateCamp",
				Text = "Defeat the pirate Veteran at the west camp",
				Done = "One down. Their Elite Bosun guards the forest edge to the east.",
			},
			{
				Kind = "Defeat", EnemyType = "Elite", Count = 1, Waypoint = "EliteGround",
				Text = "Defeat the Elite Bosun at the east forest edge",
				Done = "The Bosun is down. Rumour says they buried loot in the forest behind him.",
			},
			{
				Kind = "Discover", Target = "HiddenTreasure", Waypoint = "ForestEdge",
				Text = "Find the pirates' hidden treasure in the Whispering Forest",
				Reward = { Exp = 120, Coins = 150 },
				Done = "You found the Tidecaller's Shell. It hums with the sound of the sea.",
			},
			{
				Kind = "Enter", Target = "BossArena", Waypoint = "BossArena",
				Text = "Enter the Iron Captain's arena to the north",
			},
			{
				Kind = "DefeatBoss", BossId = "IronCaptain", Waypoint = "BossArena",
				Text = "Defeat the Iron Captain",
			},
			{
				Kind = "Talk", NpcId = "HarborMasterWren", Waypoint = "HarborMasterWren",
				Text = "Return to Harbor Master Wren",
				Dialogue = {
					"The Iron Captain... beaten? The tide is turning, sailor.",
					"That shell you found is singing. The sea has taken a liking to you.",
					"Keep it. Learn its voice. Saltmere owes you its harbor.",
				},
			},
		},
		Rewards = { Exp = 600, Coins = 500, UnlockPower = "Tidecaller" },
	},
}
-- stylua: ignore end

-- Minimum share of a boss's damage a player must deal to be credited.
-- (Applied by RewardService; DefeatBoss stages count only credited kills.)
QuestConfig.MinContributionShare = 0.05

-- Kinds whose stage keeps a counter (Count, default 1).
QuestConfig.CountedKinds = { Train = true, Defeat = true }

return QuestConfig
