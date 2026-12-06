--[[
	BossService
	THE IRON CAPTAIN encounter. The boss is an ordinary EnemyService enemy
	(archetype "IronCaptain") whose brain is registered here, so it fights
	through CombatService like everything else: its swings can be blocked,
	perfect-blocked, dodged; its poise breaks into a stagger.

	Encounter states
	  Dormant     waiting at its spawn, invulnerable, until a player enters
	  Intro       roar, boss bar appears (IntroDuration). Boss invulnerable,
	              players keep full control
	  Active      choosing and running attack patterns
	  Transition  phase change: current pattern cancelled, roar, new phase
	              parameters applied (faster windups, more poise, new moves)
	  Defeated    defeat sequence; rewards paid; respawn after RespawnTime

	Reset: if no living participant stays in the arena for ResetGrace
	seconds, the boss despawns and a fresh one spawns (full health, no
	carried damage attribution).

	Patterns (BossConfig.Patterns) are coroutines that check a cancel token
	between every step: a stagger, phase change, reset or death stops them at
	once, and CombatService removes any telegraph still on the ground.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BossConfig = require(ReplicatedStorage.Shared.Config.BossConfig)
local EnemyConfig = require(ReplicatedStorage.Shared.Config.EnemyConfig)
local PlayerConfig = require(ReplicatedStorage.Shared.Config.PlayerConfig)
local Net = require(ReplicatedStorage.Shared.Utilities.Net)
local Physics = require(ReplicatedStorage.Shared.Combat.Physics)
local Signal = require(ReplicatedStorage.Shared.Utilities.Signal)
local Time = require(ReplicatedStorage.Shared.Utilities.Time)

local AIUtil = require(script.Parent.Parent.AI.AIUtil)
local BossLogic = require(script.Parent.Parent.AI.BossLogic)
local CombatState = require(script.Parent.Parent.Combat.CombatState)
local CharacterService = require(script.Parent.CharacterService)
local CombatService = require(script.Parent.CombatService)
local EnemyService = require(script.Parent.EnemyService)
local MapService = require(script.Parent.MapService)
local RewardService = require(script.Parent.RewardService)

local BossService = {}
BossService.StatusChanged = Signal.new() -- (status)
BossService.Defeated = Signal.new() -- (participants: { Player })

local ARCHETYPE = "IronCaptain"
local MONITOR_TICK = 0.25
local RESET_RESPAWN_DELAY = 3
local LEAVE_PADDING = 6 -- participants leave the fight beyond Radius + this

type Status = "Dormant" | "Intro" | "Active" | "Transition" | "Defeated"

local encounter = {
	status = "Dormant" :: Status,
	enemy = nil :: EnemyService.Enemy?,
	phase = 1,
	participants = {} :: { [Player]: boolean }, -- currently in the fight
	everParticipated = {} :: { [Player]: boolean }, -- for reward validation
	patternToken = 0,
	patternRunning = false,
	readyAt = {} :: { [string]: number },
	nextPatternAt = 0,
	emptySince = nil :: number?,
}

local arenaCenter: Vector3? = nil
local spawnCFrame: CFrame? = nil
local random = Random.new()

-- Helpers -----------------------------------------------------------------------

local function setStatus(status: Status)
	encounter.status = status
	if encounter.enemy then
		encounter.enemy.model:SetAttribute("BossStatus", status)
	end
	BossService.StatusChanged:Fire(status)
end

local function phaseData()
	return BossConfig.Phases[encounter.phase]
end

local function inArena(position: Vector3, padding: number): boolean
	local centre = arenaCenter :: Vector3
	return AIUtil.flatDistance(position, centre) <= BossConfig.Arena.Radius + padding
		and math.abs(position.Y - centre.Y) < 30
end

local function livingCharacterState(player: Player): CombatState.State?
	local state = CombatState.Get(player.Character)
	if state and CombatState.IsAlive(state) then
		return state
	end
	return nil
end

local function sendTo(player: Player, kind: string, ...)
	Net.UI:FireClient(player, kind, ...)
end

local function sendStart(player: Player)
	local enemy = encounter.enemy
	if not enemy then
		return
	end
	local intro = if encounter.status == "Intro" then BossConfig.IntroDuration else 0
	sendTo(
		player,
		Net.UIEvents.BossStart,
		enemy.model,
		BossConfig.DisplayName,
		BossConfig.Title,
		#BossConfig.Phases,
		intro
	)
	if encounter.phase > 1 then
		sendTo(player, Net.UIEvents.BossPhase, enemy.model, encounter.phase, phaseData().Name, 0)
	end
end

local function cancelPattern(pause: number?)
	encounter.patternToken += 1
	encounter.patternRunning = false
	encounter.nextPatternAt = Time.now() + (pause or 0)
end

local function applyPhase(index: number)
	local enemy = encounter.enemy :: EnemyService.Enemy
	local phase = BossConfig.Phases[index]
	encounter.phase = index
	enemy.state.windupScale = phase.WindupScale
	enemy.state.damageMultiplier = phase.DamageMultiplier
	enemy.state.humanoid.WalkSpeed = phase.WalkSpeed
	CombatState.SetPoise(enemy.state, phase.Poise, phase.Poise)
	enemy.model:SetAttribute("BossPhase", index)
	-- Presentation only (boss HUD status icons and threat); gameplay reads the
	-- values above, never these attributes.
	enemy.model:SetAttribute("BossDamageMultiplier", phase.DamageMultiplier)
	enemy.model:SetAttribute("BossSpeedScale", phase.WindupScale)
	enemy.model:SetAttribute("BossThreat", BossConfig.Presentation.ThreatByPhase[index])
end

-- Static boss HUD data, copied onto the model so the client HUD is driven by
-- the boss itself rather than by a hardcoded boss.
local function applyPresentation(model: Model)
	local presentation = BossConfig.Presentation
	local thresholds = {}
	for i = 1, #BossConfig.Phases - 1 do
		table.insert(thresholds, tostring(BossConfig.Phases[i].HealthAbove))
	end
	model:SetAttribute("BossLevel", presentation.Level)
	model:SetAttribute("BossType", presentation.Type)
	model:SetAttribute("BossPortrait", presentation.Portrait)
	model:SetAttribute("BossPhaseCount", #BossConfig.Phases)
	model:SetAttribute("BossPhaseThresholds", table.concat(thresholds, ","))
end

-- Pattern steps (run inside a pattern coroutine) ------------------------------

type Context = {
	enemy: EnemyService.Enemy,
	state: CombatState.State,
	target: CombatState.State,
	live: () -> boolean,
}

-- Waits until the boss can act again. false if the pattern was cancelled.
local function waitFree(ctx: Context, timeout: number?): boolean
	local deadline = os.clock() + (timeout or 4)
	while ctx.live() do
		if CombatState.CanAct(ctx.state) then
			return true
		end
		if os.clock() > deadline then
			return false
		end
		task.wait(0.05)
	end
	return false
end

local function retarget(ctx: Context)
	if not CombatState.IsAlive(ctx.target) or not encounter.participants[ctx.target.player :: Player] then
		local nearest = AIUtil.nearestPlayer(ctx.state.root.Position, 200, function(candidate)
			return encounter.participants[candidate.player :: Player] == true
		end)
		if nearest then
			ctx.target = nearest
		end
	end
end

local function approach(ctx: Context, range: number, timeout: number): boolean
	local deadline = os.clock() + timeout
	while ctx.live() and os.clock() < deadline do
		retarget(ctx)
		local targetPosition = ctx.target.root.Position
		if AIUtil.flatDistance(ctx.state.root.Position, targetPosition) <= range then
			AIUtil.stop(ctx.state)
			return true
		end
		AIUtil.moveTo(ctx.state, targetPosition, phaseData().WalkSpeed)
		task.wait(0.1)
	end
	AIUtil.stop(ctx.state)
	return false
end

local function swing(ctx: Context, attackId: string): boolean
	if not waitFree(ctx) then
		return false
	end
	retarget(ctx)
	local direction = AIUtil.directionTo(ctx.state.root.Position, ctx.target.root.Position)
	AIUtil.face(ctx.state, ctx.target.root.Position)
	return CombatService:RequestNamedAttack(ctx.state, attackId, direction)
end

local function slam(ctx: Context, radiusScale: number): boolean
	if not waitFree(ctx) then
		return false
	end
	local radius = BossConfig.Shapes.SlamRadius * phaseData().SlamRadiusScale * radiusScale
	return CombatService:ExecuteShapedAttack(ctx.state, "IC_Slam", {
		{ kind = "Circle", position = ctx.state.root.Position, radius = radius },
	}) ~= nil
end

-- Length of a straight charge from `origin` along `direction` that stays inside the arena.
local function laneLengthInside(origin: Vector3, direction: Vector3, wanted: number): number
	local centre = arenaCenter :: Vector3
	local radius = BossConfig.Arena.Radius - 2
	local offset = Vector3.new(origin.X - centre.X, 0, origin.Z - centre.Z)
	-- Solve |offset + direction * t| = radius for t >= 0.
	local b = offset:Dot(direction)
	local c = offset:Dot(offset) - radius * radius
	local discriminant = b * b - c
	if discriminant <= 0 then
		return 10
	end
	return math.clamp(-b + math.sqrt(discriminant), 10, wanted)
end

local function charge(ctx: Context): boolean
	if not waitFree(ctx) then
		return false
	end
	retarget(ctx)
	local shapes = BossConfig.Shapes
	local origin = ctx.state.root.Position
	local direction = AIUtil.directionTo(origin, ctx.target.root.Position)
	local length = laneLengthInside(origin, direction, shapes.ChargeLength)
	local root = ctx.state.root
	return CombatService:ExecuteShapedAttack(ctx.state, "IC_Charge", {
		{
			kind = "Lane",
			position = origin,
			direction = direction,
			length = length,
			width = shapes.ChargeWidth,
		},
	}, {
		onImpact = function()
			-- The captain barrels down the marked lane.
			Physics.Burst(root, direction * shapes.ChargeSpeed, length / shapes.ChargeSpeed)
		end,
	}) ~= nil
end

local function anchorfall(ctx: Context): boolean
	if not waitFree(ctx) then
		return false
	end
	local targets = {}
	for player in encounter.participants do
		local state = livingCharacterState(player)
		if state then
			table.insert(targets, state.root.Position)
		end
	end
	if #targets == 0 then
		return false
	end
	local shapes = {}
	local count = BossConfig.Shapes.AnchorfallImpacts
	for i = 1, count do
		-- Cycle through players; each impact is aimed where they stood when it was cast.
		table.insert(shapes, {
			kind = "Circle",
			position = targets[(i - 1) % #targets + 1],
			radius = BossConfig.Shapes.AnchorfallRadius,
			delay = (i - 1) * 0.45,
		})
	end
	return CombatService:ExecuteShapedAttack(ctx.state, "IC_Anchorfall", shapes, { extraBusy = 0.4 }) ~= nil
end

local PATTERNS: { [string]: (Context) -> () } = {
	CleaveCombo = function(ctx)
		if not approach(ctx, 8, 2.5) then
			return
		end
		for _, attackId in { "IC_Cleave1", "IC_Cleave2", "IC_Cleave3" } do
			if not swing(ctx, attackId) then
				return
			end
		end
		waitFree(ctx)
	end,
	Slam = function(ctx)
		approach(ctx, 9, 1.2)
		slam(ctx, 1)
		waitFree(ctx)
	end,
	Charge = function(ctx)
		charge(ctx)
		waitFree(ctx)
	end,
	DoubleSlam = function(ctx)
		approach(ctx, 9, 1.2)
		if slam(ctx, 1) then
			slam(ctx, 1.35)
		end
		waitFree(ctx)
	end,
	ChargeSlam = function(ctx)
		if charge(ctx) then
			slam(ctx, 1)
		end
		waitFree(ctx)
	end,
	Anchorfall = function(ctx)
		anchorfall(ctx)
		waitFree(ctx, 6)
	end,
}

local function runPattern(name: string, target: CombatState.State)
	local enemy = encounter.enemy :: EnemyService.Enemy
	encounter.patternToken += 1
	local token = encounter.patternToken
	encounter.patternRunning = true
	encounter.readyAt[name] = Time.now() + BossConfig.Patterns[name].Cooldown
	enemy.model:SetAttribute("BossPattern", name)

	local ctx: Context = {
		enemy = enemy,
		state = enemy.state,
		target = target,
		live = function()
			return encounter.patternToken == token
				and encounter.status == "Active"
				and encounter.enemy == enemy
				and CombatState.IsAlive(enemy.state)
		end,
	}
	task.spawn(function()
		local ok, err = pcall(PATTERNS[name], ctx)
		if not ok then
			warn(`[BossService] pattern {name} failed: {err}`)
		end
		if encounter.patternToken == token then
			encounter.patternRunning = false
			local pause = phaseData().PatternPause
			encounter.nextPatternAt = Time.now() + random:NextNumber(pause[1], pause[2])
		end
	end)
end

-- Brain (ticked by EnemyService) ---------------------------------------------

local Brain = {}

function Brain.OnSpawn(enemy)
	enemy.state.humanoid.AutoRotate = true
end

function Brain.Tick(enemy)
	if enemy ~= encounter.enemy or encounter.status ~= "Active" then
		AIUtil.stop(enemy.state)
		return
	end
	local state = enemy.state
	local _, why = CombatState.CanAct(state)
	if why == "stunned" or why == "knocked down" or encounter.patternRunning then
		return
	end

	local target = AIUtil.nearestPlayer(state.root.Position, 200, function(candidate)
		return encounter.participants[candidate.player :: Player] == true
	end)
	if not target then
		AIUtil.stop(state)
		return
	end
	local now = Time.now()
	local distance = AIUtil.flatDistance(state.root.Position, target.root.Position)
	AIUtil.face(state, target.root.Position)

	if now < encounter.nextPatternAt then
		-- Between patterns: close distance slowly, never stand still at range.
		if distance > 10 then
			AIUtil.moveTo(state, target.root.Position, phaseData().WalkSpeed * 0.6)
		else
			AIUtil.stop(state)
		end
		return
	end
	local name = BossLogic.choosePattern(encounter.phase, distance, now, encounter.readyAt, function(total)
		return random:NextNumber(0, total)
	end)
	if name then
		runPattern(name, target)
	else
		AIUtil.moveTo(state, target.root.Position, phaseData().WalkSpeed)
	end
end

-- Encounter flow ------------------------------------------------------------------

local function spawnBoss()
	if not spawnCFrame then
		return
	end
	encounter.enemy = EnemyService:Spawn(ARCHETYPE, spawnCFrame, { respawn = false })
	encounter.participants = {}
	encounter.everParticipated = {}
	encounter.readyAt = {}
	encounter.emptySince = nil
	cancelPattern()
	if encounter.enemy then
		applyPresentation(encounter.enemy.model)
		applyPhase(1)
		CombatState.SetInvulnerable(encounter.enemy.state, true)
		local humanoid = encounter.enemy.state.humanoid
		humanoid.HealthChanged:Connect(function(health)
			if encounter.status ~= "Active" or health <= 0 then
				return
			end
			local nextPhase = BossLogic.nextPhase(encounter.phase, health / math.max(humanoid.MaxHealth, 1))
			if nextPhase > encounter.phase then
				BossService:_transition(nextPhase)
			end
		end)
	end
	setStatus("Dormant")
end

local function addParticipant(player: Player)
	if encounter.participants[player] then
		return
	end
	encounter.participants[player] = true
	encounter.everParticipated[player] = true
	sendStart(player)
end

local function removeParticipant(player: Player, reason: string)
	if not encounter.participants[player] then
		return
	end
	encounter.participants[player] = nil
	if player.Parent == Players and encounter.enemy then
		sendTo(player, Net.UIEvents.BossEnd, encounter.enemy.model, reason)
	end
end

function BossService:_startIntro()
	local enemy = encounter.enemy :: EnemyService.Enemy
	setStatus("Intro")
	for _, player in Players:GetPlayers() do
		local state = livingCharacterState(player)
		if state and inArena(state.root.Position, 0) then
			addParticipant(player)
		end
	end
	task.delay(BossConfig.IntroDuration, function()
		if encounter.enemy == enemy and encounter.status == "Intro" then
			CombatState.SetInvulnerable(enemy.state, false)
			encounter.nextPatternAt = Time.now() + 0.4
			setStatus("Active")
		end
	end)
end

function BossService:_transition(nextPhase: number)
	local enemy = encounter.enemy :: EnemyService.Enemy
	local duration = BossConfig.TransitionDuration[nextPhase] or 2
	setStatus("Transition")
	cancelPattern()
	CombatService:CancelAttack(enemy.state)
	CombatState.SetBlocking(enemy.state, false)
	CombatState.SetInvulnerable(enemy.state, true)
	AIUtil.stop(enemy.state)
	applyPhase(nextPhase)
	for player in encounter.participants do
		sendTo(player, Net.UIEvents.BossPhase, enemy.model, nextPhase, phaseData().Name, duration)
		-- Breather: every fighter recovers some health while the boss roars.
		CharacterService:Heal(player, PlayerConfig.Healing.OnBossPhase)
	end
	-- Harmless shockwave for readability: the roar, not a hit.
	Net.VFX:FireAllClients(Net.VFXEvents.Shockwave, enemy.state.root.Position, 18, "Roar")
	task.delay(duration, function()
		if
			encounter.enemy == enemy
			and encounter.status == "Transition"
			and CombatState.IsAlive(enemy.state)
		then
			CombatState.SetInvulnerable(enemy.state, false)
			encounter.nextPatternAt = Time.now() + 0.5
			setStatus("Active")
		end
	end)
end

function BossService:_reset()
	local enemy = encounter.enemy
	for player in table.clone(encounter.participants) do
		removeParticipant(player, "Reset")
	end
	cancelPattern()
	encounter.enemy = nil
	setStatus("Dormant")
	if enemy then
		EnemyService:Despawn(enemy)
	end
	task.delay(RESET_RESPAWN_DELAY, function()
		if encounter.enemy == nil then
			spawnBoss()
		end
	end)
end

local function onBossDied(enemy: EnemyService.Enemy)
	setStatus("Defeated")
	cancelPattern()
	local everyone = {}
	for player in encounter.everParticipated do
		if player.Parent == Players then
			table.insert(everyone, player)
			sendTo(player, Net.UIEvents.BossEnd, enemy.model, "Defeated")
		end
	end
	encounter.participants = {}

	RewardService:Grant(enemy, {
		kind = "Boss",
		base = BossConfig.Rewards,
		firstClearBonus = BossConfig.FirstClearBonus,
		minShare = BossConfig.MinContributionShare,
		filter = function(player)
			return encounter.everParticipated[player] == true
		end,
	})
	BossService.Defeated:Fire(everyone)

	task.delay(enemy.config.RespawnTime, function()
		if encounter.enemy == enemy then
			encounter.enemy = nil
			spawnBoss()
		end
	end)
end

local function monitor()
	local enemy = encounter.enemy
	if not enemy or not arenaCenter then
		return
	end
	local status = encounter.status

	if status == "Dormant" then
		for _, player in Players:GetPlayers() do
			local state = livingCharacterState(player)
			if state and inArena(state.root.Position, 0) then
				BossService:_startIntro()
				return
			end
		end
		return
	end
	if status == "Defeated" then
		return
	end

	-- Join / leave the fight.
	for _, player in Players:GetPlayers() do
		local state = livingCharacterState(player)
		if state and inArena(state.root.Position, 0) then
			addParticipant(player)
		elseif encounter.participants[player] then
			if not state then
				removeParticipant(player, "Died")
			elseif not inArena(state.root.Position, LEAVE_PADDING) then
				removeParticipant(player, "Left")
			end
		end
	end

	if next(encounter.participants) == nil then
		local now = Time.now()
		encounter.emptySince = encounter.emptySince or now
		if now - (encounter.emptySince :: number) >= BossConfig.Arena.ResetGrace then
			BossService:_reset()
		end
		return
	end
	encounter.emptySince = nil

	-- Leash: knocked or charged out of the arena -> back to the spawn point.
	if not inArena(enemy.state.root.Position, BossConfig.Arena.LeashPadding) and spawnCFrame then
		cancelPattern(0.5)
		CombatService:CancelAttack(enemy.state)
		enemy.model:PivotTo(spawnCFrame)
	end
end

-- Public API --------------------------------------------------------------------

function BossService:GetStatus(): Status
	return encounter.status
end

function BossService:GetBoss(): EnemyService.Enemy?
	return encounter.enemy
end

function BossService:IsParticipant(player: Player): boolean
	return encounter.participants[player] == true
end

function BossService:Init()
	assert(EnemyConfig.Archetypes[ARCHETYPE], "[BossService] IronCaptain archetype missing")
	EnemyService:RegisterBrain(ARCHETYPE, Brain)

	EnemyService.Staggered:Connect(function(enemy, duration)
		if enemy == encounter.enemy then
			cancelPattern(duration + 0.3)
		end
	end)
	EnemyService.Died:Connect(function(enemy)
		if enemy == encounter.enemy then
			onBossDied(enemy)
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		encounter.participants[player] = nil
		encounter.everParticipated[player] = nil
	end)
end

function BossService:Start()
	local centre = MapService:GetMarkers("BossArenaCenter")[1]
	local spawn = MapService:GetMarkers(ARCHETYPE)[1]
	if not centre or not spawn then
		warn("[BossService] no BossArenaCenter / IronCaptain markers in the map: boss disabled")
		return
	end
	arenaCenter = centre.Position
	spawnCFrame = CFrame.new(spawn.Position) * CFrame.Angles(0, spawn:GetAttribute("Yaw") or math.pi, 0)
	spawnBoss()

	task.spawn(function()
		while true do
			task.wait(MONITOR_TICK)
			local ok, err = pcall(monitor)
			if not ok then
				warn(`[BossService] monitor error: {err}`)
			end
		end
	end)
end

return BossService
