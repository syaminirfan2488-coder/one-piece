# B. Technical Architecture

## Principles

1. **Server-authoritative.** Clients send *intent* ("pressed M1 facing this way"). The server decides legality, attack type, hit timing, victims, damage, stun, cooldowns, currency, EXP, quests and rewards. The client never sends a number the server trusts.
2. **One rule set for everyone.** Players and NPCs share `CombatState` and call the same `CombatService` functions. AI cannot cheat and players cannot be cheated.
3. **Predict locally, confirm remotely.** The shared `AttackResolver` lets the client predict exactly what the server will decide, so input feels instant; server broadcasts drive everyone else's view.
4. **Data-driven.** Every tunable lives in `src/shared/Config`. Logic never hard-codes a damage value.
5. **Bounded cost.** One loop per system (not one Heartbeat per enemy), pooled VFX, rate-limited remotes, unreliable channel for cosmetics, `StreamingEnabled`, atomic NPC streaming.

## Runtime overview

```
 CLIENT (per player)                                   SERVER (authoritative)
 ┌──────────────────────────┐   CombatRemote (rel.)    ┌───────────────────────────────┐
 │ InputController          │ ───── "M1",{dir} ──────► │ AntiExploitService (rate/val) │
 │  └► CombatController     │                          │  └► CombatService             │
 │      ├ AttackResolver ◄──┼── same module ──────────►│      ├ AttackResolver         │
 │      ├ AnimationCtrl     │                          │      ├ CombatState (players+NPC)
 │      ├ VFX / Audio       │ ◄── "Knockback",v ────── │      ├ Hitbox (spatial query) │
 │      ├ CameraController  │ ◄── "CounterReady" ───── │      └ signals: HitResolved,  │
 │      └ MovementController│                          │                 Killed        │
 │ UIController (HUD)       │ ◄─ VFXEvent (unrel.) ─── │ "Attack"/"Hit"/"Block"/...    │
 │  ├ UILayout (pure)       │ ◄─ UIEvent ───────────── │ PlayerDataService (LevelUp)   │
 │  └ TouchController       │                          │ EnemyService (brains, 1 loop) │
 └──────────────────────────┘                          │ QuestService, BossService ... │
                                                       │ CharacterService, MapService  │
                                                       └───────────────────────────────┘
```

### Remotes (5 total)

| Remote | Type | Direction | Purpose |
|---|---|---|---|
| `CombatRemote` | RemoteEvent | C→S / S→C | Action requests (`M1`, `Heavy`, `BlockStart`, `BlockEnd`, `Dodge`); server-ordered `Knockback`, `CounterReady`, `Rejected` |
| `AbilityRemote` | RemoteEvent | C→S | Elemental skills (Step 5) |
| `QuestRemote` | RemoteEvent | C→S | Dialogue / interaction (Step 10) |
| `UIEvent` | RemoteEvent | S→C | Notifications, level-up |
| `VFXEvent` | **Unreliable**RemoteEvent | S→all | Cosmetic broadcasts. Dropping one loses an effect, never state. |

### A hit, end to end
1. Client: `LMB` → `CombatController:TryAttack("M1")` → `AttackResolver.resolve` predicts `M1_2` → plays pose, trail, sound, lunge instantly → `CombatRemote:FireServer("M1", {dir})`.
2. Server: `AntiExploitService:CheckRemote` (global + per-action token buckets) → `Validate` payload → `CombatService:RequestAttack` → `CombatState.CanAct` (alive, not stunned, not knocked down, not busy, not blocking) → resolver (server's own airborne raycast, cooldowns, counter window) → `ExecuteAttack` sets busy/cooldowns, broadcasts `Attack`.
3. After the windup (cancelled if the attacker is stunned meanwhile): `Hitbox.QueryBox` → for each victim `ApplyHit`: i-frames → front-facing block → perfect block / guard break / chip → clean hit: damage + attribution, stun-resistance, poise, stun, knockback (server moves NPCs; players get a `Knockback` message because clients own their character physics).
4. Everyone: `VFXEvent "Hit"` → impact, damage number, hit-stop, hit reaction, shake for involved players.

### State replication
Server writes **attributes**; clients only read them.
- On characters/NPCs: `Blocking`, `Guard`, `StunnedUntil`, `IFramesUntil`, `CounterUntil`, `BusyUntil`, `InCombatUntil` (deadlines are `workspace:GetServerTimeNow()` timestamps).
- On players: `Level`, `Exp`, `ExpToNext`, `Coins`, `Energy`, `MaxEnergy`, `DataLoaded`.

### Persistence (`PlayerDataService`)
Session-locked `UpdateAsync` load (abandoned locks expire after 10 min), retries with exponential backoff, reconcile + migrate, **kick instead of defaulting on failed load**, saves refuse to overwrite a profile owned by another server, per-player save serialisation, 120 s autosave, leave-save with lock release, `BindToClose` parallel save (≤25 s). Studio without API access → explicit in-memory mode with a warning.

### Anti-exploit (`AntiExploitService` + per-service validation)
Global 30 req/s (burst 40) and per-action buckets per player; typed payload validation (`Validate`); unknown actions dropped; server-side cooldown/stun/airborne checks; aim direction accepted only within ~60° of server-seen facing; horizontal speed monitor with strikes and rubber-banding (exempted during server-ordered knockback and dodges). Known limits are listed in `PROGRESS.md`.

---

# C. Folder Hierarchy

Rojo maps the repository to the place (`default.project.json`):

```
repo/                                   Roblox place
├─ default.project.json
├─ src/
│  ├─ shared/                     ──►   ReplicatedStorage.Shared
│  │  ├─ Types.luau
│  │  ├─ Config/  GameConfig · CombatConfig · PlayerConfig · AbilityConfig · QuestConfig
│  │  │           EnemyConfig · BossConfig · NPCConfig
│  │  │           AnimationConfig · SoundConfig · InputConfig · UIConfig · Theme · VFXConfig
│  │  ├─ Combat/  AttackRegistry · AttackResolver · DefenseResolver · Physics
│  │  ├─ Quest/   QuestLogic
│  │  ├─ UI/      UILayout (pure HUD layout maths, see docs/UI.md)
│  │  └─ Utilities/ Net · Signal · Trove · Pool · RateLimiter · Time · ModelUtil
│  ├─ server/                     ──►   ServerScriptService.Server
│  │  ├─ Bootstrap.server.luau
│  │  ├─ Services/ AntiExploitService · PlayerDataService · MapService
│  │  │            CharacterService · CombatService · EnemyService
│  │  │            RewardService · BossService · NPCService · QuestService
│  │  │            (+ AbilityService — Step 5b)
│  │  ├─ Map/      IslandLayout (pure data)
│  │  ├─ AI/       AIUtil · EnemyBrain · DummyBrains · BossLogic
│  │  ├─ Combat/   CombatState · Hitbox · Telegraph
│  │  └─ Utilities/ Validate · WeaponBuilder · NPCFactory · RewardCalculator · MovementCheck · ProfileSanitizer
│  └─ client/                     ──►   StarterPlayer.StarterPlayerScripts.Client
│     ├─ Bootstrap.client.luau
│     ├─ Controllers/ InputController · AnimationController · AudioController
│     │               VFXController · CameraController · MovementController · TouchController
│     │               UIController · CombatController · EncounterController · QuestController
│     └─ Animation/ ProceduralPoses
│                                        ReplicatedStorage.Remotes (5 remotes, project file)
│                                        ServerStorage.Assets/{EnemyModels,BossModels,Weapons}
│                                        Lighting (+Atmosphere, Bloom, SunRays, ColorCorrection)
│                                        Players (RespawnTime 4)
│                                        Workspace (StreamingEnabled): Enemies · NPCs · BossArena
│                                          (+ Map, generated at runtime unless a hand-built Map exists)
│                                        PlayerGui ← MainHUD, QuestUI, BossUI, MobileControls (code-built)
├─ tests/        *.spec.luau unit tests (pure logic)
├─ tools/luau-test-runner/   runs tests on the real Luau VM outside Studio
├─ tools/ui-preview/         draws UILayout results to a PNG (layout maths only)
├─ tools/lint/   offline Selene std fallback
├─ scripts/verify.sh         all checks in one command
└─ docs/         GDD · ARCHITECTURE · DEVELOPMENT · MILESTONES · TEST_PLAN · PROGRESS · ASSETS
```

Deviations from the suggested structure, and why:
- **GUIs are built in code** (`UIController`) rather than StarterGui instances: diffable, reviewable, scale-aware, no binary files. Artists can still replace any piece later.
- **No `CameraController`/`InputController` split from a separate "Controller" folder** — all client controllers share one folder with one bootstrap and explicit order.
- **`CombatState` and `Hitbox` are modules, not services** — they hold no lifecycle, only data and queries.
- **`Map` is not declared in the project file** — an existing `Workspace.Map` tells MapService a hand-built map is present, so declaring it would stop island generation.
- **The island is data** (`Map/IslandLayout`) so its layout rules and mobile budget are unit-tested.
- **Ability service is not stubbed** — each is added with its step (their data already lives in `AbilityConfig`/`QuestConfig`), avoiding dead code.
- **`server/AI/` holds brains, not services** — EnemyService owns the tick loop; brains are plain tables registered by name (BossService registers the boss brain).
- **`VFXEvent` (unreliable) added** — cosmetic traffic must not compete with reliable gameplay messages.

---

# D. Dependency Map

Load order is explicit in each bootstrap. Arrows mean "requires".

**Server**
```
AntiExploitService ─► RateLimiter, ModelUtil, CombatConfig
PlayerDataService  ─► PlayerConfig, Net, Signal, Types
MapService         ─► (CollectionService only)
CharacterService   ─► PlayerDataService, CombatState, WeaponBuilder, PlayerConfig
CombatService      ─► AntiExploitService, CombatState, Hitbox, Validate,
                      AttackResolver, Physics, CombatConfig, Net, Signal
CombatService      ─► + Telegraph, AttackRegistry (via AttackResolver)
EnemyService       ─► CombatService, MapService, CombatState, NPCFactory, WeaponBuilder,
                      EnemyConfig, AI/{DummyBrains, EnemyBrain ─► AIUtil, CombatService}
RewardService      ─► EnemyService.Died, PlayerDataService, RewardCalculator, EnemyConfig
BossService        ─► EnemyService (spawn, brain registry, Died/Staggered), CombatService,
                      RewardService.Grant, MapService markers, BossLogic, BossConfig
(Step 5)  AbilityService ─► CombatService, CharacterService (energy), AntiExploitService
MapService         ─► Map/IslandLayout
NPCService         ─► MapService markers, NPCFactory, NPCConfig
QuestService       ─► NPCService.Interacted, CombatService.HitResolved, RewardService.EnemyDefeated,
                      MapService (markers/waypoints), PlayerDataService, QuestLogic, QuestConfig
```
**Client**
```
InputController ──────────────────────────────┐
AnimationController ─► ProceduralPoses         │
AudioController, VFXController                 │
CameraController                               │
MovementController ─► Camera, Animation, Audio, VFX, Input
UIController ─► Input, Movement
CombatController ─► all of the above + AttackResolver (shared)
EncounterController ─► Animation, Camera, UI, VFX (telegraph fills, boss flow, rewards)
QuestController ─► Audio, Camera, UI, VFX (tracker, waypoint, dialogue, quest complete)
```
**Build-step dependencies:** 3 Movement/Camera → 4 Combat → 5 Animation/Hitbox → 6 Defence → 7 Enemies → 8 Boss → 9 Island → 10 Quests → 11 UI → 12 Persistence/MP → 13 Polish → 14 QA. Steps 2–6 are implemented as one vertical slice because they share the same code paths.
