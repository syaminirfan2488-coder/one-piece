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
-- No quests: the "First Voyage" tutorial (Harbor Master Wren, training,
-- step-by-step objectives) was removed so players can explore and fight the
-- Veteran (west), the Elite (east) and the Iron Captain (north) right away.
-- QuestService / QuestController stay in the game and simply have nothing to
-- run; add a quest here (see QuestLogic for the stage kinds) to use them again.
QuestConfig.Quests = {}
-- stylua: ignore end

-- Minimum share of a boss's damage a player must deal to be credited.
-- (Applied by RewardService; DefeatBoss stages count only credited kills.)
QuestConfig.MinContributionShare = 0.05

-- Kinds whose stage keeps a counter (Count, default 1).
QuestConfig.CountedKinds = { Train = true, Defeat = true }

return QuestConfig
