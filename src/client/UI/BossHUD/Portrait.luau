--[[
	BossHUD/Portrait
	BossPortrait
	  Backplate          steel/navy plate behind the picture
	  PortraitImage      ImageLabel, used when the boss has a portrait asset
	                     (attribute BossPortrait = "rbxassetid://...")
	  PortraitViewport   otherwise: a live 3D head-and-shoulders render of
	                     the boss's own rig (a clone in a ViewportFrame)
	  Monogram           last resort: the boss's initial
	  Shade              bottom vignette
	  PortraitFrame      gold + silver double frame, corner brackets, studs
	  DefeatStamp        "DEFEATED" stamp for the defeat animation
	  LevelBadge         "LV 18" plaque on top of the frame
]]

local Kit = require(script.Parent.Kit)
local Style = require(game:GetService("ReplicatedStorage").Shared.Config.BossHUDConfig)

local C = Style.Colors
local create = Kit.create

local Portrait = {}
Portrait.__index = Portrait

export type Portrait = typeof(setmetatable(
	{} :: {
		Root: Frame,
		LevelBadge: Frame,
		levelText: TextLabel,
		image: ImageLabel,
		viewport: ViewportFrame,
		camera: Camera,
		monogram: TextLabel,
		cover: Frame,
		stamp: TextLabel,
		stampScale: UIScale,
		popScale: UIScale,
		ring: UIStroke,
		clone: Model?,
	},
	Portrait
))

local INSET = 7 -- px between the frame edge and the picture

function Portrait.new(parent: Instance): Portrait
	local root = create("Frame", {
		Name = "BossPortrait",
		BackgroundTransparency = 1,
		Parent = parent,
	})
	local popScale = create("UIScale", { Name = "PopScale", Parent = root })

	-- Picture area ---------------------------------------------------------
	local plate = create("Frame", {
		Name = "Backplate",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = C.Panel,
		BorderSizePixel = 0,
		Parent = root,
	}, {
		Kit.corner(3),
		Kit.gradient({ { 0, C.PanelLight }, { 0.6, C.Panel }, { 1, Color3.new(0, 0, 0) } }, 90),
	})
	local picture = UDim2.new(1, -INSET * 2, 1, -INSET * 2)
	local image = create("ImageLabel", {
		Name = "PortraitImage",
		Position = UDim2.fromOffset(INSET, INSET),
		Size = picture,
		BackgroundTransparency = 1,
		ScaleType = Enum.ScaleType.Crop,
		Image = "",
		Visible = false,
		ZIndex = 2,
		Parent = plate,
	})
	local viewport = create("ViewportFrame", {
		Name = "PortraitViewport",
		Position = UDim2.fromOffset(INSET, INSET),
		Size = picture,
		BackgroundTransparency = 1,
		Ambient = Color3.fromRGB(110, 112, 130),
		LightColor = Color3.fromRGB(255, 236, 210),
		LightDirection = Vector3.new(-0.5, -0.6, -1),
		Visible = false,
		ZIndex = 2,
		Parent = plate,
	})
	local camera = create("Camera", { FieldOfView = 30, Parent = viewport })
	viewport.CurrentCamera = camera
	local monogram = Kit.label({
		Name = "Monogram",
		Position = UDim2.fromOffset(INSET, INSET),
		Size = picture,
		Text = "",
		TextScaled = true,
		TextColor3 = C.GoldBright,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 2,
		Parent = plate,
	}, { Kit.goldGradient() })
	Kit.face(monogram, Style.Fonts.Name, Enum.FontWeight.Bold)
	create("UIPadding", {
		PaddingTop = UDim.new(0.15, 0),
		PaddingBottom = UDim.new(0.15, 0),
		Parent = monogram,
	})
	create("Frame", {
		Name = "Shade",
		Position = UDim2.fromOffset(INSET, INSET),
		Size = picture,
		BackgroundColor3 = Color3.new(0, 0, 0),
		BorderSizePixel = 0,
		ZIndex = 3,
		Parent = plate,
	}, {
		create(
			"UIGradient",
			{ Rotation = 90, Transparency = Kit.fade({ { 0, 1 }, { 0.6, 0.85 }, { 1, 0.25 } }) }
		),
	})
	-- Covers the picture before the reveal; animates itself.
	local cover = create("Frame", {
		Name = "RevealCover",
		Position = UDim2.fromOffset(INSET, INSET),
		Size = picture,
		BackgroundColor3 = C.Panel,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 4,
		Parent = plate,
	})
	cover:SetAttribute("NoFade", true)

	-- Ornamental frame -----------------------------------------------------
	local frame = create("Frame", {
		Name = "PortraitFrame",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 5,
		Parent = root,
	})
	local outer = Kit.stroke(C.Gold, 3, 0)
	outer.Parent = frame
	Kit.goldGradient(45).Parent = outer
	create("Frame", {
		Name = "InnerFrame",
		Position = UDim2.fromOffset(INSET - 3, INSET - 3),
		Size = UDim2.new(1, -(INSET - 3) * 2, 1, -(INSET - 3) * 2),
		BackgroundTransparency = 1,
		ZIndex = 5,
		Parent = frame,
	}, { Kit.stroke(C.Silver, 1.5, 0.1) })
	-- Phase-change ring flash (animates itself).
	local ringHolder = create("Frame", {
		Name = "PulseRing",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 5,
		Parent = frame,
	})
	ringHolder:SetAttribute("NoFade", true)
	local ring = Kit.stroke(C.GoldBright, 6, 1)
	ring.Parent = ringHolder
	Kit.cornerBrackets(frame, 20, 3, 3)
	for _, stud in { { 0.5, 0 }, { 0.5, 1 }, { 0, 0.5 }, { 1, 0.5 } } do
		Kit.diamond({
			Name = "Stud",
			Size = 9,
			Position = UDim2.fromScale(stud[1], stud[2]),
			ZIndex = 7,
			Parent = frame,
		}, C.Silver, C.SilverDark)
	end
	Kit.diamond({
		Name = "Crest",
		Size = 15,
		Position = UDim2.new(0.5, 0, 1, 0),
		ZIndex = 8,
		Parent = frame,
	}, C.Gold)

	-- Defeat stamp (hidden until the boss falls).
	local stamp = Kit.label({
		Name = "DefeatStamp",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.55),
		Size = UDim2.fromScale(1.1, 0.26),
		Rotation = -14,
		Text = "DEFEATED",
		TextScaled = true,
		TextColor3 = C.Defeat,
		TextStrokeColor3 = Color3.new(0, 0, 0),
		TextStrokeTransparency = 0.2,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
		ZIndex = 9,
		Parent = root,
	})
	Kit.face(stamp, Style.Fonts.Name, Enum.FontWeight.Bold)
	stamp:SetAttribute("NoFade", true)
	local stampScale = create("UIScale", { Parent = stamp })

	-- Level badge ----------------------------------------------------------
	local badge = create("Frame", {
		Name = "LevelBadge",
		AnchorPoint = Vector2.new(0.5, 0),
		BackgroundColor3 = C.SteelDark,
		BorderSizePixel = 0,
		ZIndex = 10,
		Parent = root,
	}, { Kit.corner(4), Kit.steelGradient() })
	local badgeStroke = Kit.stroke(C.Gold, 1.5, 0)
	badgeStroke.Parent = badge
	Kit.goldGradient().Parent = badgeStroke
	for _, side in { 0, 1 } do
		Kit.diamond({
			Name = "Tip",
			Size = 8,
			Position = UDim2.fromScale(side, 0.5),
			ZIndex = 11,
			Parent = badge,
		}, C.GoldBright)
	end
	local levelText = Kit.label({
		Name = "Level",
		Size = UDim2.fromScale(1, 1),
		Text = "",
		RichText = true,
		TextScaled = true,
		TextColor3 = C.Text,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 11,
		Parent = badge,
	})
	Kit.face(levelText, Style.Fonts.Number, Enum.FontWeight.Bold)
	create("UIPadding", {
		PaddingTop = UDim.new(0.16, 0),
		PaddingBottom = UDim.new(0.16, 0),
		Parent = levelText,
	})

	local self = setmetatable({
		Root = root,
		LevelBadge = badge,
		levelText = levelText,
		image = image,
		viewport = viewport,
		camera = camera,
		monogram = monogram,
		cover = cover,
		stamp = stamp,
		stampScale = stampScale,
		popScale = popScale,
		ring = ring,
		clone = nil,
	}, Portrait)
	return self
end

-- v: BossHUDConfig.Variants entry.
function Portrait.SetVariant(self: Portrait, v: any)
	local x, y, size = v.Portrait[1], v.Portrait[2], v.Portrait[3]
	self.Root.Position = UDim2.fromOffset(x, y)
	self.Root.Size = UDim2.fromOffset(size, size)
	local cx, by, bw, bh = v.LevelBadge[1], v.LevelBadge[2], v.LevelBadge[3], v.LevelBadge[4]
	self.LevelBadge.Position = UDim2.fromOffset(cx - x, by - y)
	self.LevelBadge.Size = UDim2.fromOffset(bw, bh)
end

function Portrait.SetLevel(self: Portrait, level: number?)
	self.LevelBadge.Visible = level ~= nil
	if level then
		self.levelText.Text = `<font color="#C9A052" size="11">LV</font> {math.floor(level)}`
	end
end

local STRIP = {
	"BaseScript",
	"Sound",
	"ParticleEmitter",
	"Trail",
	"Beam",
	"BillboardGui",
	"SurfaceGui",
	"ForceField",
	"Light",
	"Highlight",
	"Fire",
	"Smoke",
	"Sparkles",
}

local function cloneForPortrait(model: Model): Model?
	local ok, result = pcall(function()
		local archivable = model.Archivable
		model.Archivable = true
		local copy = model:Clone()
		model.Archivable = archivable
		return copy
	end)
	if not ok or not result then
		return nil
	end
	local copy = result :: Model
	for _, item in copy:GetDescendants() do
		for _, className in STRIP do
			if item:IsA(className) then
				item:Destroy()
				break
			end
		end
	end
	for _, item in copy:GetDescendants() do
		if item:IsA("BasePart") then
			item.Anchored = true
		elseif item:IsA("Humanoid") then
			item.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		end
	end
	return copy
end

function Portrait._clearClone(self: Portrait)
	if self.clone then
		self.clone:Destroy()
		self.clone = nil
	end
end

-- Picks the best available picture: asset image, live render, initial.
function Portrait.SetSubject(self: Portrait, model: Model?, imageId: string?, displayName: string)
	self:_clearClone()
	self.image.Visible = false
	self.viewport.Visible = false
	self.monogram.Visible = false
	self.image.ImageColor3 = Color3.new(1, 1, 1)
	self.viewport.ImageColor3 = Color3.new(1, 1, 1)

	if imageId and imageId ~= "" then
		self.image.Image = imageId
		self.image.Visible = true
		return
	end
	local head = model and model:FindFirstChild("Head")
	if model and head and head:IsA("BasePart") then
		local copy = cloneForPortrait(model)
		local copyHead = copy and copy:FindFirstChild("Head")
		if copy and copyHead and copyHead:IsA("BasePart") then
			copy.Parent = self.viewport
			self.clone = copy
			local unit = copyHead.Size.Y
			local look = copyHead.CFrame.LookVector
			local right = copyHead.CFrame.RightVector
			local target = copyHead.Position - Vector3.new(0, unit * 0.45, 0)
			local eye = target + look * unit * 5.2 + right * unit * 1.1 + Vector3.new(0, unit * 0.5, 0)
			self.camera.CFrame = CFrame.lookAt(eye, target)
			self.viewport.Visible = true
			return
		end
	end
	local initial = displayName:gsub("^[Tt][Hh][Ee]%s+", ""):sub(1, 1)
	self.monogram.Text = string.upper(initial)
	self.monogram.Visible = true
end

-- Entrance: picture fades up from dark while the frame scales in.
function Portrait.Reveal(self: Portrait, duration: number)
	self.stamp.Visible = false
	self.popScale.Scale = 0.72
	self.cover.BackgroundTransparency = 0
	Kit.tween(self.popScale, Kit.info(duration, Enum.EasingStyle.Back), { Scale = 1 })
	Kit.tween(self.cover, Kit.info(duration * 1.4, Enum.EasingStyle.Sine, nil, duration * 0.3), {
		BackgroundTransparency = 1,
	})
end

-- Phase change / heavy event: bright ring bursts off the frame.
function Portrait.Pulse(self: Portrait, color: Color3)
	self.ring.Color = color
	self.ring.Thickness = 2
	self.ring.Transparency = 0
	Kit.tween(self.ring, Kit.info(0.7), { Thickness = 14, Transparency = 1 })
	self.popScale.Scale = 1.08
	Kit.tween(self.popScale, Kit.info(0.45, Enum.EasingStyle.Back), { Scale = 1 })
end

-- Defeat: picture drains to grey and darkens, the stamp slams on.
function Portrait.Defeat(self: Portrait, duration: number)
	local grey = Color3.fromRGB(120, 120, 120)
	Kit.tween(self.image, Kit.info(duration * 0.5), { ImageColor3 = grey })
	Kit.tween(self.viewport, Kit.info(duration * 0.5), { ImageColor3 = grey })
	Kit.tween(self.monogram, Kit.info(duration * 0.5), { TextColor3 = grey })
	Kit.tween(self.cover, Kit.info(duration * 0.5), { BackgroundTransparency = 0.45 })
	task.delay(duration * 0.3, function()
		self.stamp.Visible = true
		self.stamp.TextTransparency = 1
		self.stampScale.Scale = 2.2
		Kit.tween(
			self.stampScale,
			Kit.info(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
			{ Scale = 1 }
		)
		Kit.tween(self.stamp, Kit.info(0.18), { TextTransparency = 0 })
	end)
end

function Portrait.Reset(self: Portrait)
	self.stamp.Visible = false
	self.cover.BackgroundTransparency = 1
	self.ring.Transparency = 1
	self.popScale.Scale = 1
	self.monogram.TextColor3 = C.GoldBright
end

function Portrait.Destroy(self: Portrait)
	self:_clearClone()
	self.Root:Destroy()
end

return Portrait
