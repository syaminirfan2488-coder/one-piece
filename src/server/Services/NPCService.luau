--[[
	NPCService
	Friendly NPCs from Shared/Config/NPCConfig, placed at
	"SpawnMarker:NPC:<id>" markers. They are not combatants (never
	registered with CombatState, so they cannot be hit), and their root is
	anchored so they cost no physics on server or phones.

	Each NPC gets a ProximityPrompt ("Talk", E / gamepad X / tap). The
	server re-checks distance and a per-player cooldown before firing
	Interacted(player, npcId); QuestService decides what happens and falls
	back to SayAmbient().
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ModelUtil = require(ReplicatedStorage.Shared.Utilities.ModelUtil)
local NPCConfig = require(ReplicatedStorage.Shared.Config.NPCConfig)
local Net = require(ReplicatedStorage.Shared.Utilities.Net)
local Signal = require(ReplicatedStorage.Shared.Utilities.Signal)

local NPCFactory = require(script.Parent.Parent.Utilities.NPCFactory)
local AntiExploitService = require(script.Parent.AntiExploitService)
local MapService = require(script.Parent.MapService)

local NPCService = {}
NPCService.Interacted = Signal.new() -- (player, npcId)

local TALK_COOLDOWN = 1
local DISTANCE_SLACK = 4 -- server allowance over the prompt distance (latency)

local npcs: { [string]: Model } = {}
local lastTalk: { [Player]: number } = {}
local random = Random.new()

local function onTriggered(player: Player, npcId: string)
	local model = npcs[npcId]
	local config = NPCConfig.Npcs[npcId]
	local root = ModelUtil.getRoot(player.Character)
	local npcRoot = model and ModelUtil.getRoot(model)
	if not root or not npcRoot or not ModelUtil.isAlive(player.Character) then
		return
	end
	if AntiExploitService:IsFlagged(player) then
		return -- just moved impossibly fast (teleport?): ignore until cleared
	end
	if (root.Position - npcRoot.Position).Magnitude > config.PromptDistance + DISTANCE_SLACK then
		return
	end
	local now = os.clock()
	if now - (lastTalk[player] or 0) < TALK_COOLDOWN then
		return
	end
	lastTalk[player] = now
	NPCService.Interacted:Fire(player, npcId)
end

local function spawnNpc(npcId: string, config: any)
	local markerPart = MapService:GetMarkers("NPC:" .. npcId)[1]
	if not markerPart then
		warn(`[NPCService] no SpawnMarker:NPC:{npcId} in the map; {npcId} not spawned`)
		return
	end
	local model = NPCFactory.Create({
		Name = config.DisplayName,
		Title = config.Title,
		SkinColor = config.SkinColor,
		ShirtColor = config.ShirtColor,
		PantsColor = config.PantsColor,
		WalkSpeed = 0,
		MaxHealth = 100,
		ShowHealth = false,
	})
	if not model then
		return
	end
	model:SetAttribute("NpcId", npcId)
	model:PivotTo(CFrame.new(markerPart.Position) * CFrame.Angles(0, markerPart:GetAttribute("Yaw") or 0, 0))
	local root = ModelUtil.getRoot(model) :: BasePart
	root.Anchored = true

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "TalkPrompt"
	prompt.ActionText = "Talk"
	prompt.ObjectText = config.DisplayName
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = config.PromptDistance
	prompt.RequiresLineOfSight = false
	prompt.Parent = root
	prompt.Triggered:Connect(function(player)
		onTriggered(player, npcId)
	end)

	local folder = workspace:FindFirstChild("NPCs") or workspace
	model.Parent = folder
	npcs[npcId] = model
end

-- Sends dialogue lines to one player's dialogue box.
function NPCService:Say(player: Player, npcId: string, lines: { string })
	local config = NPCConfig.Npcs[npcId]
	Net.Quest:FireClient(
		player,
		Net.QuestEvents.Dialogue,
		if config then config.DisplayName else npcId,
		lines
	)
end

function NPCService:SayAmbient(player: Player, npcId: string, afterQuest: boolean)
	local config = NPCConfig.Npcs[npcId]
	if not config then
		return
	end
	local pool = if afterQuest and config.AmbientAfterQuest then config.AmbientAfterQuest else config.Ambient
	self:Say(player, npcId, { pool[random:NextInteger(1, #pool)] })
end

function NPCService:GetModel(npcId: string): Model?
	return npcs[npcId]
end

function NPCService:Init()
	Players.PlayerRemoving:Connect(function(player)
		lastTalk[player] = nil
	end)
end

function NPCService:Start()
	for npcId, config in NPCConfig.Npcs do
		spawnNpc(npcId, config)
	end
end

return NPCService
