--[[
	NPCFactory
	Builds R15 humanoid rigs on the server without any uploaded assets, using
	Players:CreateHumanoidModelFromDescription with a default description.
	If ServerStorage.Assets.EnemyModels has a model with the requested name it
	is cloned instead, so artists can drop real models in later.
]]

local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")

local NPCFactory = {}

export type RigOptions = {
	Name: string,
	TemplateName: string?, -- name inside ServerStorage.Assets.EnemyModels
	Scale: number?,
	SkinColor: Color3?,
	ShirtColor: Color3?,
	PantsColor: Color3?,
	WalkSpeed: number?,
	MaxHealth: number?,
	ShowNameplate: boolean?,
	ShowHealth: boolean?, -- default true; friendly NPCs hide the bar
	Title: string?,
}

local function fromTemplate(templateName: string?): Model?
	if not templateName then
		return nil
	end
	local assets = ServerStorage:FindFirstChild("Assets")
	local folder = assets and assets:FindFirstChild("EnemyModels")
	local template = folder and folder:FindFirstChild(templateName)
	if template and template:IsA("Model") and template:FindFirstChildOfClass("Humanoid") then
		return template:Clone()
	end
	return nil
end

local function fromDescription(options: RigOptions): Model?
	local description = Instance.new("HumanoidDescription")
	local skin = options.SkinColor or Color3.fromRGB(204, 142, 105)
	description.HeadColor = skin
	description.LeftArmColor = skin
	description.RightArmColor = skin
	description.TorsoColor = options.ShirtColor or Color3.fromRGB(110, 40, 40)
	description.LeftLegColor = options.PantsColor or Color3.fromRGB(40, 40, 52)
	description.RightLegColor = options.PantsColor or Color3.fromRGB(40, 40, 52)

	local ok, result = pcall(function()
		return Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
	end)
	if not ok then
		warn("[NPCFactory] could not build rig:", result)
		return nil
	end
	return result
end

local function addNameplate(model: Model, humanoid: Humanoid, title: string?, showHealth: boolean)
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None

	local head = model:FindFirstChild("Head")
	if not head then
		return
	end
	local gui = Instance.new("BillboardGui")
	gui.Name = "Nameplate"
	gui.Size = UDim2.fromOffset(160, 34)
	gui.StudsOffsetWorldSpace = Vector3.new(0, 2.6, 0)
	gui.MaxDistance = 70
	gui.AlwaysOnTop = false
	gui.LightInfluence = 0

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.new(1, 0, 0, 16)
	label.Font = Enum.Font.GothamBold
	label.TextSize = 14
	label.TextColor3 = Color3.fromRGB(238, 240, 245)
	label.TextStrokeTransparency = 0.5
	label.Text = if title then `{model.Name}  <font color="#DEB252">{title}</font>` else model.Name
	label.RichText = true
	label.Parent = gui

	if not showHealth then
		gui.Parent = head
		return
	end

	local back = Instance.new("Frame")
	back.Name = "HealthBack"
	back.Position = UDim2.fromOffset(20, 20)
	back.Size = UDim2.new(1, -40, 0, 6)
	back.BackgroundColor3 = Color3.fromRGB(12, 22, 38)
	back.BorderSizePixel = 0
	back.Parent = gui

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = Color3.fromRGB(214, 64, 70)
	fill.BorderSizePixel = 0
	fill.Parent = back

	humanoid.HealthChanged:Connect(function(health)
		fill.Size = UDim2.fromScale(math.clamp(health / math.max(humanoid.MaxHealth, 1), 0, 1), 1)
	end)
	gui.Parent = head
end

function NPCFactory.Create(options: RigOptions): Model?
	local model = fromTemplate(options.TemplateName) or fromDescription(options)
	if not model then
		return nil
	end
	model.Name = options.Name

	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	if options.Scale and options.Scale ~= 1 then
		model:ScaleTo(options.Scale)
	end
	humanoid.MaxHealth = options.MaxHealth or 100
	humanoid.Health = humanoid.MaxHealth
	humanoid.WalkSpeed = options.WalkSpeed or 14
	humanoid.BreakJointsOnDeath = false

	-- Whole model streams together so clients never see half an enemy.
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic

	if options.ShowNameplate ~= false then
		addNameplate(model, humanoid, options.Title, options.ShowHealth ~= false)
	end
	return model
end

-- Call after parenting to workspace: the server simulates NPC physics.
function NPCFactory.TakeOwnership(model: Model)
	local root = model:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") and root:CanSetNetworkOwnership() then
		root:SetNetworkOwner(nil)
	end
end

return NPCFactory
