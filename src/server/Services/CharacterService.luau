--[[
	CharacterService
	Prepares every player character for combat: registers combat state,
	equips the saved weapon, applies level-based max health, and runs the
	single energy regeneration loop for all players.

	Energy lives on the Player as attributes (Energy / MaxEnergy). Only the
	server writes them; abilities spend energy through SpendEnergy().
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PlayerConfig = require(ReplicatedStorage.Shared.Config.PlayerConfig)
local ModelUtil = require(ReplicatedStorage.Shared.Utilities.ModelUtil)
local Net = require(ReplicatedStorage.Shared.Utilities.Net)
local Time = require(ReplicatedStorage.Shared.Utilities.Time)

local CombatState = require(script.Parent.Parent.Combat.CombatState)
local WeaponBuilder = require(script.Parent.Parent.Utilities.WeaponBuilder)
local PlayerDataService = require(script.Parent.PlayerDataService)

local CharacterService = {}

local ENERGY_TICK = 0.25

local warnedR6: { [Player]: boolean } = {}

local function applyLevelStats(player: Player)
	local character = player.Character
	local humanoid = ModelUtil.getHumanoid(character)
	local data = PlayerDataService:Get(player)
	if not humanoid or not data then
		return
	end
	local maxHealth = PlayerConfig.MaxHealthFor(data.Level)
	local ratio = if humanoid.MaxHealth > 0 then humanoid.Health / humanoid.MaxHealth else 1
	humanoid.MaxHealth = maxHealth
	humanoid.Health = math.max(1, maxHealth * ratio)
end

local function onCharacterAdded(player: Player, character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	local root = character:WaitForChild("HumanoidRootPart", 10)
	if not humanoid or not root or character.Parent == nil then
		return
	end

	-- The combat poses and weapon grip are built for R15 rigs.
	if humanoid.RigType ~= Enum.HumanoidRigType.R15 then
		warn(
			`[CharacterService] {player.Name} spawned as R6. Set Game Settings > Avatar > Avatar Type to R15.`
		)
		if not warnedR6[player] then
			warnedR6[player] = true
			Net.UI:FireClient(
				player,
				Net.UIEvents.Notify,
				"This game needs R15 avatars - combat poses will look wrong."
			)
		end
		character:WaitForChild("Right Arm", 5)
	else
		-- Ensure limbs exist before welding the weapon.
		character:WaitForChild("RightHand", 5)
	end

	CombatState.Register(character, player)

	local data = PlayerDataService:Get(player)
	WeaponBuilder.Equip(character, if data then data.Weapon else "Cutlass")

	-- Full health on spawn at the current level.
	if data then
		local maxHealth = PlayerConfig.MaxHealthFor(data.Level)
		humanoid.MaxHealth = maxHealth
		humanoid.Health = maxHealth
	end

	player:SetAttribute("MaxEnergy", PlayerConfig.MaxEnergy)
	player:SetAttribute("Energy", PlayerConfig.MaxEnergy)
end

local function onPlayerAdded(player: Player)
	player.CharacterAdded:Connect(function(character)
		onCharacterAdded(player, character)
	end)
	player.CharacterRemoving:Connect(function(character)
		CombatState.Unregister(character)
	end)
	if player.Character then
		task.spawn(onCharacterAdded, player, player.Character)
	end
end

-- Public API ------------------------------------------------------------

function CharacterService:GetEnergy(player: Player): number
	return player:GetAttribute("Energy") or 0
end

-- Server-validated energy spend. Returns false (and spends nothing) if short.
function CharacterService:SpendEnergy(player: Player, amount: number): boolean
	local current = self:GetEnergy(player)
	if amount < 0 or current < amount then
		return false
	end
	player:SetAttribute("Energy", current - amount)
	return true
end

function CharacterService:Init()
	PlayerDataService.Loaded:Connect(function(player)
		applyLevelStats(player)
		-- Swap to the saved weapon if the character spawned before data loaded.
		local character = player.Character
		local data = PlayerDataService:Get(player)
		if character and data then
			local weapon = character:FindFirstChild("Weapon")
			if not weapon or weapon:GetAttribute("WeaponId") ~= data.Weapon then
				WeaponBuilder.Equip(character, data.Weapon)
			end
		end
	end)
	PlayerDataService.LevelChanged:Connect(applyLevelStats)
	Players.PlayerRemoving:Connect(function(player)
		warnedR6[player] = nil
	end)
end

function CharacterService:Start()
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end

	-- One loop for every player's energy and every combatant's guard regen.
	task.spawn(function()
		while true do
			local dt = task.wait(ENERGY_TICK)
			CombatState.Tick(dt)
			local now = Time.now()
			for _, player in Players:GetPlayers() do
				local max = player:GetAttribute("MaxEnergy")
				local energy = player:GetAttribute("Energy")
				if type(max) == "number" and type(energy) == "number" and energy < max then
					local character = player.Character
					local inCombat = character and (character:GetAttribute("InCombatUntil") or 0) > now
					local rate = PlayerConfig.EnergyRegenPerSecond * (if inCombat then 0.6 else 1)
					player:SetAttribute("Energy", math.min(max, energy + rate * dt))
				end
			end
		end
	end)
end

return CharacterService
