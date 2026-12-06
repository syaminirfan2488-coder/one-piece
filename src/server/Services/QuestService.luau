--[[
	QuestService
	Runs quests from Shared/Config/QuestConfig with the pure rules in
	Shared/Quest/QuestLogic. Everything is decided on the server from
	gameplay events that are themselves server-validated:

	  Talk      NPCService.Interacted (prompt + server distance check)
	  Train     CombatService.HitResolved ("Hit" with the stage's AttackId on its Target)
	  Defeat    RewardService.EnemyDefeated (already filtered by contribution share)
	  DefeatBoss RewardService.EnemyDefeated for the boss (participant + share)
	  Discover  ProximityPrompt on the quest object (server distance check)
	  Enter     server-side zone check every 0.5 s

	Exactly-once rewards: the stage advances inside a single
	PlayerDataService:Update mutation; stage and quest rewards are paid
	only when that mutation reports "advanced". Repeating an event (or a
	client spamming prompts) can never advance a stage twice.

	The client gets a QuestView on every change (Net.QuestEvents.Update):
	tracker text, stage n/N and a waypoint position.

	Signals: StageCompleted(player, questId, stageIndex), QuestCompleted(player, questId)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ModelUtil = require(ReplicatedStorage.Shared.Utilities.ModelUtil)
local Net = require(ReplicatedStorage.Shared.Utilities.Net)
local NPCConfig = require(ReplicatedStorage.Shared.Config.NPCConfig)
local QuestConfig = require(ReplicatedStorage.Shared.Config.QuestConfig)
local QuestLogic = require(ReplicatedStorage.Shared.Quest.QuestLogic)
local Signal = require(ReplicatedStorage.Shared.Utilities.Signal)

local Validate = require(script.Parent.Parent.Utilities.Validate)
local AntiExploitService = require(script.Parent.AntiExploitService)
local CombatService = require(script.Parent.CombatService)
local MapService = require(script.Parent.MapService)
local NPCService = require(script.Parent.NPCService)
local PlayerDataService = require(script.Parent.PlayerDataService)
local RewardService = require(script.Parent.RewardService)

local QuestService = {}
QuestService.StageCompleted = Signal.new()
QuestService.QuestCompleted = Signal.new()

local ZONE_TICK = 0.5
local PROMPT_SLACK = 4

export type QuestView = {
	id: string,
	title: string,
	stage: number,
	stageCount: number,
	text: string,
	completed: boolean,
	waypoint: Vector3?,
}

-- Data helpers ---------------------------------------------------------------

-- Returns the (sanitized) entry for a quest, creating it for AutoStart quests.
-- Only call inside a PlayerDataService:Update mutator when it may write.
local function ensureEntry(data: any, questId: string, quest: any): QuestLogic.Entry?
	local existing = data.Quests[questId]
	if existing == nil then
		if not quest.AutoStart then
			return nil
		end
		existing = QuestLogic.newEntry()
		data.Quests[questId] = existing
	end
	data.Quests[questId] = QuestLogic.sanitize(quest, existing)
	return data.Quests[questId]
end

local function viewFor(questId: string, quest: any, entry: QuestLogic.Entry): QuestView
	local stage = QuestLogic.currentStage(quest, entry)
	local waypoint = nil
	if stage and stage.Waypoint then
		waypoint = MapService:GetPoint("Quest:" .. stage.Waypoint)
	end
	return {
		id = questId,
		title = quest.DisplayName,
		stage = if entry.Completed then #quest.Stages else entry.Stage,
		stageCount = #quest.Stages,
		text = QuestLogic.describe(quest, entry),
		completed = entry.Completed,
		waypoint = waypoint,
	}
end

function QuestService:Sync(player: Player)
	local views = {}
	PlayerDataService:Update(player, function(data)
		for questId, quest in QuestConfig.Quests do
			local entry = ensureEntry(data, questId, quest)
			if entry then
				table.insert(views, viewFor(questId, quest, entry))
			end
		end
	end)
	for _, view in views do
		Net.Quest:FireClient(player, Net.QuestEvents.Update, view)
	end
end

-- Cheap read-only check so frequent events (every sword hit) never write data.
local function anyStageMatches(player: Player, event: QuestLogic.Event): boolean
	local data = PlayerDataService:Get(player)
	if not data then
		return false
	end
	for questId, quest in QuestConfig.Quests do
		local entry = data.Quests[questId]
		if entry == nil and quest.AutoStart then
			entry = QuestLogic.newEntry()
		end
		if type(entry) == "table" and type(entry.Stage) == "number" and not entry.Completed then
			local stage = quest.Stages[entry.Stage]
			if stage and QuestLogic.matches(stage, event) then
				return true
			end
		end
	end
	return false
end

local function grantQuestRewards(player: Player, questId: string, quest: any)
	local rewards = quest.Rewards
	PlayerDataService:AddExp(player, rewards.Exp)
	PlayerDataService:AddCoins(player, rewards.Coins)
	if rewards.UnlockPower then
		PlayerDataService:Update(player, function(data)
			data.UnlockedAbilities[rewards.UnlockPower] = true
		end)
	end
	Net.Quest:FireClient(player, Net.QuestEvents.Completed, {
		kind = "Quest",
		name = quest.DisplayName,
		exp = rewards.Exp,
		coins = rewards.Coins,
		unlock = rewards.UnlockPower,
	})
	QuestService.QuestCompleted:Fire(player, questId)
end

-- Feeds one gameplay event to every quest. Returns true if any quest used it.
function QuestService:HandleEvent(player: Player, event: QuestLogic.Event): boolean
	if not PlayerDataService:IsLoaded(player) or not anyStageMatches(player, event) then
		return false
	end

	local results = {}
	PlayerDataService:Update(player, function(data)
		for questId, quest in QuestConfig.Quests do
			local entry = ensureEntry(data, questId, quest)
			if entry then
				local outcome = QuestLogic.apply(quest, entry, event)
				if outcome.changed then
					table.insert(results, {
						questId = questId,
						quest = quest,
						outcome = outcome,
						view = viewFor(questId, quest, entry),
					})
				end
			end
		end
	end)

	for _, result in results do
		local quest, outcome = result.quest, result.outcome
		if outcome.advanced then
			local stage = quest.Stages[outcome.completedStage :: number]
			if stage.Dialogue and stage.NpcId then
				NPCService:Say(player, stage.NpcId, stage.Dialogue)
			end
			if stage.Reward then
				if stage.Reward.Exp and stage.Reward.Exp > 0 then
					PlayerDataService:AddExp(player, stage.Reward.Exp)
				end
				if stage.Reward.Coins and stage.Reward.Coins > 0 then
					PlayerDataService:AddCoins(player, stage.Reward.Coins)
				end
			end
			if event.kind == "Discover" then
				Net.Quest:FireClient(player, Net.QuestEvents.Discovered, event.target)
			end
			if stage.Done then
				Net.UI:FireClient(player, Net.UIEvents.Notify, stage.Done)
			end
			self.StageCompleted:Fire(player, result.questId, outcome.completedStage)
			if outcome.questCompleted then
				grantQuestRewards(player, result.questId, quest)
			end
		end
		Net.Quest:FireClient(player, Net.QuestEvents.Update, result.view)
	end
	return #results > 0
end

-- Event sources ----------------------------------------------------------------

local function questFinished(player: Player, questId: string): boolean
	local data = PlayerDataService:Get(player)
	local entry = data and data.Quests[questId]
	return type(entry) == "table" and entry.Completed == true
end

local function onNpcInteracted(player: Player, npcId: string)
	if QuestService:HandleEvent(player, { kind = "Talk", npcId = npcId }) then
		return
	end
	local afterQuest = false
	for questId, quest in QuestConfig.Quests do
		if quest.GiverNpc == npcId and questFinished(player, questId) then
			afterQuest = true
		end
	end
	NPCService:SayAmbient(player, npcId, afterQuest)
end

-- Every Discover target gets a "Search" prompt on its quest marker.
local function setupDiscoverTargets()
	local targets = {}
	for _, quest in QuestConfig.Quests do
		for _, stage in quest.Stages do
			if stage.Kind == "Discover" then
				targets[stage.Target] = true
			end
		end
	end
	for target in targets do
		local markerPart = MapService:GetMarkers("Quest:" .. target)[1]
		if not markerPart then
			warn(`[QuestService] no SpawnMarker:Quest:{target}; Discover stage cannot be completed`)
			continue
		end
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "SearchPrompt"
		prompt.ActionText = "Search"
		prompt.ObjectText = "Weathered Chest"
		prompt.KeyboardKeyCode = Enum.KeyCode.E
		prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
		prompt.HoldDuration = 0.6
		prompt.MaxActivationDistance = 9
		prompt.RequiresLineOfSight = false
		prompt.Parent = markerPart
		prompt.Triggered:Connect(function(player)
			local root = ModelUtil.getRoot(player.Character)
			if
				not root
				or AntiExploitService:IsFlagged(player)
				or (root.Position - markerPart.Position).Magnitude
					> prompt.MaxActivationDistance + PROMPT_SLACK
			then
				return
			end
			if not QuestService:HandleEvent(player, { kind = "Discover", target = target }) then
				Net.UI:FireClient(
					player,
					Net.UIEvents.Notify,
					"A rusted lock holds it shut. Nothing for you here now."
				)
			end
		end)
	end
end

local function zoneCheck()
	for _, player in Players:GetPlayers() do
		local data = PlayerDataService:Get(player)
		local root = ModelUtil.getRoot(player.Character)
		if
			not data
			or not root
			or not ModelUtil.isAlive(player.Character)
			or AntiExploitService:IsFlagged(player)
		then
			continue
		end
		for questId, quest in QuestConfig.Quests do
			local entry = data.Quests[questId]
			local stage = type(entry) == "table" and QuestLogic.currentStage(quest, entry :: any)
			if stage and stage.Kind == "Enter" then
				local zone = MapService:GetMarkers("Quest:" .. stage.Target)[1]
				local radius = zone and zone:GetAttribute("Radius")
				if zone and type(radius) == "number" then
					local offset = root.Position - zone.Position
					if Vector3.new(offset.X, 0, offset.Z).Magnitude <= radius and math.abs(offset.Y) < 30 then
						QuestService:HandleEvent(player, { kind = "Enter", target = stage.Target })
					end
				end
			end
		end
	end
end

function QuestService:Init()
	assert(NPCConfig.Npcs, "NPCConfig missing")
	NPCService.Interacted:Connect(onNpcInteracted)

	CombatService.HitResolved:Connect(function(attacker, victim, _damage, result, attackId)
		if result ~= "Hit" or not attacker.player or type(attackId) ~= "string" then
			return
		end
		local archetype = victim.model:GetAttribute("Archetype")
		if type(archetype) == "string" then
			self:HandleEvent(attacker.player, { kind = "Hit", attackId = attackId, archetype = archetype })
		end
	end)

	RewardService.EnemyDefeated:Connect(function(player, archetype)
		self:HandleEvent(player, { kind = "Defeat", archetype = archetype })
	end)

	PlayerDataService.Loaded:Connect(function(player)
		self:Sync(player)
	end)

	Net.Quest.OnServerEvent:Connect(function(player, action)
		if not Validate.string(action, 16) or Net.QuestActions[action] ~= action then
			return
		end
		if not AntiExploitService:CheckRemote(player, "Quest") then
			return
		end
		if action == Net.QuestActions.Sync and PlayerDataService:IsLoaded(player) then
			self:Sync(player)
		end
	end)
end

function QuestService:Start()
	setupDiscoverTargets()
	task.spawn(function()
		while true do
			task.wait(ZONE_TICK)
			local ok, err = pcall(zoneCheck)
			if not ok then
				warn(`[QuestService] zone check failed: {err}`)
			end
		end
	end)
end

return QuestService
