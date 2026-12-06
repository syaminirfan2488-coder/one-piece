--[[
	EnemyService
	Reusable enemy framework. Every enemy is:
	  * a rig from NPCFactory,
	  * a combatant registered with CombatState (same rules as players),
	  * driven by a Brain function chosen from its archetype,
	  * respawned at its marker after death.

	STEP 2 SCOPE: the framework plus three training archetypes so every combat
	rule can be tested:
	  TrainingDummy - passive, high health: combos, launchers, damage numbers
	  GuardDummy    - always blocks: chip damage, guard break, Heavy
	  SparringDummy - throws an M1 chain on a timer: block, perfect block,
	                  counter and dodge practice

	Pirate Soldier, Sword Fighter and Elite (patrol, aggro, attack patterns)
	are Step 7 and plug into the same Archetypes table.

	All brains are ticked from ONE loop (not a Heartbeat per enemy).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ModelUtil = require(ReplicatedStorage.Shared.Utilities.ModelUtil)
local Time = require(ReplicatedStorage.Shared.Utilities.Time)

local CombatState = require(script.Parent.Parent.Combat.CombatState)
local NPCFactory = require(script.Parent.Parent.Utilities.NPCFactory)
local WeaponBuilder = require(script.Parent.Parent.Utilities.WeaponBuilder)
local CombatService = require(script.Parent.CombatService)
local MapService = require(script.Parent.MapService)

local EnemyService = {}

local BRAIN_TICK = 0.15

type Enemy = {
	archetype: string,
	model: Model,
	state: CombatState.State,
	marker: BasePart,
	memory: { [string]: any },
}

type Archetype = {
	Rig: NPCFactory.RigOptions,
	Weapon: string?,
	DamageMultiplier: number?,
	WindupScale: number?, -- slows this enemy's windups into readable telegraphs
	RespawnTime: number,
	Brain: ((self: Enemy, dt: number) -> ())?,
	OnSpawn: ((self: Enemy) -> ())?,
}

local enemies: { [Model]: Enemy } = {}
local enemyFolder: Folder

local function nearestPlayerCharacter(position: Vector3, maxDistance: number): Model?
	local best, bestDistance = nil, maxDistance
	for model, state in CombatState.All() do
		if state.isPlayer and CombatState.IsAlive(state) then
			local distance = (state.root.Position - position).Magnitude
			if distance < bestDistance then
				best, bestDistance = model, distance
			end
		end
	end
	return best
end

local function face(enemy: Enemy, target: Vector3)
	local root = enemy.state.root
	local flat = Vector3.new(target.X, root.Position.Y, target.Z)
	if (flat - root.Position).Magnitude > 0.1 then
		root.CFrame = CFrame.lookAt(root.Position, flat)
	end
end

local Archetypes: { [string]: Archetype } = {
	TrainingDummy = {
		Rig = {
			Name = "Training Dummy",
			Title = "Lv. 1",
			ShirtColor = Color3.fromRGB(160, 130, 90),
			PantsColor = Color3.fromRGB(120, 95, 65),
			SkinColor = Color3.fromRGB(190, 160, 115),
			MaxHealth = 600,
			WalkSpeed = 0,
		},
		RespawnTime = 4,
		OnSpawn = function(self)
			self.state.humanoid.AutoRotate = false
		end,
	},

	GuardDummy = {
		Rig = {
			Name = "Guard Dummy",
			Title = "Blocks",
			ShirtColor = Color3.fromRGB(70, 90, 130),
			PantsColor = Color3.fromRGB(50, 60, 80),
			SkinColor = Color3.fromRGB(190, 160, 115),
			MaxHealth = 600,
			WalkSpeed = 0,
		},
		Weapon = "Cutlass",
		RespawnTime = 4,
		Brain = function(self)
			local target = nearestPlayerCharacter(self.state.root.Position, 30)
			if target then
				face(self, (target :: any).HumanoidRootPart.Position)
			end
			-- Re-raise guard whenever free (after a guard break stun ends).
			if not self.state.blocking and CombatState.CanAct(self.state) then
				CombatService:SetBlock(self.state, true)
			end
		end,
	},

	SparringDummy = {
		Rig = {
			Name = "Sparring Dummy",
			Title = "Attacks",
			ShirtColor = Color3.fromRGB(140, 50, 50),
			PantsColor = Color3.fromRGB(60, 30, 30),
			SkinColor = Color3.fromRGB(190, 160, 115),
			MaxHealth = 600,
			WalkSpeed = 0,
		},
		Weapon = "Cutlass",
		DamageMultiplier = 0.5,
		-- ~0.42s swings: slow enough to block, perfect-block or dodge on sight.
		WindupScale = 3.5,
		RespawnTime = 4,
		Brain = function(self)
			local memory = self.memory
			local now = Time.now()
			local target = nearestPlayerCharacter(self.state.root.Position, 11)
			if not target then
				memory.chain = 0
				return
			end
			local targetRoot = ModelUtil.getRoot(target)
			if not targetRoot then
				return
			end
			face(self, targetRoot.Position)

			-- Pattern: pause 2.2s, then a 3-hit chain (telegraphed by the pause).
			memory.nextChainAt = memory.nextChainAt or now + 2.2
			memory.chain = memory.chain or 0
			if memory.chain == 0 and now >= memory.nextChainAt then
				memory.chain = 3
			end
			if memory.chain > 0 and CombatState.CanAct(self.state) then
				local direction = (targetRoot.Position - self.state.root.Position).Unit
				if CombatService:RequestAttack(self.state, "M1", direction) then
					memory.chain -= 1
					if memory.chain == 0 then
						memory.nextChainAt = now + 2.2
					end
				end
			end
		end,
	},
}

local function spawnEnemy(archetypeName: string, marker: BasePart)
	local archetype = Archetypes[archetypeName]
	local model = NPCFactory.Create(archetype.Rig)
	if not model then
		return
	end
	model:PivotTo(CFrame.new(marker.Position) * CFrame.Angles(0, math.pi, 0))
	model.Parent = enemyFolder
	NPCFactory.TakeOwnership(model)

	if archetype.Weapon then
		WeaponBuilder.Equip(model, archetype.Weapon)
	end

	local state = CombatState.Register(model, nil)
	if not state then
		model:Destroy()
		return
	end
	state.damageMultiplier = archetype.DamageMultiplier or 1
	state.windupScale = archetype.WindupScale or 1

	local enemy: Enemy = {
		archetype = archetypeName,
		model = model,
		state = state,
		marker = marker,
		memory = {},
	}
	enemies[model] = enemy
	if archetype.OnSpawn then
		archetype.OnSpawn(enemy)
	end

	state.humanoid.Died:Once(function()
		enemies[model] = nil
		task.delay(1.5, function()
			CombatState.Unregister(model)
			model:Destroy()
		end)
		task.delay(archetype.RespawnTime, spawnEnemy, archetypeName, marker)
	end)
end

function EnemyService:GetEnemy(model: Model): Enemy?
	return enemies[model]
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
end

function EnemyService:Start()
	for archetypeName in Archetypes do
		for _, marker in MapService:GetMarkers(archetypeName) do
			task.spawn(spawnEnemy, archetypeName, marker)
		end
	end

	task.spawn(function()
		while true do
			local dt = task.wait(BRAIN_TICK)
			for _, enemy in enemies do
				local brain = Archetypes[enemy.archetype].Brain
				if brain and CombatState.IsAlive(enemy.state) then
					local ok, err = pcall(brain, enemy, dt)
					if not ok then
						warn(`[EnemyService] {enemy.model.Name} brain error: {err}`)
					end
				end
			end
		end
	end)
end

return EnemyService
