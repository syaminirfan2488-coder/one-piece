--[[
	Builds the fake DataModel for tools/server-sim: services, the Rojo tree
	(src/shared, src/server as ModuleScripts), remotes, players and the
	per-frame humanoid movement step.
]]

return function(E, repoRoot, fileList, options)
	options = options or {}
	local W = {}
	W.client = options.client == true
	local props = E.props
	local isA = E.isA
	local newInstance = E.newInstance
	local v3 = E.v3

	-- Extra classes --------------------------------------------------------
	local Classes = E.Classes
	for _, name in
		{
			"Players",
			"CollectionService",
			"Debris",
			"HttpService",
			"RunService",
			"ServerStorage",
			"ReplicatedStorage",
			"ServerScriptService",
			"Lighting",
			"StarterPlayer",
			"StarterPlayerScripts",
			"StarterGui",
			"SoundService",
			"DataStoreService",
			"TweenService",
			"ProximityPromptService",
			"PhysicsService",
			"MarketplaceService",
			"TextService",
			"ForceField",
			"BloomEffect",
			"SunRaysEffect",
			"ColorCorrectionEffect",
			"Sky",
			"Clouds",
		}
	do
		Classes[name] = Classes[name] or "Instance"
	end

	-- DataModel + services -------------------------------------------------
	local game = newInstance("DataModel")
	props(game).Name = "Game"
	props(game).JobId = ""
	props(game).PlaceId = 0
	props(game).GameId = 0
	props(game).PlaceVersion = 1
	local services = {}
	local function service(name)
		local s = services[name]
		if not s then
			local known = Classes[name] or (E.api and E.api.classes[name])
			s = newInstance(if known then name else "Folder")
			props(s).Name = name
			s.Parent = game
			services[name] = s
		end
		return s
	end
	local M = E.methods
	function M.GetService(self, name)
		if W.userSettings and self == W.userSettings then
			return W.userGameSettings
		end
		assert(self == game, "GetService on non-DataModel")
		if E.api then
			local cls = E.api.classes[name]
			assert(cls, `'{name}' is not a valid Service name`)
		end
		return service(name)
	end
	M.FindService = M.GetService
	function M.BindToClose(self, fn)
		W.closeHandlers = W.closeHandlers or {}
		table.insert(W.closeHandlers, fn)
	end
	_G.game = game
	rawset(_G, "game", game)

	local workspaceInst = newInstance("Workspace")
	props(workspaceInst).Name = "Workspace"
	workspaceInst.Parent = game
	services.Workspace = workspaceInst
	E.workspaceRoot = workspaceInst
	rawset(_G, "workspace", workspaceInst)
	rawset(_G, "Workspace", workspaceInst)
	props(workspaceInst).Gravity = 196.2
	props(workspaceInst).StreamingEnabled = true
	local terrain = newInstance("Terrain")
	props(terrain).Name = "Terrain"
	props(terrain).Anchored = true
	terrain.Parent = workspaceInst
	E.terrain = terrain
	props(workspaceInst).Terrain = terrain
	props(workspaceInst).CurrentCamera = nil

	function M.Raycast(self, origin, direction, params)
		assert(self == workspaceInst, "Raycast on non-Workspace")
		assert(typeof(origin) == "Vector3" and typeof(direction) == "Vector3", "Raycast expects Vector3s")
		return E.raycast(origin, direction, params)
	end
	function M.GetPartBoundsInBox(self, cframe, size, params)
		assert(typeof(cframe) == "CFrame" and typeof(size) == "Vector3", "GetPartBoundsInBox args")
		return E.partsInBox(cframe, size, params)
	end
	function M.GetPartBoundsInRadius(self, position, radius, params)
		assert(typeof(position) == "Vector3" and type(radius) == "number", "GetPartBoundsInRadius args")
		return E.partsInRadius(position, radius, params)
	end
	function M.GetPartsInPart(self, part, params)
		return E.partsInBox(props(part).CFrame, props(part).Size, params)
	end
	W.serverTimeOffset = 1000
	function M.GetServerTimeNow(self)
		return E.now() + W.serverTimeOffset
	end

	-- Client-only services ---------------------------------------------------
	function W.installClient(service, M)
		local v2 = Vector2.new
		local camera = newInstance("Camera")
		props(camera).Name = "Camera"
		props(camera).ViewportSize = v2(1920, 1080)
		props(camera).FieldOfView = 70
		props(camera).CFrame = CFrame.new(0, 20, 20)
		props(camera).Focus = CFrame.new()
		props(camera).CameraType = E.enum("CameraType", "Custom")
		camera.Parent = workspaceInst
		props(workspaceInst).CurrentCamera = camera
		W.camera = camera
		function M.WorldToViewportPoint(self, point)
			return v3(960, 540, 10), true
		end
		M.WorldToScreenPoint = M.WorldToViewportPoint
		function M.ViewportPointToRay(self, x, y)
			local c = props(self).CFrame
			return { Origin = c.p, Direction = c.LookVector * 1 }
		end
		M.ScreenPointToRay = M.ViewportPointToRay

		local uis = service("UserInputService")
		props(uis).TouchEnabled = false
		props(uis).KeyboardEnabled = true
		props(uis).MouseEnabled = true
		props(uis).GamepadEnabled = false
		props(uis).MouseBehavior = E.enum("MouseBehavior", "Default")
		props(uis).MouseIconEnabled = true
		function M.GetLastInputType()
			return E.enum("UserInputType", "MouseMovement")
		end
		function M.GetMouseLocation()
			return v2(960, 540)
		end
		function M.IsKeyDown()
			return false
		end
		function M.IsMouseButtonPressed()
			return false
		end
		function M.GetFocusedTextBox()
			return nil
		end
		function M.GetConnectedGamepads()
			return {}
		end
		W.uis = uis

		local guiService = service("GuiService")
		function M.GetGuiInset()
			return v2(0, 58), v2(0, 0)
		end
		props(guiService).TopbarInset = Rect.new(0, 0, 1920, 58)
		local starterGui = service("StarterGui")
		function M.SetCore() end
		function M.SetCoreGuiEnabled() end
		function M.GetCore()
			return nil
		end

		local tweenService = service("TweenService")
		function M.Create(self, instance, info, goals)
			assert(self == tweenService, "Create on non-TweenService")
			assert(typeof(instance) == "Instance", "TweenService:Create needs an Instance")
			assert(typeof(info) == "TweenInfo", "TweenService:Create needs a TweenInfo")
			assert(type(goals) == "table", "TweenService:Create needs a goal table")
			local tween = newInstance("Tween")
			rawset(tween, "__target", instance)
			rawset(tween, "__goals", goals)
			rawset(tween, "__duration", info.args[1] or 1)
			return tween
		end
		function M.Play(self)
			local goals = rawget(self, "__goals")
			if goals then
				local target = rawget(self, "__target")
				for key, value in goals do
					target[key] = value -- strict mode validates the property and type
				end
				local completed = E.event(self, "Completed")
				task.delay(rawget(self, "__duration"), function()
					completed:Fire(E.enum("PlaybackState", "Completed"))
				end)
			end
		end
		function M.Cancel() end
		function M.Pause() end
		function M.Stop() end
		function M.Resume() end

		local settingsRoot = newInstance("UserSettings")
		local gameSettings = newInstance("UserGameSettings")
		props(gameSettings).SavedQualityLevel = E.enum("SavedQualitySetting", "Automatic")
		W.userSettings = settingsRoot
		W.userGameSettings = gameSettings
		rawset(_G, "UserSettings", function()
			return settingsRoot
		end)
		rawset(_G, "settings", function()
			return settingsRoot
		end)

		-- GUI geometry getters (enough for layout code to read sizes).
		local getters = E.getters
		local function absSize(inst)
			local p = props(inst)
			if isA(p.ClassName, "LayerCollector") or p.ClassName == "PlayerGui" then
				return props(camera).ViewportSize
			end
			local parent = p.Parent
			local parentSize = if parent and (isA(props(parent).ClassName, "GuiBase2d"))
				then absSize(parent)
				else props(camera).ViewportSize
			local size = p.Size
			if typeof(size) ~= "UDim2" then
				return v2(0, 0)
			end
			return v2(
				parentSize.X * size.X.Scale + size.X.Offset,
				parentSize.Y * size.Y.Scale + size.Y.Offset
			)
		end
		getters.AbsoluteSize = function(self, className)
			if isA(className, "GuiBase2d") then
				return absSize(self), true
			end
			return nil, false
		end
		getters.AbsolutePosition = function(self, className)
			if isA(className, "GuiBase2d") then
				return v2(0, 0), true
			end
			return nil, false
		end
		getters.TextBounds = function(self, className)
			if isA(className, "GuiObject") then
				return v2(80, 18), true
			end
			return nil, false
		end
		getters.AbsoluteContentSize = function(self, className)
			return v2(100, 100), isA(className, "UIGridStyleLayout")
		end
	end

	-- Players ----------------------------------------------------------------
	local Players = service("Players")
	props(Players).RespawnTime = 4
	props(Players).CharacterAutoLoads = true
	props(Players).MaxPlayers = 12
	function M.GetPlayers(self)
		if self ~= Players then
			error("GetPlayers on non-Players", 2)
		end
		local result = {}
		for _, child in self:GetChildren() do
			if props(child).ClassName == "Player" then
				table.insert(result, child)
			end
		end
		return result
	end
	function M.GetPlayerFromCharacter(self, character)
		for _, player in Players:GetPlayers() do
			if props(player).Character == character then
				return player
			end
		end
		return nil
	end
	function M.GetPlayerByUserId(self, id)
		for _, player in Players:GetPlayers() do
			if props(player).UserId == id then
				return player
			end
		end
		return nil
	end

	W.humanoids = {}
	-- R15 limb layout relative to the HumanoidRootPart (studs).
	local LIMBS = {
		{ "LowerTorso", v3(2, 0.4, 1), v3(0, -0.8, 0) },
		{ "UpperTorso", v3(2, 1.6, 1), v3(0, 0.2, 0) },
		{ "Head", v3(1.2, 1.2, 1.2), v3(0, 1.6, 0) },
		{ "LeftUpperArm", v3(1, 1.2, 1), v3(-1.5, 0.4, 0) },
		{ "LeftLowerArm", v3(1, 1, 1), v3(-1.5, -0.6, 0) },
		{ "LeftHand", v3(1, 0.4, 1), v3(-1.5, -1.3, 0) },
		{ "RightUpperArm", v3(1, 1.2, 1), v3(1.5, 0.4, 0) },
		{ "RightLowerArm", v3(1, 1, 1), v3(1.5, -0.6, 0) },
		{ "RightHand", v3(1, 0.4, 1), v3(1.5, -1.3, 0) },
		{ "LeftUpperLeg", v3(1, 1.2, 1), v3(-0.5, -1.6, 0) },
		{ "LeftLowerLeg", v3(1, 1, 1), v3(-0.5, -2.6, 0) },
		{ "LeftFoot", v3(1, 0.4, 1), v3(-0.5, -3.3, 0) },
		{ "RightUpperLeg", v3(1, 1.2, 1), v3(0.5, -1.6, 0) },
		{ "RightLowerLeg", v3(1, 1, 1), v3(0.5, -2.6, 0) },
		{ "RightFoot", v3(1, 0.4, 1), v3(0.5, -3.3, 0) },
	}
	local function buildRig()
		local model = newInstance("Model")
		local root = newInstance("Part")
		props(root).Name = "HumanoidRootPart"
		props(root).Size = v3(2, 2, 1)
		props(root).Transparency = 1
		props(root).CanCollide = false
		root.Parent = model
		local rootAttachment = newInstance("Attachment")
		props(rootAttachment).Name = "RootAttachment"
		rootAttachment.Parent = root
		for _, limb in LIMBS do
			local part = newInstance("MeshPart")
			props(part).Name = limb[1]
			props(part).Size = limb[2]
			props(part).CFrame = CFrame.new(limb[3])
			part.Parent = model
			if limb[1] == "RightHand" then
				local grip = newInstance("Attachment")
				props(grip).Name = "RightGripAttachment"
				props(grip).CFrame = CFrame.new(0, -0.2, 0)
				grip.Parent = part
			end
		end
		local humanoid = newInstance("Humanoid")
		props(humanoid).HipHeight = 2.2
		humanoid.Parent = model
		local animator = newInstance("Animator")
		animator.Parent = humanoid
		props(model).PrimaryPart = root
		table.insert(W.humanoids, humanoid)
		return model
	end
	W.buildRig = buildRig
	function M.CreateHumanoidModelFromDescription(self, description, rigType)
		assert(self == Players, "CreateHumanoidModelFromDescription on non-Players")
		assert(
			typeof(description) == "Instance" and description:IsA("HumanoidDescription"),
			"needs a description"
		)
		return buildRig()
	end

	-- Players join via W.addPlayer; characters are built like Roblox's.
	local nextUserId = 1000
	function W.spawnPoint()
		local spawnLocation = nil
		for _, d in workspaceInst:GetDescendants() do
			if props(d).ClassName == "SpawnLocation" then
				spawnLocation = d
				break
			end
		end
		if spawnLocation then
			return props(spawnLocation).CFrame.p + v3(0, 4, 0)
		end
		return v3(0, 50, 0)
	end
	function E.loadCharacter(player)
		local old = props(player).Character
		if old then
			E.event(player, "CharacterRemoving"):Fire(old)
			old:Destroy()
		end
		local model = buildRig()
		props(model).Name = props(player).Name
		local health = newInstance("Script")
		props(health).Name = "Health"
		health.Parent = model
		model:PivotTo(CFrame.new(W.spawnPoint()))
		props(player).Character = model
		model.Parent = workspaceInst
		local humanoid = model:FindFirstChildOfClass("Humanoid")
		humanoid.Died:Once(function()
			task.delay(props(Players).RespawnTime, function()
				if props(player).Parent == Players then
					E.loadCharacter(player)
				end
			end)
		end)
		E.event(player, "CharacterAdded"):Fire(model)
		return model
	end
	function W.addPlayer(name)
		local player = newInstance("Player")
		props(player).Name = name
		props(player).DisplayName = name
		nextUserId += 1
		props(player).UserId = nextUserId
		player.Parent = Players
		E.event(Players, "PlayerAdded"):Fire(player)
		E.loadCharacter(player)
		return player
	end

	-- Other services ---------------------------------------------------------
	local CollectionService = service("CollectionService")
	local instanceAddTag, instanceRemoveTag, instanceHasTag = M.AddTag, M.RemoveTag, M.HasTag
	function M.AddTag(self, a, b)
		if self == CollectionService then
			return instanceAddTag(a, b)
		end
		return instanceAddTag(self, a)
	end
	function M.RemoveTag(self, a, b)
		if self == CollectionService then
			return instanceRemoveTag(a, b)
		end
		return instanceRemoveTag(self, a)
	end
	function M.HasTag(self, a, b)
		if self == CollectionService then
			return instanceHasTag(a, b)
		end
		return instanceHasTag(self, a)
	end
	function M.GetTagged(self, tag)
		return E.getTagged(tag)
	end
	function M.GetInstanceAddedSignal(self, tag)
		return E.tagAddedSignal(tag)
	end
	function M.GetInstanceRemovedSignal(self, tag)
		return E.newSignal()
	end

	local Debris = service("Debris")
	function M.AddItem(self, instance, lifetime)
		assert(self == Debris, "AddItem on non-Debris")
		task.delay(lifetime or 10, function()
			instance:Destroy()
		end)
	end

	local HttpService = service("HttpService")
	local jsonStore, jsonId = {}, 0
	local function deepCopy(value)
		if type(value) ~= "table" then
			return value
		end
		assert(getmetatable(value) == nil, "JSONEncode: cannot encode Roblox datatypes")
		local copy = {}
		for k, v in value do
			assert(type(k) == "string" or type(k) == "number", "JSONEncode: bad key")
			copy[k] = deepCopy(v)
		end
		return copy
	end
	function M.JSONEncode(self, value)
		jsonId += 1
		local key = "json#" .. jsonId
		jsonStore[key] = deepCopy(value)
		return key
	end
	function M.JSONDecode(self, text)
		assert(jsonStore[text], "JSONDecode: unknown text")
		return deepCopy(jsonStore[text])
	end
	local guid = 0
	function M.GenerateGUID(self, braces)
		guid += 1
		return string.format("%08d-0000-0000-0000-000000000000", guid)
	end

	local RunService = service("RunService")
	function M.IsStudio()
		return true
	end
	function M.IsServer()
		return not W.client
	end
	function M.IsClient()
		return W.client
	end
	W.renderSteps = {}
	function M.BindToRenderStep(self, name, priority, fn)
		assert(
			type(name) == "string" and type(priority) == "number" and type(fn) == "function",
			"BindToRenderStep args"
		)
		W.renderSteps[name] = { priority = priority, fn = fn }
	end
	function M.UnbindFromRenderStep(self, name)
		W.renderSteps[name] = nil
	end
	function M.IsRunning()
		return true
	end
	function M.IsRunMode()
		return false
	end
	W.RunService = RunService

	local DataStoreService = service("DataStoreService")
	function M.GetDataStore(self)
		error("Studio access to API services is not enabled (sim)")
	end
	M.GetOrderedDataStore = M.GetDataStore

	service("ServerStorage")
	service("Lighting")
	service("StarterPlayer")
	service("StarterGui")
	service("SoundService")
	if W.client then
		W.installClient(service, M)
	end

	-- Rojo tree --------------------------------------------------------------
	local ReplicatedStorage = service("ReplicatedStorage")
	local ServerScriptService = service("ServerScriptService")
	local ServerStorage = service("ServerStorage")

	local function folder(name, parent, className)
		local f = newInstance(className or "Folder")
		props(f).Name = name
		f.Parent = parent
		return f
	end
	local remotes = folder("Remotes", ReplicatedStorage)
	for _, name in { "CombatRemote", "AbilityRemote", "QuestRemote", "UIEvent" } do
		folder(name, remotes, "RemoteEvent")
	end
	folder("VFXEvent", remotes, "UnreliableRemoteEvent")
	local assets = folder("Assets", ServerStorage)
	folder("EnemyModels", assets)
	folder("BossModels", assets)
	folder("Weapons", assets)
	folder("Enemies", workspaceInst)
	folder("NPCs", workspaceInst)
	folder("BossArena", workspaceInst)

	-- Mount src/<dir> files as scripts under `root`.
	local function mount(dir, root)
		local prefix = repoRoot .. "/" .. dir .. "/"
		for _, path in fileList do
			if string.sub(path, 1, #prefix) == prefix and string.sub(path, -5) == ".luau" then
				local rel = string.sub(path, #prefix + 1)
				local segments = string.split(rel, "/")
				local parent = root
				for i = 1, #segments - 1 do
					parent = parent:FindFirstChild(segments[i]) or folder(segments[i], parent)
				end
				local fileName = segments[#segments]
				if fileName == "init.luau" and #segments > 1 then
					-- Rojo: a folder with init.luau is itself a ModuleScript.
					local dirName = segments[#segments - 1]
					local holder = parent
					local module = newInstance("ModuleScript")
					props(module).Name = dirName
					rawset(module, "__source", path)
					module.Parent = props(holder).Parent
					for _, child in holder:GetChildren() do
						child.Parent = module
					end
					holder:Destroy()
					rawset(module, "__isInitHolder", true)
					continue
				end
				local className, name = "ModuleScript", string.sub(fileName, 1, -6)
				if string.sub(name, -7) == ".server" then
					className, name = "Script", string.sub(name, 1, -8)
				elseif string.sub(name, -7) == ".client" then
					className, name = "LocalScript", string.sub(name, 1, -8)
				end
				if not string.find(name, "%.spec$") then
					local s = newInstance(className)
					props(s).Name = name
					rawset(s, "__source", path)
					s.Parent = parent
				end
			end
		end
	end
	mount("src/shared", folder("Shared", ReplicatedStorage))
	if not W.client then
		mount("src/server", folder("Server", ServerScriptService))
	end
	W.mount = mount
	W.folder = folder

	-- require over ModuleScript instances --------------------------------------
	local cache = {}
	local loading = {}
	local function requireModule(target)
		if typeof(target) ~= "Instance" then
			error("require: expected a ModuleScript, got " .. typeof(target), 2)
		end
		if not target:IsA("ModuleScript") then
			error("require: " .. target:GetFullName() .. " is not a ModuleScript", 2)
		end
		if cache[target] ~= nil then
			return cache[target]
		end
		assert(not loading[target], "cyclic require of " .. target:GetFullName())
		loading[target] = true
		local path = rawget(target, "__source")
		local chunk = __compile(__readFile(path), path)
		setfenv(chunk, setmetatable({ script = target }, { __index = _G }))
		local result = chunk()
		loading[target] = nil
		cache[target] = result
		return result
	end
	rawset(_G, "require", requireModule)
	W.require = requireModule

	function W.runScript(scriptInstance)
		local path = rawget(scriptInstance, "__source")
		local chunk = __compile(__readFile(path), path)
		setfenv(chunk, setmetatable({ script = scriptInstance }, { __index = _G }))
		return task.spawn(chunk)
	end

	-- Remote traffic -----------------------------------------------------------
	W.remoteLog = {}
	W.remoteListeners = {}
	function E.onRemote(remote, target, ...)
		local entry = { t = E.now(), remote = props(remote).Name, target = target, args = table.pack(...) }
		table.insert(W.remoteLog, entry)
		for _, fn in W.remoteListeners do
			fn(entry)
		end
	end
	function W.fireServer(player, remoteName, ...)
		local remote = remotes:FindFirstChild(remoteName)
		E.event(remote, "OnServerEvent"):Fire(player, ...)
	end

	-- Static spatial grid for the map (anchored parts never move) ------------------
	-- Speeds up raycasts and overlap queries; dynamic parts are scanned linearly.
	local CELL = 24
	local grid, staticSet = nil, nil
	local function aabb(p)
		local c, h = p.CFrame, p.Size / 2
		local ex = math.abs(c.RightVector.X) * h.X
			+ math.abs(c.UpVector.X) * h.Y
			+ math.abs(c.LookVector.X) * h.Z
		local ey = math.abs(c.RightVector.Y) * h.X
			+ math.abs(c.UpVector.Y) * h.Y
			+ math.abs(c.LookVector.Y) * h.Z
		local ez = math.abs(c.RightVector.Z) * h.X
			+ math.abs(c.UpVector.Z) * h.Y
			+ math.abs(c.LookVector.Z) * h.Z
		return c.p - v3(ex, ey, ez), c.p + v3(ex, ey, ez)
	end
	function W.buildGrid()
		grid, staticSet = {}, {}
		local map = workspaceInst:FindFirstChild("Map")
		if not map then
			return
		end
		for _, d in map:GetDescendants() do
			if isA(props(d).ClassName, "BasePart") and props(d).Anchored then
				staticSet[d] = true
				local lo, hi = aabb(props(d))
				for cx = math.floor(lo.X / CELL), math.floor(hi.X / CELL) do
					for cz = math.floor(lo.Z / CELL), math.floor(hi.Z / CELL) do
						local key = cx .. "," .. cz
						grid[key] = grid[key] or {}
						table.insert(grid[key], d)
					end
				end
			end
		end
	end
	local dynamicCache, dynamicFrame = nil, -1
	W.frame = 0
	local function dynamicParts()
		if dynamicFrame ~= W.frame or not dynamicCache then
			dynamicCache = {}
			for _, d in workspaceInst:GetDescendants() do
				if
					isA(props(d).ClassName, "BasePart")
					and props(d).ClassName ~= "Terrain"
					and not (staticSet and staticSet[d])
				then
					table.insert(dynamicCache, d)
				end
			end
			dynamicFrame = W.frame
		end
		return dynamicCache
	end
	local function candidates(lo, hi)
		local result = table.clone(dynamicParts())
		if grid then
			local seen = {}
			for cx = math.floor(lo.X / CELL), math.floor(hi.X / CELL) do
				for cz = math.floor(lo.Z / CELL), math.floor(hi.Z / CELL) do
					for _, part in grid[cx .. "," .. cz] or {} do
						if not seen[part] and props(part).Parent then
							seen[part] = true
							table.insert(result, part)
						end
					end
				end
			end
		end
		return result
	end
	-- Swap the engine's linear part scan for the grid-backed one per query.
	local baseRaycast, basePartsInBox, basePartsInRadius = E.raycast, E.partsInBox, E.partsInRadius
	local function withParts(list, fn, ...)
		local original = E.allParts
		E.allParts = function()
			return list
		end
		local results = table.pack(pcall(fn, ...))
		E.allParts = original
		if not results[1] then
			error(results[2], 0)
		end
		return table.unpack(results, 2, results.n)
	end
	E.raycast = function(origin, direction, params)
		local target = origin + direction
		return withParts(
			candidates(origin:Min(target), origin:Max(target)),
			baseRaycast,
			origin,
			direction,
			params
		)
	end
	E.partsInBox = function(cframe, size, params)
		local lo, hi = aabb({ CFrame = cframe, Size = size })
		return withParts(candidates(lo, hi), basePartsInBox, cframe, size, params)
	end
	E.partsInRadius = function(position, radius, params)
		local r = v3(radius, radius, radius)
		return withParts(candidates(position - r, position + r), basePartsInRadius, position, radius, params)
	end

	-- Humanoid locomotion ------------------------------------------------------
	local function groundUnder(model, position)
		local params = RaycastParams.new()
		params.FilterDescendantsInstances = { model }
		params.RespectCanCollide = true
		local hit = E.raycast(position + v3(0, 6, 0), v3(0, -60, 0), params)
		return if hit then hit.Position.Y else E.groundY
	end
	W.groundUnder = groundUnder

	function W.step(dt)
		W.frame += 1
		for i = #W.humanoids, 1, -1 do
			local humanoid = W.humanoids[i]
			local hp = props(humanoid)
			local model = hp.Parent
			if rawget(humanoid, "__destroyed") or not model then
				if rawget(humanoid, "__destroyed") then
					table.remove(W.humanoids, i)
				end
				continue
			end
			if not model:IsDescendantOf(workspaceInst) or rawget(humanoid, "__dead") then
				continue
			end
			local root = model:FindFirstChild("HumanoidRootPart")
			if not root or props(root).Anchored then
				continue
			end
			local rp = props(root)
			local position = rp.CFrame.p
			local velocity = v3(0, 0, 0)
			local target = rawget(humanoid, "__moveTarget")
			local dir = rawget(humanoid, "__moveDir")
			if target then
				local delta = v3(target.X - position.X, 0, target.Z - position.Z)
				if delta.Magnitude < 0.6 then
					rawset(humanoid, "__moveTarget", nil)
					E.event(humanoid, "MoveToFinished"):Fire(true)
				elseif E.now() - (rawget(humanoid, "__moveStarted") or 0) > 8 then
					rawset(humanoid, "__moveTarget", nil)
					E.event(humanoid, "MoveToFinished"):Fire(false)
				else
					local speed = math.min(hp.WalkSpeed, delta.Magnitude / dt)
					velocity = delta.Unit * speed
				end
			elseif dir and dir.Magnitude > 0.01 then
				local flat = v3(dir.X, 0, dir.Z)
				if flat.Magnitude > 0.01 then
					velocity = flat.Unit * hp.WalkSpeed
				end
			end
			hp.MoveDirection = if velocity.Magnitude > 0 then velocity.Unit else v3(0, 0, 0)
			local burst = root:FindFirstChild("CombatBurst")
			if burst and props(burst).Enabled ~= false then
				local pv = props(burst).PlaneVelocity
				velocity += v3(pv.X, 0, pv.Y)
			end
			-- stunned / platform-standing humanoids still get pushed by bursts
			if velocity.Magnitude > 0.001 then
				local moved = position + velocity * dt
				local groundY = groundUnder(model, moved)
				local height = groundY + hp.HipHeight + rp.Size.Y / 2
				local newPos = v3(moved.X, height, moved.Z)
				local cframe = rp.CFrame
				if hp.AutoRotate and target or (dir and dir.Magnitude > 0.01) then
					local face = v3(velocity.X, 0, velocity.Z)
					if face.Magnitude > 0.01 then
						cframe = CFrame.lookAt(newPos, newPos + face)
					else
						cframe = cframe - cframe.p + newPos
					end
				else
					cframe = cframe - cframe.p + newPos
				end
				root.CFrame = cframe
			end
		end
		if W.client then
			local steps = {}
			for _, entry in W.renderSteps do
				table.insert(steps, entry)
			end
			table.sort(steps, function(a, b)
				return a.priority < b.priority
			end)
			for _, entry in steps do
				task.spawn(entry.fn, dt)
			end
			E.event(W.RunService, "RenderStepped"):Fire(dt)
		end
		E.event(W.RunService, "Heartbeat"):Fire(dt)
		E.event(W.RunService, "Stepped"):Fire(E.now(), dt)
	end

	-- Settles a freshly spawned rig onto the ground (gravity stand-in).
	function W.settleAll()
		for _, humanoid in W.humanoids do
			local model = props(humanoid).Parent
			local root = model and model:FindFirstChild("HumanoidRootPart")
			if root and model:IsDescendantOf(workspaceInst) and not props(root).Anchored then
				local p = props(root).CFrame.p
				local groundY = groundUnder(model, p)
				local wanted = groundY + props(humanoid).HipHeight + props(root).Size.Y / 2
				if math.abs(p.Y - wanted) > 0.05 then
					local c = props(root).CFrame
					root.CFrame = c - c.p + v3(p.X, wanted, p.Z)
				end
			end
		end
	end

	W.game = game
	W.Players = Players
	W.ReplicatedStorage = ReplicatedStorage
	W.ServerScriptService = ServerScriptService
	W.workspace = workspaceInst
	return W
end
