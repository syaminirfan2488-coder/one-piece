--[[
	Net
	Single access point for the project's remotes (defined in default.project.json).

	Remote budget (kept deliberately small):
	  CombatRemote  (reliable)    client -> server action requests; server -> client
	                              state that must arrive (knockback, rejections).
	  AbilityRemote (reliable)    elemental power requests (Step 5).
	  QuestRemote   (reliable)    dialogue / quest interaction (Step 10).
	  UIEvent       (reliable)    server -> client notifications and HUD state.
	  VFXEvent      (unreliable)  server -> all clients cosmetic broadcasts. Losing
	                              one only drops an effect, never gameplay state.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local remotes = ReplicatedStorage:WaitForChild("Remotes")

local Net = {
	Combat = remotes:WaitForChild("CombatRemote") :: RemoteEvent,
	Ability = remotes:WaitForChild("AbilityRemote") :: RemoteEvent,
	Quest = remotes:WaitForChild("QuestRemote") :: RemoteEvent,
	UI = remotes:WaitForChild("UIEvent") :: RemoteEvent,
	VFX = remotes:WaitForChild("VFXEvent") :: UnreliableRemoteEvent,
}

-- Every action a client may request through CombatRemote. Anything else is dropped.
Net.CombatActions = table.freeze({
	M1 = "M1",
	Heavy = "Heavy",
	BlockStart = "BlockStart",
	BlockEnd = "BlockEnd",
	Dodge = "Dodge",
})

-- Client -> server requests on QuestRemote.
Net.QuestActions = table.freeze({
	Sync = "Sync", -- ask for the current quest state (sent once after the client boots)
})

-- Server -> client messages on QuestRemote.
Net.QuestEvents = table.freeze({
	Update = "Update", -- (QuestView) tracker + waypoint
	Dialogue = "Dialogue", -- (speaker, { lines })
	Discovered = "Discovered", -- (targetId) play the local "found it" moment
	Completed = "Completed", -- (summary) quest complete screen
})

-- Server -> client messages on CombatRemote.
Net.CombatEvents = table.freeze({
	Knockback = "Knockback",
	Rejected = "Rejected",
	CounterReady = "CounterReady",
})

-- Server -> all clients cosmetic messages on VFXEvent.
Net.VFXEvents = table.freeze({
	Attack = "Attack",
	Hit = "Hit",
	Block = "Block",
	PerfectBlock = "PerfectBlock",
	GuardBreak = "GuardBreak",
	Dodge = "Dodge",
	Dodged = "Dodged",
	Stagger = "Stagger", -- (model, duration) poise broken
	Shockwave = "Shockwave", -- (position, radius, attackId) shaped attack impact
})

-- Server -> client UI messages on UIEvent.
Net.UIEvents = table.freeze({
	Notify = "Notify",
	LevelUp = "LevelUp",
	BossStart = "BossStart", -- (model, displayName, title, phaseCount, introDuration)
	BossPhase = "BossPhase", -- (model, phaseIndex, phaseName, duration)
	BossEnd = "BossEnd", -- (model, "Defeated" | "Reset")
	Reward = "Reward", -- (summary table) reward screen
})

return table.freeze(Net)
