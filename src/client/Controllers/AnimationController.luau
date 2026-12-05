--[[
	AnimationController
	Plays combat animations on any character model (local or remote).

	For each key it uses, in order:
	  1. the uploaded animation in AnimationConfig (if an Id is set), or
	  2. the procedural pose in ProceduralPoses (always available).

	Also provides hit-stop: a brief freeze of the attacker's and victim's
	animations that sells the weight of a hit.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local AnimationConfig = require(ReplicatedStorage.Shared.Config.AnimationConfig)
local ProceduralPoses = require(script.Parent.Parent.Animation.ProceduralPoses)

local AnimationController = {}

type Playback = {
	token: number,
	tweens: { Tween },
	tracks: { AnimationTrack },
	frozen: boolean,
}

local restC0: { [Motor6D]: CFrame } = setmetatable({}, { __mode = "k" }) :: any
local motorCache: { [Model]: { [string]: Motor6D } } = setmetatable({}, { __mode = "k" }) :: any
local trackCache: { [Model]: { [string]: AnimationTrack } } = setmetatable({}, { __mode = "k" }) :: any
local playbacks: { [Model]: Playback } = setmetatable({}, { __mode = "k" }) :: any

local function getMotors(model: Model): { [string]: Motor6D }
	local cached = motorCache[model]
	if cached then
		return cached
	end
	local motors = {}
	for jointName, partName in ProceduralPoses.Joints do
		local part = model:FindFirstChild(partName)
		local motor = part and part:FindFirstChild(jointName)
		if motor and motor:IsA("Motor6D") then
			motors[jointName] = motor
			if not restC0[motor] then
				restC0[motor] = motor.C0
			end
		end
	end
	motorCache[model] = motors
	return motors
end

local function getPlayback(model: Model): Playback
	local playback = playbacks[model]
	if not playback then
		playback = { token = 0, tweens = {}, tracks = {}, frozen = false }
		playbacks[model] = playback
	end
	return playback
end

local function getTrack(model: Model, key: string): AnimationTrack?
	local config = AnimationConfig[key]
	if not config or config.Id == "" then
		return nil
	end
	local tracks = trackCache[model]
	if not tracks then
		tracks = {}
		trackCache[model] = tracks
	end
	if tracks[key] then
		return tracks[key]
	end

	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		return nil
	end
	local animation = Instance.new("Animation")
	animation.AnimationId = config.Id
	local ok, track = pcall(function()
		return (animator :: Animator):LoadAnimation(animation)
	end)
	if not ok then
		warn(`[Animation] failed to load {key} ({config.Id}): {track}`)
		return nil
	end
	track.Priority = config.Priority
	track.Looped = config.Looped == true
	tracks[key] = track
	return track
end

local function cancelTweens(playback: Playback)
	for _, tween in playback.tweens do
		tween:Cancel()
	end
	table.clear(playback.tweens)
end

local function returnToRest(model: Model, duration: number)
	for _, motor in getMotors(model) do
		local rest = restC0[motor]
		if rest then
			TweenService:Create(motor, TweenInfo.new(duration, Enum.EasingStyle.Quad), { C0 = rest }):Play()
		end
	end
end

-- Runs a procedural pose on its own thread; a newer pose cancels it via token.
local function runPose(model: Model, key: string, windup: number?)
	local pose = ProceduralPoses.Poses[key]
	if not pose then
		return
	end
	local motors = getMotors(model)
	local playback = getPlayback(model)
	playback.token += 1
	local token = playback.token
	cancelTweens(playback)

	task.spawn(function()
		for _, keyframe in pose do
			if playback.token ~= token or model.Parent == nil then
				return
			end
			local duration = if keyframe.Duration == "windup"
				then math.max((windup or 0.15) * 0.9, 0.03)
				else keyframe.Duration
			local info =
				TweenInfo.new(duration, keyframe.Style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

			cancelTweens(playback)
			local first: Tween? = nil
			for jointName, motor in motors do
				local rest = restC0[motor]
				local offset = keyframe.Joints[jointName] or CFrame.identity
				local tween = TweenService:Create(motor, info, { C0 = rest * offset })
				table.insert(playback.tweens, tween)
				tween:Play()
				first = first or tween
			end
			if not first then
				return
			end
			-- Completed waits through hit-stop pauses, keeping timing honest.
			first.Completed:Wait()
			if keyframe.Hold then
				return -- held until StopPose / another pose
			end
		end
		if playback.token == token then
			cancelTweens(playback)
			returnToRest(model, ProceduralPoses.ReturnTime)
		end
	end)
end

-- Public API ------------------------------------------------------------

function AnimationController:Play(model: Model?, key: string, windup: number?, speed: number?)
	if not model or model.Parent == nil then
		return
	end
	local track = getTrack(model, key)
	if track then
		track:Play(0.05, 1, speed or 1)
		local playback = getPlayback(model)
		table.insert(playback.tracks, track)
		track.Stopped:Once(function()
			local index = table.find(playback.tracks, track)
			if index then
				table.remove(playback.tracks, index)
			end
		end)
		return
	end
	runPose(model, key, windup)
end

function AnimationController:Stop(model: Model?, key: string?)
	if not model then
		return
	end
	if key then
		local tracks = trackCache[model]
		if tracks and tracks[key] then
			tracks[key]:Stop(0.1)
		end
	end
	local playback = getPlayback(model)
	playback.token += 1
	cancelTweens(playback)
	returnToRest(model, ProceduralPoses.ReturnTime)
end

function AnimationController:SetBlocking(model: Model?, blocking: boolean)
	if blocking then
		self:Play(model, "Block")
	else
		self:Stop(model, "Block")
	end
end

-- Freeze the given models' animations for `duration` seconds.
function AnimationController:HitStop(models: { Model? }, duration: number)
	if duration <= 0 then
		return
	end
	for _, model in models do
		if model and model.Parent then
			local playback = getPlayback(model)
			if playback.frozen then
				continue
			end
			playback.frozen = true
			for _, tween in playback.tweens do
				tween:Pause()
			end
			for _, track in playback.tracks do
				track:AdjustSpeed(0)
			end
			task.delay(duration, function()
				playback.frozen = false
				for _, tween in playback.tweens do
					if tween.PlaybackState == Enum.PlaybackState.Paused then
						tween:Play()
					end
				end
				for _, track in playback.tracks do
					track:AdjustSpeed(1)
				end
			end)
		end
	end
end

function AnimationController:Init() end
function AnimationController:Start() end

return AnimationController
