--[[
	VFXController
	Pooled combat effects: impact sparks, slash arcs, shockwave rings, dust,
	weapon trails and floating damage numbers. Nothing is created per hit;
	everything is borrowed from a pool and returned.

	Quality "Low" (touch devices / low graphics setting) scales particle
	counts down to protect mobile frame rate.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Pool = require(ReplicatedStorage.Shared.Utilities.Pool)
local Theme = require(ReplicatedStorage.Shared.Config.Theme)
local VFXConfig = require(ReplicatedStorage.Shared.Config.VFXConfig)

local VFXController = {}

local quality = VFXConfig.Quality.High
local impactPool, slashPool, ringPool, numberPool, glintPool
local container: Folder
local HIDDEN = CFrame.new(0, -10000, 0)

-- Per-attack slash styling: roll (degrees around the forward axis), width, colour.
local SLASH_STYLES = {
	M1_1 = { roll = -12, width = 8 },
	M1_2 = { roll = 192, width = 8 },
	M1_3 = { roll = 80, width = 7 },
	M1_4 = { roll = 0, width = 12, heavy = true },
	Launcher = { roll = 100, width = 8, heavy = true },
	AirSlam = { roll = 90, width = 9, heavy = true },
	DashStrike = { roll = 0, width = 10 },
	Heavy = { roll = 75, width = 11, heavy = true },
	Counter = { roll = 20, width = 11, heavy = true },
	IC_Cleave1 = { roll = -12, width = 15, heavy = true },
	IC_Cleave2 = { roll = 192, width = 15, heavy = true },
	IC_Cleave3 = { roll = 80, width = 17, heavy = true },
}

local function count(n: number): number
	return math.max(1, math.floor(n * quality.ParticleScale + 0.5))
end

local function makeEmitter(name: string, texture: string): ParticleEmitter
	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = name
	emitter.Texture = texture
	emitter.Enabled = false
	emitter.LightEmission = 1
	emitter.LockedToPart = false
	return emitter
end

local function newImpact(): Attachment
	local attachment = Instance.new("Attachment")
	attachment.Name = "Impact"

	local sparks = makeEmitter("Sparks", VFXConfig.SparkTexture)
	sparks.Lifetime = NumberRange.new(0.15, 0.3)
	sparks.Speed = NumberRange.new(25, 45)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Drag = 8
	sparks.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 0) })
	sparks.Parent = attachment

	local flash = makeEmitter("Flash", VFXConfig.SparkTexture)
	flash.Lifetime = NumberRange.new(0.08, 0.12)
	flash.Speed = NumberRange.new(0)
	flash.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 3), NumberSequenceKeypoint.new(1, 5) })
	flash.Transparency =
		NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 1) })
	flash.Parent = attachment

	local dust = makeEmitter("Dust", VFXConfig.SmokeTexture)
	dust.LightEmission = 0
	dust.Color = ColorSequence.new(Color3.fromRGB(200, 190, 170))
	dust.Lifetime = NumberRange.new(0.4, 0.7)
	dust.Speed = NumberRange.new(6, 14)
	dust.SpreadAngle = Vector2.new(80, 10)
	dust.Drag = 4
	dust.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.2), NumberSequenceKeypoint.new(1, 3) })
	dust.Transparency =
		NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 1) })
	dust.Parent = attachment

	attachment.Parent = workspace.Terrain
	return attachment
end

local function newEffectPart(name: string, shape: Enum.PartType?): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.Transparency = 1
	part.CFrame = HIDDEN
	if shape then
		part.Shape = shape
	end
	part.Parent = container
	return part
end

local function newDamageNumber()
	local attachment = Instance.new("Attachment")
	attachment.Name = "DamageNumber"
	attachment.Parent = workspace.Terrain

	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromOffset(120, 40)
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.MaxDistance = 120
	gui.Enabled = false
	gui.Adornee = attachment

	local label = Instance.new("TextLabel")
	label.Name = "Label"
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Theme.FontDisplay
	label.TextScaled = true
	label.TextStrokeTransparency = 0.3
	label.TextStrokeColor3 = Color3.fromRGB(10, 14, 24)
	label.Parent = gui

	local scale = Instance.new("UIScale")
	scale.Parent = label

	gui.Parent = attachment
	return { attachment = attachment, gui = gui, label = label, scale = scale }
end

-- Public API ------------------------------------------------------------

function VFXController:Impact(position: Vector3, color: Color3?, strength: number?)
	local power = strength or 1
	local impact = impactPool:Get()
	impact.WorldPosition = position
	local sparks = impact.Sparks :: ParticleEmitter
	local flash = impact.Flash :: ParticleEmitter
	sparks.Color = ColorSequence.new(color or VFXConfig.SlashColor)
	flash.Color = ColorSequence.new(color or VFXConfig.SlashColor)
	sparks:Emit(count(10 * power))
	flash:Emit(1)
	task.delay(0.8, impactPool.Release, impactPool, impact)
end

function VFXController:Dust(position: Vector3, amount: number?)
	local impact = impactPool:Get()
	impact.WorldPosition = position
	local dust = impact.Dust :: ParticleEmitter
	dust:Emit(count(amount or 6))
	task.delay(1, impactPool.Release, impactPool, impact)
end

function VFXController:Slash(root: BasePart, attackId: string)
	local style = SLASH_STYLES[attackId]
	if not style then
		return
	end
	local part = slashPool:Get()
	local color = if style.heavy then VFXConfig.HeavySlashColor else VFXConfig.SlashColor
	part.Color = color
	part.Size = Vector3.new(style.width * 0.6, 0.12, 0.5)
	part.CFrame = root.CFrame * CFrame.new(0, 0.6, -3.2) * CFrame.Angles(0, 0, math.rad(style.roll))
	part.Transparency = 0.05
	local tween =
		TweenService:Create(part, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(style.width, 0.04, 1.6),
			Transparency = 1,
		})
	tween:Play()
	tween.Completed:Once(function()
		part.CFrame = HIDDEN
		slashPool:Release(part)
	end)
end

function VFXController:Ring(position: Vector3, diameter: number, color: Color3?)
	local ring = ringPool:Get()
	ring.Color = color or VFXConfig.SlashColor
	ring.Size = Vector3.new(0.2, 2, 2)
	ring.CFrame = CFrame.new(position) * CFrame.Angles(0, 0, math.rad(90))
	ring.Transparency = 0.2
	local tween =
		TweenService:Create(ring, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(0.05, diameter, diameter),
			Transparency = 1,
		})
	tween:Play()
	tween.Completed:Once(function()
		ring.CFrame = HIDDEN
		ringPool:Release(ring)
	end)
end

function VFXController:DamageNumber(position: Vector3, text: string, color: Color3, big: boolean?)
	local entry = numberPool:Get()
	local offset = Vector3.new((math.random() - 0.5) * 2, 2.5 + math.random(), (math.random() - 0.5) * 2)
	entry.attachment.WorldPosition = position + offset
	entry.label.Text = text
	entry.label.TextColor3 = color
	entry.label.TextTransparency = 0
	entry.label.TextStrokeTransparency = 0.3
	entry.scale.Scale = if big then 1.6 else 1.15
	entry.gui.Enabled = true

	TweenService
		:Create(
			entry.scale,
			TweenInfo.new(0.12, Enum.EasingStyle.Back),
			{ Scale = if big then 1.15 else 0.85 }
		)
		:Play()
	local rise = TweenService:Create(entry.attachment, TweenInfo.new(0.7, Enum.EasingStyle.Quad), {
		WorldPosition = entry.attachment.WorldPosition + Vector3.new(0, 2, 0),
	})
	rise:Play()
	task.delay(0.35, function()
		TweenService
			:Create(entry.label, TweenInfo.new(0.35), { TextTransparency = 1, TextStrokeTransparency = 1 })
			:Play()
	end)
	task.delay(0.75, function()
		entry.gui.Enabled = false
		numberPool:Release(entry)
	end)
end

-- Enable the weapon trail on a character for a short window.
function VFXController:Trail(model: Model?, duration: number)
	local weapon = model and model:FindFirstChild("Weapon")
	local blade = weapon and weapon:FindFirstChild("Blade")
	local trail = blade and blade:FindFirstChild("SwingTrail")
	if not trail or not trail:IsA("Trail") then
		return
	end
	trail.Enabled = true
	local stamp = os.clock() + duration
	trail:SetAttribute("OffAt", stamp)
	task.delay(duration, function()
		if trail.Parent and trail:GetAttribute("OffAt") == stamp then
			trail.Enabled = false
		end
	end)
end

-- Warning glint on an enemy's weapon (or head) during a readable windup.
-- Gold = can be blocked / parried. Red = guard break: dodge it.
function VFXController:Glint(model: Model, unblockable: boolean?)
	local weapon = model:FindFirstChild("Weapon")
	local anchor = (weapon and weapon:FindFirstChild("Blade")) or model:FindFirstChild("Head")
	if not anchor or not anchor:IsA("BasePart") then
		return
	end
	local glint = glintPool:Get()
	glint.Color = if unblockable then Color3.fromRGB(255, 60, 50) else Color3.fromRGB(255, 226, 140)
	glint.Size = Vector3.new(0.3, 0.3, 0.3)
	glint.Transparency = 0
	glint.CFrame = anchor.CFrame
	local tween =
		TweenService:Create(glint, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(2.4, 2.4, 2.4),
			Transparency = 1,
		})
	tween:Play()
	tween.Completed:Once(function()
		glint.CFrame = HIDDEN
		glintPool:Release(glint)
	end)
end

-- Ground shockwave where a shaped attack landed.
function VFXController:Shockwave(position: Vector3, radius: number, color: Color3?)
	self:Ring(position + Vector3.new(0, 0.3, 0), radius * 2, color or VFXConfig.HeavySlashColor)
	self:Dust(position, 10)
	self:Impact(position + Vector3.new(0, 1, 0), color or VFXConfig.HeavySlashColor, 1.5)
end

function VFXController:GetShakeScale(): number
	return quality.Shake
end

function VFXController:Init()
	local settings = UserSettings():GetService("UserGameSettings")
	local lowGraphics = settings.SavedQualityLevel.Value > 0 and settings.SavedQualityLevel.Value <= 3
	if (UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled) or lowGraphics then
		quality = VFXConfig.Quality.Low
	end

	container = Instance.new("Folder")
	container.Name = "ClientVFX"
	container.Parent = workspace

	impactPool = Pool.new(newImpact, nil, VFXConfig.ImpactPoolSize)
	slashPool = Pool.new(function()
		return newEffectPart("Slash")
	end, nil, VFXConfig.SlashPoolSize)
	ringPool = Pool.new(function()
		return newEffectPart("Ring", Enum.PartType.Cylinder)
	end, nil, 4)
	numberPool = Pool.new(newDamageNumber, nil, VFXConfig.DamageNumberPoolSize)
	glintPool = Pool.new(function()
		return newEffectPart("Glint", Enum.PartType.Ball)
	end, nil, 4)
end

function VFXController:Start() end

return VFXController
