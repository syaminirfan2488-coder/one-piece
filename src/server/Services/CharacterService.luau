--[[
	CharacterService
	Prepares every player character for combat: registers combat state,
	equips the saved weapon, applies level-based stats (max health, outgoing
	damage, defense), and runs the single regeneration loop for all players
	(energy + server-side health regen, which replaces Roblox's default
	"Health" script). Heal() is the one way other services restore health.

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
local CombatService = require(script.Parent.CombatService)
local PlayerDataService = require(script.Parent.PlayerDataService)

local CharacterService = {}

local ENERGY_TICK = 0.25

local warnedR6: { [Player]: boolean } = {}

-- Outgoing damage and defense from level live on the server-side CombatState;
-- the client never sends or computes damage.
local function applyCombatScaling(character: Model?, level: number)
	local state = character and CombatState.Get(character)
	if state then
		state.damageMultiplier = PlayerConfig.DamageMultiplierFor(level)
		state.damageTakenMultiplier = PlayerConfig.DamageTakenMultiplierFor(level)
	end
end

local function applyLevelStats(player: Player, fullHeal: boolean?)
	local character = player.Character
	local humanoid = ModelUtil.getHumanoid(character)
	local data = PlayerDataService:Get(player)
	if not humanoid or not data then
		return
	end
	local maxHealth = PlayerConfig.MaxHealthFor(data.Level)
	local ratio = if humanoid.MaxHealth > 0 then humanoid.Health / humanoid.MaxHealth else 1
	humanoid.MaxHealth = maxHealth
	if humanoid.Health > 0 then
		local healed = if fullHeal then math.max(ratio, PlayerConfig.Healing.OnLevelUp) else ratio
		humanoid.Health = math.max(1, maxHealth * math.min(healed, 1))
	end
	applyCombatScaling(character, data.Level)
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

	-- Roblox's default regen script would heal on the client-visible humanoid
	-- outside our rules; the server loop below replaces it.
	local defaultRegen = character:FindFirstChild("Health")
	if defaultRegen and defaultRegen:IsA("Script") then
		defaultRegen:Destroy()
	end

	local data = PlayerDataService:Get(player)
	applyCombatScaling(character, if data then data.Level else 1)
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

-- Restore `fraction` of the player's max health (server only). Returns the
-- amount healed. Does nothing for dead characters.
function CharacterService:Heal(player: Player, fraction: number): number
	local humanoid = ModelUtil.getHumanoid(player.Character)
	if not humanoid or humanoid.Health <= 0 or type(fraction) ~= "number" or fraction <= 0 then
		return 0
	end
	local before = humanoid.Health
	humanoid.Health = math.min(humanoid.MaxHealth, before + humanoid.MaxHealth * fraction)
	return humanoid.Health - before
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
	PlayerDataService.LevelChanged:Connect(function(player)
		applyLevelStats(player, true)
	end)
	-- A perfect block (parry) is rewarded with a little health.
	CombatService.HitResolved:Connect(function(_attacker, victim, _damage, result)
		if result == "PerfectBlock" and victim.isPlayer and victim.player then
			self:Heal(victim.player, PlayerConfig.Healing.OnPerfectBlock)
		end
	end)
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
				local character = player.Character
				local inCombat = character ~= nil and (character:GetAttribute("InCombatUntil") or 0) > now

				-- Health: fast regen once out of combat, a trickle while fighting.
				local humanoid = ModelUtil.getHumanoid(character)
				if humanoid and humanoid.Health > 0 and humanoid.Health < humanoid.MaxHealth then
					local share = if inCombat
						then PlayerConfig.Healing.InCombatPerSecond
						else PlayerConfig.Healing.OutOfCombatPerSecond
					humanoid.Health =
						math.min(humanoid.MaxHealth, humanoid.Health + humanoid.MaxHealth * share * dt)
				end

				local max = player:GetAttribute("MaxEnergy")
				local energy = player:GetAttribute("Energy")
				if type(max) == "number" and type(energy) == "number" and energy < max then
					local rate = PlayerConfig.EnergyRegenPerSecond * (if inCombat then 0.6 else 1)
					player:SetAttribute("Energy", math.min(max, energy + rate * dt))
				end
			end
		end
	end)
end

return CharacterService
