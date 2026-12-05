--[[
	AudioController
	Pooled 3D sounds. Keys come from SoundConfig; an empty Id is silent.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SoundConfig = require(ReplicatedStorage.Shared.Config.SoundConfig)
local Pool = require(ReplicatedStorage.Shared.Utilities.Pool)

local AudioController = {}

local pool

function AudioController:Play(key: string, position: Vector3?)
	local config = SoundConfig[key]
	if not config or config.Id == "" or not position then
		return
	end
	local emitter = pool:Get()
	local sound = emitter.Sound :: Sound
	emitter.WorldPosition = position
	sound.SoundId = config.Id
	sound.Volume = config.Volume
	local low, high = config.PitchRange[1], config.PitchRange[2]
	sound.PlaybackSpeed = low + math.random() * (high - low)
	sound:Play()
	task.delay(2, function()
		sound:Stop()
		pool:Release(emitter)
	end)
end

function AudioController:Init()
	pool = Pool.new(function()
		local attachment = Instance.new("Attachment")
		attachment.Name = "SFX"
		local sound = Instance.new("Sound")
		sound.Name = "Sound"
		sound.RollOffMode = Enum.RollOffMode.InverseTapered
		sound.RollOffMinDistance = 8
		sound.RollOffMaxDistance = 120
		sound.Parent = attachment
		attachment.Parent = workspace.Terrain
		return attachment
	end, nil, 8)
end

function AudioController:Start() end

return AudioController
