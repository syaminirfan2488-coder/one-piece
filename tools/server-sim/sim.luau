--[[
	Server simulation: boots the REAL server scripts (src/server, src/shared)
	on the fake engine in engine.luau / world.luau, adds a bot player and
	plays the intended route: WEST Veteran -> EAST Elite -> NORTH Iron Captain.

	Run with: tools/server-sim/run.sh
	This is a headless approximation, NOT a Roblox Studio test.
]]

local ROOT = __SIM_ROOT
local SIM = ROOT .. "/tools/server-sim"
local function load(name)
	local chunk = __compile(__readFile(SIM .. "/" .. name), name)
	return chunk()
end

local E = load("engine.luau")
if __SIM_API then
	E.installApi(__compile(__readFile(__SIM_API), "api.luau")())
	E.rawPrint("Strict mode: members, property types and enums are checked against the Roblox API dump")
else
	E.rawPrint("Lenient mode: no API dump given (set ROBLOX_API_DUMP to check members against the real API)")
end
local fileList = string.split(__readFile(__SIM_FILES), "\n")
local W = load("world.luau")(E, ROOT, fileList)

E.quiet = __SIM_QUIET == true
local results = {}
local function check(id, name, ok, detail)
	table.insert(results, { id = id, name = name, ok = ok, detail = detail or "" })
	E.rawPrint(
		string.format(
			"%s  %-4s %s%s",
			if ok then "PASS" else "FAIL",
			id,
			name,
			if detail and detail ~= "" then "  (" .. detail .. ")" else ""
		)
	)
end

local Layout = W.require(W.ServerScriptService.Server.Map.IslandLayout)
E.groundY = Layout.GroundY

-- Boot ----------------------------------------------------------------------
E.rawPrint("== Boot ==")
W.runScript(W.ServerScriptService.Server.Bootstrap)
E.runUntil(0.5, W.step)
W.buildGrid()
W.settleAll()
E.runUntil(3, W.step)

local ReplicatedStorage = W.ReplicatedStorage
check("0.1", "server boot completed (ServerReady)", ReplicatedStorage:GetAttribute("ServerReady") == true)
check("0.2", "no runtime errors during boot", #E.errors == 0, #E.errors > 0 and E.errors[1].msg or nil)

local Server = W.ServerScriptService.Server
local CombatState = W.require(Server.Combat.CombatState)
local EnemyService = W.require(Server.Services.EnemyService)
local CombatConfig = W.require(ReplicatedStorage.Shared.Config.CombatConfig)
local BossService = W.require(Server.Services.BossService)
local CombatService = W.require(Server.Services.CombatService)
local damageByAttack = {}
CombatService.HitResolved:Connect(function(attacker, victim, damage, result, attackId)
	if victim.isPlayer and attacker.model:GetAttribute("Archetype") == "IronCaptain" then
		local key = `{attackId or "?"}:{result}`
		damageByAttack[key] = (damageByAttack[key] or 0) + (damage or 0)
	end
end)

local function enemiesByArchetype()
	local found = {}
	for model, enemy in EnemyService:All() do
		if not enemy.dead then
			found[enemy.archetype] = found[enemy.archetype] or {}
			table.insert(found[enemy.archetype], enemy)
		end
	end
	return found
end

local found = enemiesByArchetype()
local summary = {}
for archetype, list in found do
	local p = list[1].state.root.Position
	table.insert(summary, `{archetype} x{#list} @({math.floor(p.X)},{math.floor(p.Y)},{math.floor(p.Z)})`)
end
table.sort(summary)
E.rawPrint("  spawned: " .. table.concat(summary, "; "))
check(
	"F.1",
	"exactly one Veteran, one Elite and one Iron Captain",
	found.Veteran
		and #found.Veteran == 1
		and found.Elite
		and #found.Elite == 1
		and found.IronCaptain
		and #found.IronCaptain == 1,
	table.concat(summary, "; ")
)
local homes = {}
for archetype, list in found do
	homes[archetype] = list[1].state.root.Position
end
check(
	"F.2",
	"Veteran is WEST, Elite is EAST, boss is NORTH",
	homes.Veteran
		and homes.Elite
		and homes.IronCaptain
		and homes.Veteran.X < -40
		and homes.Elite.X > 40
		and homes.IronCaptain.Z < -60
)

-- Player joins ----------------------------------------------------------------
E.rawPrint("== Player joins ==")
local player = W.addPlayer("Bot")
E.runUntil(E.now() + 3, W.step)
local function character()
	return player.Character
end
local function myState()
	return CombatState.Get(character())
end
local function myHumanoid()
	return character() and character():FindFirstChildOfClass("Humanoid")
end
local function myRoot()
	return character() and character():FindFirstChild("HumanoidRootPart")
end
check("G.1", "player character is a registered combatant right after spawning", myState() ~= nil)
local spawnPos = myRoot().Position
E.rawPrint(
	`  spawned at ({math.floor(spawnPos.X)}, {math.floor(spawnPos.Y)}, {math.floor(spawnPos.Z)}), HP {myHumanoid().Health}/{myHumanoid().MaxHealth}`
)

-- Remote log listeners ----------------------------------------------------------------
local uiEvents = {}
local telegraphs = {} -- enemy model -> { at = impact time }
local rejections = {}
table.insert(W.remoteListeners, function(entry)
	if entry.remote == "UIEvent" and (entry.target == player or entry.target == "all") then
		table.insert(uiEvents, { t = entry.t, name = entry.args[1], args = entry.args })
	elseif entry.remote == "VFXEvent" and entry.args[1] == "Attack" then
		local model = entry.args[2]
		if model ~= character() then
			telegraphs[model] = { at = entry.t + (entry.args[4] or 0), attackId = entry.args[3] }
		end
	elseif entry.remote == "CombatRemote" and entry.target == player and entry.args[1] == "Rejected" then
		rejections[tostring(entry.args[2])] = (rejections[tostring(entry.args[2])] or 0) + 1
	end
end)

-- Bot helpers ---------------------------------------------------------------------
local stats = { deaths = 0, damageTaken = 0, m1Sent = 0, dodges = 0 }
local lastHealth = myHumanoid().Health
local trackedHumanoid = myHumanoid()
local function trackPlayerHealth()
	local humanoid = myHumanoid()
	if humanoid ~= trackedHumanoid then
		trackedHumanoid = humanoid
		lastHealth = humanoid and humanoid.Health or 0
		return
	end
	if humanoid then
		if humanoid.Health < lastHealth then
			stats.damageTaken += lastHealth - humanoid.Health
		end
		if humanoid.Health <= 0 and lastHealth > 0 then
			stats.deaths += 1
			E.rawPrint(string.format("  [%7.2f] player died (%d deaths)", E.now(), stats.deaths))
		end
		lastHealth = humanoid.Health
	end
end

local function face(position)
	local root = myRoot()
	if not root then
		return
	end
	local p = root.Position
	local flat = Vector3.new(position.X, p.Y, position.Z)
	if (flat - p).Magnitude > 0.05 then
		root.CFrame = CFrame.lookAt(p, flat)
	end
end

local function flatDistance(a, b)
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

-- Walks to a point (the server sees normal walking; no teleports).
local function walkTo(position, maxTime)
	local deadline = E.now() + (maxTime or 60)
	while E.now() < deadline do
		local humanoid, root = myHumanoid(), myRoot()
		if humanoid and root and humanoid.Health > 0 then
			if flatDistance(root.Position, position) < 2 then
				return true
			end
			humanoid:MoveTo(position)
		end
		E.runUntil(E.now() + 0.2, function(dt)
			W.step(dt)
			trackPlayerHealth()
		end)
	end
	return false
end

local nextM1 = 0
local dodgePlanned = {}
-- One frame of fighting `enemy`: close in, face it, M1, dodge telegraphs.
local function fightStep(enemy, options)
	local humanoid, root = myHumanoid(), myRoot()
	if not humanoid or not root or humanoid.Health <= 0 then
		return
	end
	local target = enemy.state.root.Position
	local distance = flatDistance(root.Position, target)
	if distance > 4 then
		humanoid:MoveTo(target)
	else
		humanoid:MoveTo(root.Position)
	end
	face(target)
	if options.dodge then
		local tele = telegraphs[enemy.model]
		if tele and not dodgePlanned[tele] and tele.at - E.now() < 0.2 and tele.at > E.now() then
			dodgePlanned[tele] = true
			local away = (root.Position - target)
			away = Vector3.new(away.X, 0, away.Z)
			away = if away.Magnitude > 0.1 then away.Unit else Vector3.new(0, 0, 1)
			W.fireServer(player, "CombatRemote", "Dodge", { dir = away })
			stats.dodges += 1
		end
	end
	if distance <= 6 and E.now() >= nextM1 then
		nextM1 = E.now() + 0.2
		local look = root.CFrame.LookVector
		W.fireServer(player, "CombatRemote", "M1", { dir = Vector3.new(look.X, 0, look.Z).Unit })
		stats.m1Sent += 1
	end
end

local function hpOf(enemy)
	return enemy.state.humanoid.Health
end

-- Fight until the enemy dies or time runs out. Returns a report.
local function fight(enemy, options)
	local report = { start = E.now(), enemyHpStart = hpOf(enemy), enemyHpMin = hpOf(enemy), died = false }
	local deathsBefore, takenBefore = stats.deaths, stats.damageTaken
	local deadline = E.now() + (options.maxTime or 180)
	report.resets = 0
	while E.now() < deadline do
		if hpOf(enemy) <= 0 then
			report.died = true
			break
		end
		if enemy.dead and options.reacquire then
			-- Despawned without dying (boss reset after the player fell): fight the new one.
			local fresh = options.reacquire()
			if fresh and fresh ~= enemy then
				enemy = fresh
				report.resets += 1
				report.enemyHpStart = hpOf(enemy)
				report.enemyHpMin = hpOf(enemy)
			end
		elseif enemy.dead then
			report.died = true
			break
		end
		local humanoid = myHumanoid()
		if not humanoid or humanoid.Health <= 0 then
			-- dead: wait for respawn, then walk back
			E.runUntil(E.now() + 0.5, function(dt)
				W.step(dt)
				trackPlayerHealth()
			end)
			if myHumanoid() and myHumanoid().Health > 0 and options.returnPoint then
				walkTo(options.returnPoint, 60)
			end
		else
			fightStep(enemy, options)
			E.runUntil(E.now() + 1 / 30, function(dt)
				W.step(dt)
				trackPlayerHealth()
			end)
		end
		report.enemyHpMin = math.min(report.enemyHpMin, hpOf(enemy))
		if
			options.dieBelow
			and not report.forcedDeath
			and hpOf(enemy) < enemy.state.humanoid.MaxHealth * options.dieBelow
		then
			-- Scripted death: the player falls mid-fight, respawns and must come back.
			report.forcedDeath = true
			local humanoid = myHumanoid()
			if humanoid then
				humanoid.Health = 0
			end
		end
	end
	report.duration = E.now() - report.start
	report.deaths = stats.deaths - deathsBefore
	report.damageTaken = stats.damageTaken - takenBefore
	return report
end

local function enemyOf(archetype)
	local list = enemiesByArchetype()[archetype]
	return list and list[1]
end

local function standStill(seconds)
	local humanoid, root = myHumanoid(), myRoot()
	if humanoid and root then
		humanoid:MoveTo(root.Position)
	end
	E.runUntil(E.now() + seconds, function(dt)
		W.step(dt)
		trackPlayerHealth()
	end)
end

if __SIM_DEBUG then
	CombatConfig.Debug.LogHits = true
	local Hitbox = W.require(Server.Combat.Hitbox)
	local original = Hitbox.QueryBox
	Hitbox.QueryBox = function(cframe, size, exclude)
		local result = original(cframe, size, exclude)
		local attacker = exclude[1]
		local root = myRoot()
		if attacker and attacker ~= character() and root then
			local localPos = cframe:PointToObjectSpace(root.Position)
			E.rawPrint(
				string.format(
					"  [%7.2f] %s swing: box centre (%.1f, %.1f, %.1f) player in box space (%.1f, %.1f, %.1f) hits %s",
					E.now(),
					attacker.Name,
					cframe.X,
					cframe.Y,
					cframe.Z,
					localPos.X,
					localPos.Y,
					localPos.Z,
					(function()
						local names = {}
						for _, m in result do
							local st = CombatState.Get(m)
							table.insert(
								names,
								m.Name
									.. "(alive="
									.. tostring(st and CombatState.IsAlive(st))
									.. ",hp="
									.. tostring(st and st.humanoid.Health)
									.. ")"
							)
						end
						return table.concat(names, ",")
					end)()
				)
			)
		end
		return result
	end
end

-- A: Veteran ------------------------------------------------------------------
E.rawPrint("== A: WEST Veteran ==")
local veteran = enemyOf("Veteran")
local vHome = veteran.state.root.Position
-- Approach to just inside its detection range and stand still: it must come to us.
local approach = vHome + (Vector3.new(spawnPos.X, vHome.Y, spawnPos.Z) - vHome).Unit * 18
walkTo(approach, 60)
local hpBefore = myHumanoid().Health
local takenBefore = stats.damageTaken
local stateSeen = {}
local conn = veteran.model:GetAttributeChangedSignal("AIState"):Connect(function()
	stateSeen[tostring(veteran.model:GetAttribute("AIState"))] = true
end)
standStill(12)
conn:Disconnect()
local seenList = {}
for k in stateSeen do
	table.insert(seenList, k)
end
table.sort(seenList)
local moved = flatDistance(veteran.state.root.Position, vHome)
check(
	"A.1",
	"Veteran detects the player and walks to them",
	moved > 3,
	`moved {string.format("%.1f", moved)} studs; states: {table.concat(seenList, ",")}`
)
check(
	"A.2",
	"Veteran's attacks damage the player",
	stats.damageTaken > takenBefore,
	`took {string.format("%.1f", stats.damageTaken - takenBefore)} damage (HP {hpBefore} -> {string.format(
		"%.1f",
		myHumanoid().Health
	)} after regen)`
)
local vReport = fight(veteran, { maxTime = 120, returnPoint = approach })
check(
	"A.3",
	"player hits lower the Veteran's HP",
	vReport.enemyHpMin < vReport.enemyHpStart,
	`HP {vReport.enemyHpStart} -> {string.format("%.0f", vReport.enemyHpMin)}`
)
check(
	"A.4",
	"Veteran can be defeated",
	vReport.died,
	string.format(
		"%.1fs, player deaths %d, damage taken %.0f",
		vReport.duration,
		vReport.deaths,
		vReport.damageTaken
	)
)
standStill(2)

-- B: Elite -----------------------------------------------------------------------
E.rawPrint("== B: EAST Elite ==")
local elite = enemyOf("Elite")
local eHome = elite.state.root.Position
local eApproach = eHome + Vector3.new(-20, 0, 0)
walkTo(Vector3.new(0, 0, 0), 60)
walkTo(eApproach, 60)
local eHpBefore = myHumanoid().Health
local eTakenBefore = stats.damageTaken
standStill(10)
local eMoved = flatDistance(elite.state.root.Position, eHome)
check(
	"B.1",
	"Elite detects the player and walks to them",
	eMoved > 3,
	`moved {string.format("%.1f", eMoved)} studs`
)
check(
	"B.2",
	"Elite's attacks damage the player",
	stats.damageTaken > eTakenBefore,
	`took {string.format("%.1f", stats.damageTaken - eTakenBefore)} damage (HP {eHpBefore} -> {string.format(
		"%.1f",
		myHumanoid().Health
	)} after regen)`
)
local eReport = fight(elite, { maxTime = 240, returnPoint = eApproach, dodge = true })
check(
	"B.3",
	"player hits lower the Elite's HP",
	eReport.enemyHpMin < eReport.enemyHpStart,
	`HP {eReport.enemyHpStart} -> {string.format("%.0f", eReport.enemyHpMin)}`
)
check(
	"B.4",
	"Elite can be defeated",
	eReport.died,
	string.format(
		"%.1fs, player deaths %d, damage taken %.0f",
		eReport.duration,
		eReport.deaths,
		eReport.damageTaken
	)
)
standStill(2)

-- C/D/E: Iron Captain -----------------------------------------------------------
E.rawPrint("== C/D/E: NORTH Iron Captain ==")
local boss = enemyOf("IronCaptain")
local bHome = boss.state.root.Position
local arenaCenter = Vector3.new(Layout.Zones.BossArena.x, 0, Layout.Zones.BossArena.z)
walkTo(Vector3.new(0, 0, -20), 60)
local bossHpBefore = myHumanoid().Health
local uiBefore = #uiEvents
walkTo(arenaCenter + Vector3.new(0, 0, 10), 60)
standStill(8)
local bossStarted = false
for i = uiBefore + 1, #uiEvents do
	if uiEvents[i].name == "BossStart" then
		bossStarted = true
	end
end
check("E.1", "entering the arena starts the boss fight (BossStart sent to the HUD)", bossStarted)
local bMoved = flatDistance(boss.state.root.Position, bHome)
check(
	"C.1",
	"boss detects the player and walks to them",
	bMoved > 3,
	`moved {string.format("%.1f", bMoved)} studs`
)
-- The bot is made to fall once at 75% boss HP: it must respawn, walk back
-- and still win (a solo death resets the boss to full health, by design).
local bReport = fight(boss, {
	maxTime = 1200,
	returnPoint = arenaCenter + Vector3.new(0, 0, 10),
	dodge = true,
	dieBelow = 0.75,
	reacquire = function()
		return BossService:GetBoss()
	end,
})
check("C.2", "boss attacks damage the player", bReport.damageTaken > 0 or myHumanoid().Health < bossHpBefore)
check(
	"D.1",
	"player hits lower the boss's HP",
	bReport.enemyHpMin < bReport.enemyHpStart,
	`HP {bReport.enemyHpStart} -> {string.format("%.0f", bReport.enemyHpMin)}`
)
local phases = {}
local ended = nil
for i = uiBefore + 1, #uiEvents do
	local ev = uiEvents[i]
	if ev.name == "BossPhase" then
		table.insert(phases, tostring(ev.args[3]))
	elseif ev.name == "BossEnd" then
		ended = ev.args[3]
	end
end
check("E.2", "boss phases are announced to the HUD", #phases >= 2, table.concat(phases, ","))
check(
	"D.2",
	"boss can be defeated",
	bReport.died,
	string.format(
		"%.1fs, player deaths %d (1 scripted), boss resets %d, damage taken %.0f",
		bReport.duration,
		bReport.deaths,
		bReport.resets,
		bReport.damageTaken
	)
)
standStill(3)
for i = uiBefore + 1, #uiEvents do
	local ev = uiEvents[i]
	if ev.name == "BossEnd" then
		ended = ev.args[3]
	end
end
local timeline = {}
for i = uiBefore + 1, #uiEvents do
	local ev = uiEvents[i]
	if ev.name == "BossEnd" or ev.name == "BossStart" then
		table.insert(
			timeline,
			string.format(
				"%s%s@%.1f",
				ev.name,
				if ev.name == "BossEnd" then ":" .. tostring(ev.args[3]) else "",
				ev.t
			)
		)
	end
end
check(
	"E.3",
	"victory is sent to the HUD (BossEnd Defeated)",
	ended == "Defeated",
	table.concat(timeline, " ")
)

do
	local parts = {}
	for key, value in damageByAttack do
		table.insert(parts, `{key}={math.floor(value)}`)
	end
	table.sort(parts)
	E.rawPrint("  boss damage to player by attack: " .. table.concat(parts, " "))
end

-- G: no tutorial -----------------------------------------------------------------
local wren = W.workspace:FindFirstChild("Harbor Master Wren", true)
local questUi = false
for _, ev in uiEvents do
	if ev.name == "Notify" and string.find(string.lower(tostring(ev.args[2])), "wren") then
		questUi = true
	end
end
check("G.2", "no Harbor Master Wren and no tutorial messages", wren == nil and not questUi)

-- Errors -------------------------------------------------------------------------
check(
	"Z.1",
	"no script errors during the whole run",
	#E.errors == 0,
	#E.errors > 0 and E.errors[1].msg or nil
)
local warnCount = 0
local firstWarning = nil
for _, w in E.warnings do
	-- Expected in Studio without API access: the in-memory store is used.
	if not string.find(w.msg, "DataStore unavailable", 1, true) then
		warnCount += 1
		firstWarning = firstWarning or w.msg
	end
end
check("Z.2", "no warnings during the whole run", warnCount == 0, firstWarning)

local rej = {}
for k, v in rejections do
	table.insert(rej, `{k}={v}`)
end
E.rawPrint(
	string.format(
		"\nBot: %d M1 sent, %d dodges, %d deaths, %.0f damage taken; rejections: %s; raycasts %d; sim time %.0fs",
		stats.m1Sent,
		stats.dodges,
		stats.deaths,
		stats.damageTaken,
		table.concat(rej, " "),
		E.raycastCount,
		E.now()
	)
)
local failed = 0
for _, r in results do
	if not r.ok then
		failed += 1
	end
end
E.rawPrint(string.format("%d checks, %d failed", #results, failed))
__results.passed += #results - failed
__results.failed += failed
