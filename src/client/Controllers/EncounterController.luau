--[[
	EncounterController
	Client presentation for enemy and boss encounters (server decides
	everything; this only shows it):

	  * Telegraphs: every ground marker tagged "Telegraph" gets a fill that
	    grows from the centre (circle) or the start (lane) and reaches the
	    edge exactly when the attack lands (server time "LandsAt"). Get out
	    before the fill completes.
	  * Boss: cinematic boss HUD (UI/BossHUD via UIController) on BossStart,
	    intro banner and roar with a
	    soft camera focus (never takes control), phase-change banner, defeat
	    sequence, then the reward screen.
	  * Normal enemy rewards: a toast.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local BossConfig = require(ReplicatedStorage.Shared.Config.BossConfig)
local ModelUtil = require(ReplicatedStorage.Shared.Utilities.ModelUtil)
local Net = require(ReplicatedStorage.Shared.Utilities.Net)
local Theme = require(ReplicatedStorage.Shared.Config.Theme)
local Time = require(ReplicatedStorage.Shared.Utilities.Time)

local AnimationController = require(script.Parent.AnimationController)
local CameraController = require(script.Parent.CameraController)
local UIController = require(script.Parent.UIController)
local VFXController = require(script.Parent.VFXController)

local EncounterController = {}

local DEFEAT_SEQUENCE = 3.2 -- seconds of defeat banner/camera before the reward screen

-- Telegraph fills ------------------------------------------------------------

type Fill = { marker: BasePart, fill: Part, landsAt: number, startedAt: number, shape: string, size: Vector3 }
local fills: { Fill } = {}
local fillFolder: Folder

local function addTelegraph(instance: Instance)
	if not instance:IsA("BasePart") then
		return
	end
	local landsAt = instance:GetAttribute("LandsAt")
	if type(landsAt) ~= "number" then
		return
	end
	local fill = Instance.new("Part")
	fill.Name = "TelegraphFill"
	fill.Anchored = true
	fill.CanCollide = false
	fill.CanQuery = false
	fill.CanTouch = false
	fill.CastShadow = false
	fill.Material = Enum.Material.Neon
	fill.Color = Color3.fromRGB(255, 120, 70)
	fill.Transparency = 0.35
	fill.Shape = instance.Shape
	fill.Parent = fillFolder
	table.insert(fills, {
		marker = instance,
		fill = fill,
		landsAt = landsAt,
		startedAt = Time.now(),
		shape = instance:GetAttribute("Shape") or "Circle",
		size = instance.Size,
	})
end

local function stepFills()
	local now = Time.now()
	for index = #fills, 1, -1 do
		local entry = fills[index]
		local marker = entry.marker
		if not marker.Parent or now > entry.landsAt + 0.1 then
			entry.fill:Destroy()
			table.remove(fills, index)
			continue
		end
		local span = math.max(0.05, entry.landsAt - entry.startedAt)
		local t = math.clamp((now - entry.startedAt) / span, 0.02, 1)
		-- Outline pulses faster as the hit approaches.
		marker.Transparency = 0.45 + 0.25 * math.abs(math.sin(now * (6 + t * 14)))
		local size = entry.size
		if entry.shape == "Circle" then
			entry.fill.Size = Vector3.new(size.X + 0.02, size.Y * t, size.Z * t)
			entry.fill.CFrame = marker.CFrame
		else
			local length = size.Z * t
			entry.fill.Size = Vector3.new(size.X, size.Y + 0.02, length)
			-- Grows from the lane's start (the boss end) towards its far end.
			entry.fill.CFrame = marker.CFrame * CFrame.new(0, 0, size.Z / 2 - length / 2)
		end
	end
end

-- Boss presentation ----------------------------------------------------------

local defeatShownAt = 0
local bossModel: Model? = nil
local bossName: string? = nil

local function roar(model: Model)
	AnimationController:Play(model, "Roar")
	local root = ModelUtil.getRoot(model)
	if root then
		VFXController:Shockwave(root.Position - Vector3.new(0, 2, 0), 16, Theme.GoldBright)
	end
end

local function onBossStart(
	model: Model,
	displayName: string,
	title: string,
	phaseCount: number,
	intro: number
)
	if typeof(model) ~= "Instance" or not model:IsA("Model") or type(displayName) ~= "string" then
		return
	end
	bossModel = model
	bossName = displayName
	-- The HUD reads the current phase, level, type, portrait and threat from
	-- the boss model's attributes; a later BossPhase event keeps it in step.
	UIController:ShowBoss(
		model,
		displayName,
		if type(title) == "string" then title else nil,
		if type(phaseCount) == "number" then phaseCount else nil
	)
	if type(intro) == "number" and intro > 0 then
		UIController:Banner(string.upper(displayName), title, Theme.GoldBright, intro)
		CameraController:Focus(model, intro * 0.8)
		roar(model)
	end
end

-- The model may be nil if it hasn't streamed in for this client: the bar and
-- banner still update, only the camera focus and roar need the model.
local function onBossPhase(model: Model?, index: number, name: string, duration: number)
	if type(index) ~= "number" or type(name) ~= "string" then
		return
	end
	local hasModel = typeof(model) == "Instance" and (model :: Instance):IsA("Model")
	local animate = type(duration) == "number" and duration > 0
	-- Phase count stays what BossStart said; only animate real transitions
	-- (duration 0 = syncing a player who joined mid-fight).
	UIController:SetBossPhase(index, name, nil, animate)
	if animate then
		local sub = if index >= #BossConfig.Phases
			then "Final phase - new attack: Anchorfall"
			else "Faster, harder to stagger"
		UIController:Banner(string.upper(name), sub, Theme.Boss, duration)
		UIController:Flash(Theme.Boss, 0.2)
		if hasModel then
			CameraController:Focus(model, duration * 0.7)
			roar(model :: Model)
		end
	end
end

local function onBossEnd(model: Model, reason: string)
	if reason == "Defeated" then
		defeatShownAt = os.clock()
		UIController:BossDefeated()
		UIController:Banner(
			"VICTORY",
			`{bossName or (if model then model.Name else "The boss")} has fallen`,
			Theme.GoldBright,
			DEFEAT_SEQUENCE
		)
		UIController:Flash(Color3.new(1, 1, 1), 0.5)
		CameraController:AddTrauma(0.6)
		if model then
			CameraController:Focus(model, DEFEAT_SEQUENCE * 0.8)
		end
		task.delay(DEFEAT_SEQUENCE, function()
			if bossModel == model then
				UIController:HideBoss()
				bossModel = nil
			end
		end)
		return
	end
	UIController:HideBoss()
	bossModel = nil
	if reason == "Reset" then
		UIController:Notify(`{bossName or "The boss"} returns to its post...`, Theme.TextDim)
	elseif reason == "Left" then
		UIController:Notify("You left the arena", Theme.TextDim)
	end
end

local function onReward(summary: any)
	if
		type(summary) ~= "table"
		or type(summary.name) ~= "string"
		or type(summary.exp) ~= "number"
		or type(summary.coins) ~= "number"
	then
		return
	end
	if summary.kind == "Boss" then
		-- Let the defeat sequence play out first.
		local wait = DEFEAT_SEQUENCE - (os.clock() - defeatShownAt)
		task.delay(math.max(0, wait), UIController.ShowReward, UIController, summary)
	else
		UIController:ShowReward(summary)
	end
end

function EncounterController:Init()
	fillFolder = Instance.new("Folder")
	fillFolder.Name = "TelegraphFills"
	fillFolder.Parent = workspace
end

function EncounterController:Start()
	CollectionService:GetInstanceAddedSignal("Telegraph"):Connect(addTelegraph)
	for _, instance in CollectionService:GetTagged("Telegraph") do
		addTelegraph(instance)
	end
	RunService.RenderStepped:Connect(stepFills)

	Net.UI.OnClientEvent:Connect(function(kind, ...)
		if kind == Net.UIEvents.BossStart then
			onBossStart(...)
		elseif kind == Net.UIEvents.BossPhase then
			onBossPhase(...)
		elseif kind == Net.UIEvents.BossEnd then
			onBossEnd(...)
		elseif kind == Net.UIEvents.Reward then
			onReward(...)
		end
	end)
end

return EncounterController
