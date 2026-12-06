--[[
	QuestController
	Client side of quests (the server decides everything):
	  * tracker: title, stage n/N, objective with progress
	  * waypoint: a gold diamond with distance over the current objective,
	    visible through walls, hidden when you are close; one BillboardGui,
	    updated 5x a second (cheap on phones)
	  * NPC dialogue box, "found it" moment, quest-complete screen
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ModelUtil = require(ReplicatedStorage.Shared.Utilities.ModelUtil)
local Net = require(ReplicatedStorage.Shared.Utilities.Net)
local Theme = require(ReplicatedStorage.Shared.Config.Theme)

local AudioController = require(script.Parent.AudioController)
local CameraController = require(script.Parent.CameraController)
local UIController = require(script.Parent.UIController)
local VFXController = require(script.Parent.VFXController)

local QuestController = {}

local player = Players.LocalPlayer

local WAYPOINT_HIDE_DISTANCE = 14
local WAYPOINT_REFRESH = 0.2

local waypointAttachment: Attachment
local waypointGui: BillboardGui
local waypointDistance: TextLabel
local waypointTarget: Vector3? = nil

local function buildWaypoint()
	waypointAttachment = Instance.new("Attachment")
	waypointAttachment.Name = "QuestWaypoint"
	waypointAttachment.Parent = workspace.Terrain

	waypointGui = Instance.new("BillboardGui")
	waypointGui.Name = "QuestWaypoint"
	waypointGui.Size = UDim2.fromOffset(64, 56)
	waypointGui.AlwaysOnTop = true
	waypointGui.LightInfluence = 0
	waypointGui.MaxDistance = math.huge
	waypointGui.Adornee = waypointAttachment
	waypointGui.Enabled = false
	waypointGui.ResetOnSpawn = false

	local diamond = Instance.new("Frame")
	diamond.AnchorPoint = Vector2.new(0.5, 0)
	diamond.Position = UDim2.fromScale(0.5, 0)
	diamond.Size = UDim2.fromOffset(20, 20)
	diamond.Rotation = 45
	diamond.BackgroundColor3 = Theme.GoldBright
	diamond.BorderSizePixel = 0
	local stroke = Instance.new("UIStroke")
	stroke.Color = Theme.Navy
	stroke.Thickness = 2
	stroke.Parent = diamond
	diamond.Parent = waypointGui

	waypointDistance = Instance.new("TextLabel")
	waypointDistance.BackgroundTransparency = 1
	waypointDistance.Position = UDim2.fromOffset(0, 30)
	waypointDistance.Size = UDim2.new(1, 0, 0, 18)
	waypointDistance.Font = Theme.FontBold
	waypointDistance.TextSize = 14
	waypointDistance.TextColor3 = Theme.GoldBright
	waypointDistance.TextStrokeTransparency = 0.4
	waypointDistance.Parent = waypointGui

	-- Under PlayerGui so it survives respawns and is local to this player.
	waypointGui.Parent = player:WaitForChild("PlayerGui")
end

local function setWaypoint(position: Vector3?)
	waypointTarget = position
	if position then
		waypointAttachment.WorldPosition = position + Vector3.new(0, 6, 0)
	end
	waypointGui.Enabled = position ~= nil
end

local function refreshWaypoint()
	local target = waypointTarget
	if not target then
		return
	end
	local root = ModelUtil.getRoot(player.Character)
	if not root then
		waypointGui.Enabled = false
		return
	end
	local distance = (root.Position - target).Magnitude
	waypointGui.Enabled = distance > WAYPOINT_HIDE_DISTANCE
	waypointDistance.Text = `{math.floor(distance)}m`
end

local function onUpdate(view: any)
	if type(view) ~= "table" or type(view.title) ~= "string" or type(view.text) ~= "string" then
		return
	end
	UIController:SetQuestProgress(
		view.title,
		view.text,
		view.stage or 1,
		view.stageCount or 1,
		view.completed == true
	)
	setWaypoint(if not view.completed and typeof(view.waypoint) == "Vector3" then view.waypoint else nil)
end

local function onDiscovered(_target: string)
	local root = ModelUtil.getRoot(player.Character)
	if root then
		VFXController:Shockwave(root.Position - Vector3.new(0, 2.5, 0), 6, Theme.GoldBright)
		AudioController:Play("Unsheath", root.Position)
	end
	UIController:Banner("TREASURE FOUND", "The Tidecaller's Shell", Theme.GoldBright, 2.5)
	CameraController:PunchFov(5)
end

local function onCompleted(summary: any)
	if type(summary) ~= "table" or type(summary.name) ~= "string" then
		return
	end
	UIController:Banner("QUEST COMPLETE", summary.name, Theme.GoldBright, 2.5)
	task.delay(2.6, UIController.ShowReward, UIController, summary)
end

function QuestController:Init()
	buildWaypoint()
end

function QuestController:Start()
	Net.Quest.OnClientEvent:Connect(function(kind, ...)
		if kind == Net.QuestEvents.Update then
			onUpdate(...)
		elseif kind == Net.QuestEvents.Dialogue then
			local speaker, lines = ...
			if type(speaker) == "string" and type(lines) == "table" then
				UIController:ShowDialogue(speaker, lines)
			end
		elseif kind == Net.QuestEvents.Discovered then
			onDiscovered(...)
		elseif kind == Net.QuestEvents.Completed then
			onCompleted(...)
		end
	end)

	task.spawn(function()
		while true do
			task.wait(WAYPOINT_REFRESH)
			refreshWaypoint()
		end
	end)

	-- Ask once for the current state (covers updates sent before we listened).
	Net.Quest:FireServer(Net.QuestActions.Sync)
end

return QuestController
