--[[
	PlayerDataService
	Safe persistence for Level, Exp, Coins, quests, abilities and weapon.

	Safety rules:
	  * Session lock: a profile is only written by the server that owns it.
	    A lock older than SessionLockTimeout is treated as abandoned.
	  * A failed load NEVER falls back to default data that could later be
	    saved over the real profile: the player is kicked with an explanation
	    and nothing is written.
	  * All DataStore calls are pcall-wrapped with retries and backoff.
	  * Autosave on an interval, save on leave, and BindToClose saves every
	    remaining profile before shutdown. Once a player starts leaving, no
	    autosave may write again: it would re-take the session lock after the
	    leave-save released it and lock the player out of their next server.
	  * Loaded profiles are sanitized (ProfileSanitizer): missing keys filled,
	    wrongly typed or out-of-range values reset, so a corrupted entry can't
	    break the server or grant anything.
	  * In Studio without API access, an in-memory store is used and the
	    output says clearly that nothing is being saved.

	Other services never touch the DataStore. They use Update(), AddExp() and
	AddCoins(), which keep the replicated attributes in sync.
]]

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AbilityConfig = require(ReplicatedStorage.Shared.Config.AbilityConfig)
local PlayerConfig = require(ReplicatedStorage.Shared.Config.PlayerConfig)
local Net = require(ReplicatedStorage.Shared.Utilities.Net)
local Signal = require(ReplicatedStorage.Shared.Utilities.Signal)
local Types = require(ReplicatedStorage.Shared.Types)

local ProfileSanitizer = require(script.Parent.Parent.Utilities.ProfileSanitizer)

type PlayerData = Types.PlayerData

local PlayerDataService = {}
PlayerDataService.Loaded = Signal.new() -- (player, data)
PlayerDataService.LevelChanged = Signal.new() -- (player, newLevel)

local profiles: { [Player]: PlayerData } = {}
local saving: { [Player]: boolean } = {}
local leaving: { [Player]: boolean } = {} -- leave-save started: autosaves must not write
local store: any = nil
local usingMockStore = false
local jobId = if game.JobId ~= "" then game.JobId else "studio-" .. HttpService:GenerateGUID(false)

-- In-memory stand-in with the same UpdateAsync shape, for Studio without API access.
local function createMockStore()
	local memory = {}
	return {
		UpdateAsync = function(_, key, transform)
			local result = transform(memory[key] and HttpService:JSONDecode(memory[key]) or nil)
			if result ~= nil then
				memory[key] = HttpService:JSONEncode(result)
			end
			return result
		end,
	}
end

local function deepCopy<T>(value: T): T
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for key, item in value :: any do
		copy[key] = deepCopy(item)
	end
	return copy :: any
end

local function migrate(data: any)
	-- Version bumps go here, e.g. if data.Version < 2 then ... end
	data.Version = PlayerConfig.DataVersion
end

local function keyFor(userId: number): string
	return "Player_" .. userId
end

local function retry<T>(attempts: number, fn: () -> T): (boolean, T | string)
	local lastError
	for attempt = 1, attempts do
		local ok, result = pcall(fn)
		if ok then
			return true, result
		end
		lastError = result
		warn(`[PlayerData] attempt {attempt}/{attempts} failed: {result}`)
		task.wait(math.min(2 ^ attempt, 16))
	end
	return false, lastError
end

-- Replicated view of the profile (read-only on the client).
local function syncAttributes(player: Player, data: PlayerData)
	player:SetAttribute("Level", data.Level)
	player:SetAttribute("Exp", data.Exp)
	player:SetAttribute("ExpToNext", PlayerConfig.ExpToNext(data.Level))
	player:SetAttribute("Coins", data.Coins)
	player:SetAttribute("PowerUnlocked", data.UnlockedAbilities[AbilityConfig.PowerId] == true)

	local leaderstats = player:FindFirstChild("leaderstats")
	if leaderstats then
		local level = leaderstats:FindFirstChild("Level") :: IntValue?
		local coins = leaderstats:FindFirstChild("Coins") :: IntValue?
		if level then
			level.Value = data.Level
		end
		if coins then
			coins.Value = data.Coins
		end
	end
end

local function createLeaderstats(player: Player)
	local folder = Instance.new("Folder")
	folder.Name = "leaderstats"
	local level = Instance.new("IntValue")
	level.Name = "Level"
	level.Parent = folder
	local coins = Instance.new("IntValue")
	coins.Name = "Coins"
	coins.Parent = folder
	folder.Parent = player
end

-- Returns the loaded data, or nil if the profile could not be loaded safely.
local function loadProfile(player: Player): PlayerData?
	local key = keyFor(player.UserId)
	local deadline = os.clock() + 60

	while os.clock() < deadline and player.Parent do
		local lockedByOther = false
		local ok, result = retry(PlayerConfig.LoadRetries, function()
			return store:UpdateAsync(key, function(old)
				lockedByOther = false
				local data = old or deepCopy(PlayerConfig.DataTemplate)
				local session = data.Session
				if
					session
					and session.JobId ~= jobId
					and os.time() - (session.Time or 0) < PlayerConfig.SessionLockTimeout
				then
					lockedByOther = true
					return nil -- cancel: another server still owns this profile
				end
				data.Session = { JobId = jobId, Time = os.time() }
				return data
			end)
		end)

		if not ok then
			return nil
		end
		if not lockedByOther and type(result) == "table" then
			local fixes = ProfileSanitizer.sanitize(result, PlayerConfig.DataTemplate, PlayerConfig.MaxLevel)
			if #fixes > 0 then
				warn(`[PlayerData] repaired {player.Name}'s profile: {table.concat(fixes, "; ")}`)
			end
			migrate(result)
			return result :: any
		end
		-- Previous server may still be saving; wait for it to release the lock.
		task.wait(5)
	end
	return nil
end

-- Writes the profile. release = true clears the session lock (player leaving).
local function saveProfile(player: Player, release: boolean): boolean
	local data = profiles[player]
	if not data then
		return false -- never loaded: never write
	end
	-- Serialise saves per player so a leave-save never gets skipped by an autosave.
	while saving[player] do
		task.wait(0.1)
	end
	-- An autosave queued behind the leave-save must not write afterwards: it
	-- would store Session = this server again and lock the player out.
	if not release and (leaving[player] or profiles[player] ~= data) then
		return false
	end
	saving[player] = true

	local key = keyFor(player.UserId)
	local snapshot = deepCopy(data) :: any
	snapshot.Session = if release then nil else { JobId = jobId, Time = os.time() }

	local lostLock = false
	local ok, err = retry(PlayerConfig.SaveRetries, function()
		return store:UpdateAsync(key, function(old)
			lostLock = false
			if old and old.Session and old.Session.JobId ~= jobId then
				lostLock = true
				return nil -- another server took over; do not overwrite its data
			end
			return snapshot
		end)
	end)

	saving[player] = nil
	if not ok then
		warn(`[PlayerData] save failed for {player.Name}: {err}`)
		return false
	end
	if lostLock then
		warn(`[PlayerData] {player.Name}'s session is owned by another server; save skipped`)
		return false
	end
	return true
end

local function onPlayerAdded(player: Player)
	createLeaderstats(player)
	player:SetAttribute("DataLoaded", false)

	local data = loadProfile(player)
	if not player.Parent then
		-- Left during load. We may hold the lock; release it without changing data.
		if data then
			profiles[player] = data
			saveProfile(player, true)
			profiles[player] = nil
		end
		return
	end
	if not data then
		player:Kick(
			"Your save data could not be loaded safely. Nothing was changed - please rejoin in a minute."
		)
		return
	end

	profiles[player] = data
	syncAttributes(player, data)
	player:SetAttribute("DataLoaded", true)
	PlayerDataService.Loaded:Fire(player, data)
end

local function onPlayerRemoving(player: Player)
	leaving[player] = true
	if profiles[player] then
		saveProfile(player, true)
	end
	profiles[player] = nil
	leaving[player] = nil
end

-- Public API ------------------------------------------------------------

function PlayerDataService:IsLoaded(player: Player): boolean
	return profiles[player] ~= nil
end

function PlayerDataService:Get(player: Player): PlayerData?
	return profiles[player]
end

function PlayerDataService:WaitForData(player: Player, timeout: number?): PlayerData?
	local deadline = os.clock() + (timeout or 30)
	while not profiles[player] and player.Parent and os.clock() < deadline do
		task.wait(0.1)
	end
	return profiles[player]
end

-- Mutate a profile through a callback, then resync replicated attributes.
function PlayerDataService:Update(player: Player, mutator: (PlayerData) -> ()): boolean
	local data = profiles[player]
	if not data then
		return false
	end
	mutator(data)
	syncAttributes(player, data)
	return true
end

function PlayerDataService:AddCoins(player: Player, amount: number): boolean
	if type(amount) ~= "number" or amount ~= amount or amount <= 0 then
		return false
	end
	return self:Update(player, function(data)
		data.Coins += math.floor(amount)
	end)
end

function PlayerDataService:AddExp(player: Player, amount: number): boolean
	if type(amount) ~= "number" or amount ~= amount or amount <= 0 then
		return false
	end
	local levelsGained = 0
	local ok = self:Update(player, function(data)
		data.Exp += math.floor(amount)
		while data.Level < PlayerConfig.MaxLevel and data.Exp >= PlayerConfig.ExpToNext(data.Level) do
			data.Exp -= PlayerConfig.ExpToNext(data.Level)
			data.Level += 1
			levelsGained += 1
		end
		if data.Level >= PlayerConfig.MaxLevel then
			data.Exp = 0
		end
	end)
	if ok and levelsGained > 0 then
		local level = profiles[player].Level
		Net.UI:FireClient(player, Net.UIEvents.LevelUp, level)
		self.LevelChanged:Fire(player, level)
	end
	return ok
end

function PlayerDataService:IsUsingMockStore(): boolean
	return usingMockStore
end

function PlayerDataService:Init()
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(PlayerConfig.DataStoreName)
	end)
	if ok then
		store = result
		if RunService:IsStudio() then
			-- Probe once: Studio without "Enable Studio Access to API Services" errors here.
			local probeOk, probeErr = pcall(function()
				return store:GetAsync("__probe")
			end)
			if not probeOk then
				warn(
					`[PlayerData] DataStore unavailable in Studio ({probeErr}). Using in-memory data - NOTHING WILL BE SAVED.`
				)
				store = createMockStore()
				usingMockStore = true
			end
		end
	else
		if RunService:IsStudio() then
			warn(
				`[PlayerData] DataStore unavailable ({result}). Using in-memory data - NOTHING WILL BE SAVED.`
			)
			store = createMockStore()
			usingMockStore = true
		else
			error(`[PlayerData] DataStore unavailable: {result}`)
		end
	end
end

function PlayerDataService:Start()
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end

	task.spawn(function()
		while true do
			task.wait(PlayerConfig.AutosaveInterval)
			for player in profiles do
				if not leaving[player] then
					task.spawn(saveProfile, player, false)
				end
			end
		end
	end)

	game:BindToClose(function()
		local pending = 0
		for player in profiles do
			pending += 1
			task.spawn(function()
				saveProfile(player, true)
				pending -= 1
			end)
		end
		local deadline = os.clock() + 25
		while pending > 0 and os.clock() < deadline do
			task.wait(0.1)
		end
	end)
end

return PlayerDataService
