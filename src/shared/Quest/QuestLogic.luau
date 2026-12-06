--[[
	QuestLogic
	Pure quest rules shared by server (authority) and tests. No Roblox APIs.

	An entry (saved per quest) is { Stage: number, Completed: boolean, Progress: number }.
	Events:
	  { kind = "Talk", npcId }
	  { kind = "Hit", attackId, archetype }
	  { kind = "Defeat", archetype }
	  { kind = "Discover", target }
	  { kind = "Enter", target }

	apply() mutates the entry for ONE event and reports what happened. Stage
	changes only ever move forward by one, and only while the event matches
	the current stage, so rewards tied to "advanced" are paid exactly once.
]]

local QuestConfig = require(script.Parent.Parent.Config.QuestConfig)

local QuestLogic = {}

export type Entry = { Stage: number, Completed: boolean, Progress: number }
export type Event = { kind: string, npcId: string?, attackId: string?, archetype: string?, target: string? }
export type Outcome = {
	changed: boolean, -- progress or stage changed (sync the client)
	advanced: boolean, -- a stage completed
	completedStage: number?, -- index of the stage that completed
	questCompleted: boolean, -- the final stage completed
}

function QuestLogic.newEntry(): Entry
	return { Stage = 1, Completed = false, Progress = 0 }
end

-- Repairs saved data (bad types, out-of-range stage) without losing progress.
function QuestLogic.sanitize(quest: any, entry: any): Entry
	if type(entry) ~= "table" then
		return QuestLogic.newEntry()
	end
	local count = #quest.Stages
	local stage = if type(entry.Stage) == "number" and entry.Stage == entry.Stage
		then math.floor(entry.Stage)
		else 1
	local completed = entry.Completed == true or stage > count
	stage = math.clamp(stage, 1, count)
	local progress = if type(entry.Progress) == "number" and entry.Progress == entry.Progress
		then math.max(0, math.floor(entry.Progress))
		else 0
	entry.Stage, entry.Completed, entry.Progress = stage, completed, progress
	return entry
end

function QuestLogic.currentStage(quest: any, entry: Entry): any?
	if entry.Completed then
		return nil
	end
	return quest.Stages[entry.Stage]
end

function QuestLogic.required(stage: any): number
	return if QuestConfig.CountedKinds[stage.Kind] then math.max(1, stage.Count or 1) else 1
end

function QuestLogic.matches(stage: any, event: Event): boolean
	local kind = stage.Kind
	if kind == "Talk" then
		return event.kind == "Talk" and event.npcId == stage.NpcId
	elseif kind == "Train" then
		return event.kind == "Hit" and event.attackId == stage.AttackId and event.archetype == stage.Target
	elseif kind == "Defeat" then
		return event.kind == "Defeat" and event.archetype == stage.EnemyType
	elseif kind == "DefeatBoss" then
		return event.kind == "Defeat" and event.archetype == stage.BossId
	elseif kind == "Discover" then
		return event.kind == "Discover" and event.target == stage.Target
	elseif kind == "Enter" then
		return event.kind == "Enter" and event.target == stage.Target
	end
	return false
end

function QuestLogic.apply(quest: any, entry: Entry, event: Event): Outcome
	local outcome: Outcome =
		{ changed = false, advanced = false, completedStage = nil, questCompleted = false }
	local stage = QuestLogic.currentStage(quest, entry)
	if not stage or not QuestLogic.matches(stage, event) then
		return outcome
	end
	outcome.changed = true
	entry.Progress += 1
	if entry.Progress < QuestLogic.required(stage) then
		return outcome
	end

	outcome.advanced = true
	outcome.completedStage = entry.Stage
	entry.Progress = 0
	if entry.Stage >= #quest.Stages then
		entry.Completed = true
		outcome.questCompleted = true
	else
		entry.Stage += 1
	end
	return outcome
end

-- Tracker text for the client, e.g. "Defeat pirate Deckhands (2/5)".
function QuestLogic.describe(quest: any, entry: Entry): string
	local stage = QuestLogic.currentStage(quest, entry)
	if not stage then
		return "Complete"
	end
	local required = QuestLogic.required(stage)
	if required > 1 then
		return `{stage.Text} ({entry.Progress}/{required})`
	end
	return stage.Text
end

return QuestLogic
