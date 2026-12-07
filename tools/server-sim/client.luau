--[[
	Client boot simulation: runs the REAL client scripts (src/client) on the
	fake engine as a LocalPlayer, then feeds input and server messages:
	  * every controller boots without errors,
	  * clicking (MouseButton1) sends "M1" to the server, Q dodges, F blocks,
	  * enemy attack / hit / stagger broadcasts are handled,
	  * the boss HUD opens on BossStart, follows the boss Humanoid's real
	    health, shows phases and closes on BossEnd,
	  * no quest tracker or tutorial UI is shown.
	Headless approximation, NOT a Roblox Studio test.
]]

local ROOT = __SIM_ROOT
local SIM = ROOT .. "/tools/server-sim"
local function load(name)
	return __compile(__readFile(SIM .. "/" .. name), name)()
end

if not __SIM_API then
	print("== Client boot: SKIPPED (needs ROBLOX_API_DUMP: GUI classes come from the API dump) ==")
	return
end
local E = load("engine.luau")
E.installApi(__compile(__readFile(__SIM_API), "api.luau")())
E.rawPrint("Strict mode: members, property types and enums are checked against the Roblox API dump")
local fileList = string.split(__readFile(__SIM_FILES), "\n")
local W = load("world.luau")(E, ROOT, fileList, { client = true })
E.quiet = __SIM_QUIET == true

local results = {}
local function check(id, name, ok, detail)
	table.insert(results, { ok = ok })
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

local props = E.props
local ReplicatedStorage = W.ReplicatedStorage
ReplicatedStorage:SetAttribute("ServerReady", true)
ReplicatedStorage:SetAttribute("GameVersion", "sim")

-- LocalPlayer with PlayerGui / PlayerScripts and the client scripts.
local player = E.newInstance("Player")
props(player).Name = "Bot"
props(player).UserId = 1001
local playerGui = E.newInstance("PlayerGui")
props(playerGui).Name = "PlayerGui"
playerGui.Parent = player
local playerScripts = E.newInstance("PlayerScripts")
props(playerScripts).Name = "PlayerScripts"
playerScripts.Parent = player
player.Parent = W.Players
props(W.Players).LocalPlayer = player
player:SetAttribute("Energy", 100)
player:SetAttribute("MaxEnergy", 100)
player:SetAttribute("Level", 1)
local clientFolder = W.folder("Client", playerScripts)
W.mount("src/client", clientFolder)

E.groundY = 5
local character = E.loadCharacter(player)
W.settleAll()

local sent = {}
table.insert(W.remoteListeners, function(entry)
	if entry.target == "server" then
		table.insert(
			sent,
			{ t = entry.t, remote = entry.remote, action = entry.args[1], payload = entry.args[2] }
		)
	end
end)

E.rawPrint("== Client boot ==")
W.runScript(clientFolder.Bootstrap)
E.runUntil(3, W.step)
check(
	"K.1",
	"client boots: every controller loads without errors",
	#E.errors == 0,
	#E.errors > 0 and E.errors[1].msg or nil
)

local guiNames = {}
for _, gui in playerGui:GetChildren() do
	table.insert(guiNames, gui.Name)
end
table.sort(guiNames)
E.rawPrint("  PlayerGui: " .. table.concat(guiNames, ", "))
check("K.2", "HUD was built", #guiNames > 0)

-- Input -----------------------------------------------------------------------------------
local function inputObject(userInputType, keyCode)
	return setmetatable({
		UserInputType = E.enum("UserInputType", userInputType),
		KeyCode = E.enum("KeyCode", keyCode or "Unknown"),
		UserInputState = E.enum("UserInputState", "Begin"),
		Position = Vector3.new(960, 540, 0),
		Delta = Vector3.new(0, 0, 0),
	}, { __type = "InputObject" })
end
local function press(userInputType, keyCode, hold)
	local input = inputObject(userInputType, keyCode)
	E.event(W.uis, "InputBegan"):Fire(input, false)
	E.runUntil(E.now() + (hold or 0.05), W.step)
	E.event(W.uis, "InputEnded"):Fire(input, false)
	E.runUntil(E.now() + 0.05, W.step)
end
local function sentSince(t, action)
	for _, entry in sent do
		if entry.t >= t and entry.remote == "CombatRemote" and entry.action == action then
			return entry
		end
	end
	return nil
end

local t0 = E.now()
press("MouseButton1")
local m1 = sentSince(t0, "M1")
check(
	"K.3",
	"left click sends an M1 attack to the server",
	m1 ~= nil,
	m1 and m1.payload and m1.payload.dir and ("aim " .. tostring(m1.payload.dir)) or "nothing sent"
)
E.runUntil(E.now() + 1.5, W.step)
t0 = E.now()
press("Keyboard", "Q")
check("K.4", "Q sends a Dodge", sentSince(t0, "Dodge") ~= nil)
E.runUntil(E.now() + 1.5, W.step)
t0 = E.now()
press("Keyboard", "F", 0.4)
check(
	"K.5",
	"F sends BlockStart then BlockEnd",
	sentSince(t0, "BlockStart") ~= nil and sentSince(t0, "BlockEnd") ~= nil
)
E.runUntil(E.now() + 1, W.step)
-- Mash attacks for 3 s: every press within the client's own pacing goes out.
local count = 0
local mashStart = E.now()
for _ = 1, 15 do
	press("MouseButton1")
	E.runUntil(E.now() + 0.15, W.step)
end
for _, entry in sent do
	if entry.t >= mashStart and entry.action == "M1" then
		count += 1
	end
end
check("K.6", "mashing click keeps sending attacks (combo chain)", count >= 4, `{count} M1 sent in 3 s`)

-- Server broadcasts -------------------------------------------------------------------
local remotes = ReplicatedStorage.Remotes
local function fromServer(remoteName, ...)
	E.event(remotes[remoteName], "OnClientEvent"):Fire(...)
	E.runUntil(E.now() + 0.05, W.step)
end

local enemy = W.buildRig()
props(enemy).Name = "Pirate Veteran"
enemy:PivotTo(CFrame.new(0, 8, 140))
enemy.Parent = W.workspace.Enemies
enemy:AddTag("Combatant")
enemy:SetAttribute("Archetype", "Veteran")
local errorsBefore = #E.errors
fromServer("VFXEvent", "Attack", enemy, "M1_1", 0.6)
E.runUntil(E.now() + 0.7, W.step)
fromServer("VFXEvent", "Hit", enemy, character, 7, "M1_1", Vector3.new(0, 0, -1))
fromServer("VFXEvent", "Hit", character, enemy, 9, "M1_1", Vector3.new(0, 0, 1))
fromServer("VFXEvent", "Stagger", enemy, 1.2)
fromServer("VFXEvent", "Block", character, enemy)
fromServer("VFXEvent", "Dodged", character, enemy)
fromServer("CombatRemote", "Knockback", Vector3.new(0, 10, 20))
E.runUntil(E.now() + 1, W.step)
check(
	"K.7",
	"enemy attack / hit / stagger broadcasts are handled without errors",
	#E.errors == errorsBefore,
	#E.errors > errorsBefore and E.errors[errorsBefore + 1].msg or nil
)

-- Boss HUD -----------------------------------------------------------------------------------
local boss = W.buildRig()
props(boss).Name = "Iron Captain"
boss:PivotTo(CFrame.new(0, 8, -100))
boss.Parent = W.workspace.Enemies
boss:AddTag("Combatant")
local bossHumanoid = boss:FindFirstChildOfClass("Humanoid")
bossHumanoid.MaxHealth = 1400
bossHumanoid.Health = 1400
boss:SetAttribute("BossPhase", 1)
boss:SetAttribute("BossPhaseCount", 3)
boss:SetAttribute("BossLevel", 8)
errorsBefore = #E.errors
fromServer("UIEvent", "BossStart", boss, "Iron Captain", "Warden of the Wreck", 3, 3.2)
E.runUntil(E.now() + 4, W.step)

local function findText(root, pattern)
	for _, d in root:GetDescendants() do
		if d:IsA("TextLabel") and string.find(tostring(d.Text), pattern) then
			return d
		end
	end
	return nil
end
local function visibleChain(inst)
	local current = inst
	while current and current ~= playerGui do
		if current:IsA("GuiObject") and not current.Visible then
			return false
		end
		if current:IsA("LayerCollector") and not current.Enabled then
			return false
		end
		current = current.Parent
	end
	return true
end
local nameLabel = findText(playerGui, "IRON CAPTAIN")
check("E.4", "boss HUD opens on BossStart with the boss name", nameLabel ~= nil and visibleChain(nameLabel))

local function hpTexts()
	local found = {}
	for _, d in playerGui:GetDescendants() do
		if d:IsA("TextLabel") and string.find(tostring(d.Text), "%d+%s*/%s*%d+") then
			table.insert(found, d.Text)
		end
	end
	return table.concat(found, " | ")
end
local before = hpTexts()
bossHumanoid:TakeDamage(350)
E.runUntil(E.now() + 1.5, W.step)
local after = hpTexts()
check(
	"E.5",
	"boss HUD numbers follow the boss Humanoid's real health",
	before ~= after and string.find(after, "1,?050") ~= nil,
	`before "{before}" after "{after}"`
)
boss:SetAttribute("BossPhase", 2)
fromServer("UIEvent", "BossPhase", boss, 2, "Iron Will", 2.4)
E.runUntil(E.now() + 3, W.step)
bossHumanoid:TakeDamage(1050)
fromServer("UIEvent", "BossEnd", boss, "Defeated")
fromServer("UIEvent", "Reward", { exp = 300, coins = 200, kind = "Boss", name = "Iron Captain" })
E.runUntil(E.now() + 6, W.step)
check(
	"E.6",
	"boss phase change, defeat and reward screens run without errors",
	#E.errors == errorsBefore,
	#E.errors > errorsBefore and E.errors[errorsBefore + 1].msg or nil
)

-- G: no tutorial UI ---------------------------------------------------------------------------
local tracker = playerGui:FindFirstChild("QuestTracker", true)
check("G.3", "no quest tracker / tutorial panel is shown", tracker == nil or not visibleChain(tracker))
local wrenText = findText(playerGui, "Wren")
check("G.4", "no Harbor Master Wren text anywhere in the UI", wrenText == nil)

local questSync = false
for _, entry in sent do
	if entry.remote == "QuestRemote" then
		questSync = true
	end
end
E.rawPrint(
	`  (client asked the server for quest state: {questSync}; with no quests configured the server sends none)`
)

check(
	"K.8",
	"no client errors during the whole run",
	#E.errors == 0,
	#E.errors > 0 and E.errors[1].msg or nil
)
local warnCount = 0
local firstWarning
for _, w in E.warnings do
	-- The sim has no Roblox PlayerModule (Studio always does).
	if string.find(w.msg, "PlayerModule unavailable", 1, true) then
		continue
	end
	warnCount += 1
	firstWarning = firstWarning or w.msg
end
check("K.9", "no client warnings", warnCount == 0, firstWarning)

local failed = 0
for _, r in results do
	if not r.ok then
		failed += 1
	end
end
E.rawPrint(string.format("%d checks, %d failed", #results, failed))
__results.passed += #results - failed
__results.failed += failed
