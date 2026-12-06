--[[
	EnemyService
	Reusable enemy framework. Every enemy is:
	  * a rig from NPCFactory (or an artist template in ServerStorage),
	  * a combatant registered with CombatState: same rules as players,
	  * driven by a named Brain (server/AI or registered by another service),
	  * staggered when its poise breaks, rewarded/respawned after death.

	Data lives in Shared/Config/EnemyConfig. Brains are tables:
	  { OnSpawn(enemy)?, Tick(enemy, dt), OnThreat(enemy, attackerState, attackId, windup)?,
	    OnDamaged(enemy, attackerState, result)?, OnDespawn(enemy)? }
	Built-in brains: Passive / Guard / Sparring (training), Melee (pirates).
	BossService registers "IronCaptain" and spawns the boss itself.

	All brains tick from ONE loop (not a Heartbeat per enemy).

	Signals:
	  Spawned(enemy)
	  Died(enemy, killerState?)      after rewards are due (RewardService listens)
	  Staggered(enemy, duration)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local EnemyConfig = require(ReplicatedStorage.Shared.Config.EnemyConfig)
local Net = require(ReplicatedStorage.Shared.Utilities.Net)
local Signal = require(ReplicatedStorage.Shared.Utilities.Signal)

local DummyBrains = require(script.Parent.Parent.AI.DummyBrains)
local EnemyBrain = require(script.Parent.Parent.AI.EnemyBrain)
local CombatState = require(script.Parent.Parent.Combat.CombatState)
local NPCFactory = require(script.Parent.Parent.Utilities.NPCFactory)
local WeaponBuilder = require(script.Parent.Parent.Utilities.WeaponBuilder)
local CombatService = require(script.Parent.CombatService)
local MapService = require(script.Parent.MapService)

local EnemyService = {}
EnemyService.Spawned = Signal.new()
EnemyService.Died = Signal.new()
EnemyService.Staggered = Signal.new()

local BRAIN_TICK = 0.15
local THREAT_RADIUS = 14 -- enemies within this range of a swing get OnThreat

export type Brain = {
	OnSpawn: ((enemy: any) -> ())?,
	Tick: (enemy: any, dt: number) -> (),
	OnThreat: ((enemy: any, attacker: CombatState.State, attackId: string, windup: number) -> ())?,
	OnDamaged: ((enemy: any, attacker: CombatState.State, result: string) -> ())?,
	OnDespawn: ((enemy: any) -> ())?,
}

export type Enemy = {
	archetype: string,
	config: any, -- EnemyConfig.Archetypes entry
	model: Model,
	state: CombatState.State,
	home: CFrame,
	brain: Brain?,
	memory: { [string]: any },
	dead: boolean,
}

export type SpawnOptions = {
	respawn: boolean?, -- default true: respawn at the same spot after RespawnTime
	parent: Instance?,
}

local brains: { [string]: Brain } = {}
local enemies: { [Model]: Enemy } = {}
local enemyFolder: Folder

local function despawn(enemy: Enemy)
	if enemies[enemy.model] ~= enemy then
		return
	end
	enemies[enemy.model] = nil
	if enemy.brain and enemy.brain.OnDespawn then
		pcall(enemy.brain.OnDespawn, enemy)
	end
	CombatState.Unregister(enemy.model)
	enemy.model:Destroy()
end

function EnemyService:RegisterBrain(name: string, brain: Brain)
	assert(brains[name] == nil, `[EnemyService] brain {name} registered twice`)
	brains[name] = brain
end

function EnemyService:Spawn(archetypeName: string, cframe: CFrame, options: SpawnOptions?): Enemy?
	local config = EnemyConfig.Archetypes[archetypeName]
	assert(config, `[EnemyService] unknown archetype {archetypeName}`)
	local opts = options or {}

	local model = NPCFactory.Create(config.Rig)
	if not model then
		warn(`[EnemyService] {archetypeName}: could not build its rig; not spawned`)
		return nil
	end
	-- Everything after the rig exists runs protected: a failure must never
	-- leave a half-set-up model standing in the world (visible, but with no
	-- brain and no combat state, so it would ignore players and take no damage).
	local ok, result = pcall(self._setup, self, archetypeName, config, model, cframe, opts)
	if not ok then
		warn(`[EnemyService] {archetypeName} failed to spawn and was removed: {result}`)
		enemies[model] = nil
		CombatState.Unregister(model)
		model:Destroy()
		return nil
	end
	return result
end

function EnemyService:_setup(
	archetypeName: string,
	config: any,
	model: Model,
	cframe: CFrame,
	opts: SpawnOptions
): Enemy?
	model:SetAttribute("Archetype", archetypeName)
	model:PivotTo(cframe)
	model.Parent = opts.parent or enemyFolder
	NPCFactory.TakeOwnership(model)
	if config.Weapon then
		WeaponBuilder.Equip(model, config.Weapon)
	end

	local state = CombatState.Register(model, nil)
	if not state then
		error("rig has no Humanoid / HumanoidRootPart")
	end
	state.damageMultiplier = config.DamageMultiplier or 1
	state.windupScale = config.WindupScale or 1
	state.recoveryScale = config.RecoveryScale or 1
	if config.Poise then
		CombatState.SetPoise(state, config.Poise, config.Poise)
	end

	local enemy: Enemy = {
		archetype = archetypeName,
		config = config,
		model = model,
		state = state,
		home = cframe,
		brain = brains[config.Brain],
		memory = {},
		dead = false,
	}
	if config.Brain and not enemy.brain then
		warn(`[EnemyService] {archetypeName}: brain "{config.Brain}" is not registered`)
	end
	enemies[model] = enemy
	if enemy.brain and enemy.brain.OnSpawn then
		enemy.brain.OnSpawn(enemy)
	end

	state.humanoid.Died:Once(function()
		enemy.dead = true
		local killer = state.lastAttacker and CombatState.Get(state.lastAttacker)
		self.Died:Fire(enemy, killer)
		task.delay(config.CorpseTime or EnemyConfig.DefaultCorpseTime, despawn, enemy)
		if opts.respawn ~= false then
			task.delay(config.RespawnTime, function()
				self:Spawn(archetypeName, cframe, opts)
			end)
		end
	end)

	self.Spawned:Fire(enemy)
	return enemy
end

-- Removes an enemy immediately without death, rewards or respawn (boss reset).
function EnemyService:Despawn(enemy: Enemy)
	enemy.dead = true
	despawn(enemy)
end

function EnemyService:GetEnemy(model: Model?): Enemy?
	return if model then enemies[model] else nil
end

function EnemyService:All(): { [Model]: Enemy }
	return enemies
end

function EnemyService:Init()
	-- Declared in default.project.json; created here only if missing.
	local existing = workspace:FindFirstChild("Enemies")
	if existing and existing:IsA("Folder") then
		enemyFolder = existing
	else
		enemyFolder = Instance.new("Folder")
		enemyFolder.Name = "Enemies"
		enemyFolder.Parent = workspace
	end

	for name, brain in DummyBrains do
		self:RegisterBrain(name, brain)
	end
	self:RegisterBrain("Melee", EnemyBrain)

	-- Poise broken: stagger (longer than a hit-stun, interrupts everything).
	CombatService.PoiseBroken:Connect(function(victim)
		local enemy = enemies[victim.model]
		if not enemy or enemy.dead then
			return
		end
		local duration = enemy.config.StaggerTime or 1.5
		CombatService:CancelAttack(victim)
		CombatState.Stun(victim, duration)
		Net.VFX:FireAllClients(Net.VFXEvents.Stagger, victim.model, duration)
		self.Staggered:Fire(enemy, duration)
	end)

	-- Brains react to player swings near them (block / perfect block / dodge).
	CombatService.AttackStarted:Connect(function(attacker, attackId, windup)
		if not attacker.isPlayer then
			return
		end
		local origin = attacker.root.Position
		for _, enemy in enemies do
			local brain = enemy.brain
			if
				brain
				and brain.OnThreat
				and not enemy.dead
				and (enemy.state.root.Position - origin).Magnitude <= THREAT_RADIUS
			then
				task.spawn(brain.OnThreat, enemy, attacker, attackId, windup)
			end
		end
	end)

	CombatService.HitResolved:Connect(function(attacker, victim, _, result)
		local enemy = enemies[victim.model]
		if enemy and enemy.brain and enemy.brain.OnDamaged and not enemy.dead then
			task.spawn(enemy.brain.OnDamaged, enemy, attacker, result)
		end
	end)
end

function EnemyService:Start()
	local spawned = {}
	for archetypeName, config in EnemyConfig.Archetypes do
		if not config.Boss then
			local markers = MapService:GetMarkers(archetypeName)
			if config.Brain == "Melee" and #markers == 0 then
				warn(
					`[EnemyService] no SpawnMarker:{archetypeName} in Workspace.Map; {archetypeName} will not spawn`
				)
			end
			for _, marker in markers do
				local cframe = CFrame.new(marker.Position)
					* CFrame.Angles(0, marker:GetAttribute("Yaw") or math.pi, 0)
				local enemy = self:Spawn(archetypeName, cframe)
				if enemy and config.Brain == "Melee" then
					local p = marker.Position
					table.insert(spawned, `{archetypeName} at ({math.floor(p.X)}, {math.floor(p.Z)})`)
				end
			end
		end
	end
	print(`[EnemyService] opponents ready: {if #spawned > 0 then table.concat(spawned, ", ") else "none"}`)

	task.spawn(function()
		while true do
			local dt = task.wait(BRAIN_TICK)
			for _, enemy in enemies do
				local brain = enemy.brain
				if brain and not enemy.dead and CombatState.IsAlive(enemy.state) then
					local ok, err = pcall(brain.Tick, enemy, dt)
					if not ok then
						warn(`[EnemyService] {enemy.model.Name} brain error: {err}`)
					end
				end
			end
		end
	end)
end

return EnemyService
