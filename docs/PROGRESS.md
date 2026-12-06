# Progress Log

Continue from the last entry. Every entry separates **verified here** (static/unit) from **not yet verified** (Studio/runtime).

---

## Entry 1 — Steps 1–2 (plus a first vertical slice of Steps 3, 4 and 6)

**1. Objective.** Inspect the environment, produce the design documents, build the project architecture, and get a combat vertical slice ready to playtest.

**2. Files created** (everything; the repository was empty)
- Project: `default.project.json`, `rokit.toml`, `selene.toml`, `stylua.toml`, `.gitignore`, `README.md`
- Docs: `docs/GDD.md` (A), `docs/ARCHITECTURE.md` (B, C, D), `docs/MILESTONES.md` (E), `docs/TEST_PLAN.md` (F), `docs/ASSETS.md`, `docs/PROGRESS.md`
- Shared (17): `Types`, `Config/{Combat,Player,Animation,Sound,Input,VFX}Config`, `Config/Theme`, `Combat/{AttackResolver,Physics}`, `Utilities/{Net,Signal,Trove,Pool,RateLimiter,Time,ModelUtil}`
- Server (12): `Bootstrap`, `Services/{AntiExploit,PlayerData,Map,Character,Combat,Enemy}Service`, `Combat/{CombatState,Hitbox}`, `Utilities/{Validate,WeaponBuilder,NPCFactory}`
- Client (10): `Bootstrap`, `Controllers/{Input,Animation,Audio,VFX,Camera,Movement,UI,Combat}Controller`, `Animation/ProceduralPoses`
- Tests: `tests/AttackResolver.spec.luau`, `tests/RateLimiter.spec.luau`, `tests/README.md`, `tools/luau-test-runner/`

**3. Files modified.** None pre-existing.

**4. Technical implementation.** See `ARCHITECTURE.md`. Highlights: server-authoritative combat shared by players and NPCs; shared resolver for client prediction; 9 attacks; block / perfect block / guard break / counter / dodge i-frames / stun resistance / poise hook; hit-stop, shake, trails, pooled VFX and damage numbers; lock-on camera; session-locked persistence; rate limiting and speed checks; procedural animation fallback so no asset IDs are needed; code-built HUD for PC and touch; temporary island with harbor and training ring; three training-dummy archetypes on the reusable enemy framework.

**5. Dependencies.** Roblox Studio, Rojo 7.4.4 (+ Studio plugin). Dev tools: StyLua, Selene, Rust (only for the test runner). No third-party Luau packages.

**6. Tests executed (in this cloud environment — no Roblox Studio available)**
| Check | Result |
|---|---|
| `stylua --check src` (all 39 Luau files parse + formatted) | ✅ pass |
| `selene src` with a local Luau + Roblox-globals std (planted-bug probe confirmed it detects undefined variables) | ✅ 0 errors, 0 warnings |
| `rojo build` → `.rbxlx` (198 KB; contains 4 RemoteEvents, 1 UnreliableRemoteEvent, lighting effects, StreamingEnabled) | ✅ pass |
| Luau unit tests on the real Luau VM (20 tests; runner verified to report failures and an injected regression) | ✅ 20/20 |
| Mobile button layout: no overlaps, on-screen on 844×390 and 1180×820, min gap 7 px | ✅ computed |

**7. Not yet verified — requires Roblox Studio** (TEST_PLAN §2–§7): actual gameplay, feel, physics of knockback/knockdown, procedural pose angles, camera behaviour, HUD appearance, mobile on device, multiplayer, DataStore in a published place, performance. **No Studio runtime test has been executed.** Full Selene lint against the official Roblox API dump could not run here (its downloader cannot get through this environment's proxy); it will run normally on a developer machine.

**8. Known risks / remaining problems**
- `Players:CreateHumanoidModelFromDescription` is used to build NPC rigs without assets; if it fails in a given environment the dummies won't spawn (warning printed). Fallback: drop rigs into `ServerStorage.Assets.EnemyModels`.
- Procedural poses capture each joint's rest `C0` on first use; avatar scaling changes after that point could skew poses until respawn.
- Hit detection uses the server's view of positions (no lag compensation). Fine for co-op PvE; revisit if PvP is enabled.
- Players' movement while stunned is enforced client-side (server rejects their actions while stunned, but a modified client could still walk). Speed checks bound the damage.
- Selene's official Roblox std not run here (see 7).
- Placeholder audio: only swing sounds exist (Roblox built-ins).

**9. Next task.** Run TEST_PLAN §2 in Studio and fix whatever it finds (expect tuning of pose angles, knockback strength, camera offsets). Then Step 5b: Tidecaller elemental power (`AbilityService` + client `AbilityController`, energy costs via `CharacterService:SpendEnergy`).

---

## Entry 2 — Stage 1: foundation audit and hardening

**1. Objective.** Inspect the workspace, complete the project folder structure, and harden the bootstraps, shared configuration, player setup and development documentation without overwriting working files.

**Inspection result.** Repository clean and in sync with `origin/ccr-2f4a2475-ajfhjh` at `956f3a0`. Toolchain present (Rojo 7.4.4, StyLua, Selene, Rust). Baseline checks green before any change. Gaps found: no game-wide/ability/quest config, Workspace folders not declared, R6 avatars would silently break combat, bootstrap errors didn't name the failing module and had no ready signal, offline lint config not in the repo, no developer guide.

**2. Files created**
- `src/shared/Config/GameConfig.luau` — codename, version `0.2.0`, feature flags (Abilities/Quests/Boss off), debug flags, client wait timeout
- `src/shared/Config/AbilityConfig.luau` — Tidecaller's four skills as data (energy, cooldown, damage, range, windup, lockout…), slot lookup
- `src/shared/Config/QuestConfig.luau` — *The First Voyage*: 6 stages + rewards, contribution threshold
- `tests/Config.spec.luau` — 15 config sanity tests
- `scripts/verify.sh` — one command for every non-Studio check (auto-falls back to offline lint)
- `tools/lint/selene.toml`, `tools/lint/roblox_lite.yml` — reproducible offline lint
- `docs/DEVELOPMENT.md` — setup, daily loop, where code goes, adding services, fairness rules, style, tests

**3. Files modified (additive / targeted; no working behaviour removed)**
- `src/server/Bootstrap.server.luau`, `src/client/Bootstrap.client.luau` — errors name the module and phase; Start failures isolated; `ServerReady`/`GameVersion` attributes; client waits (bounded poll) for the server; version/timing output
- `src/server/Services/CharacterService.luau` — R15 check with server warning + one on-screen notice per player; no 5 s wait for a missing `RightHand` on R6
- `src/server/Services/EnemyService.luau` — reuses the declared `Workspace.Enemies` folder
- `src/shared/Types.luau` — `AbilityData`, `QuestStage` types
- `default.project.json` — `Workspace.{Enemies,NPCs,BossArena}`, `Players.RespawnTime = 4`
- `tools/luau-test-runner/src/prelude.luau` — `Enum` and `RunService` stand-ins
- Docs: `ARCHITECTURE.md`, `MILESTONES.md`, `TEST_PLAN.md`, `README.md`, `tests/README.md`

**4. Technical notes.** `Workspace.Map` deliberately not declared (it would disable island generation). Ability/Boss/Quest/Reward services not stubbed — data is ready; services arrive with their steps. Found and fixed during the work: the first version of the client wait loop blocked on a signal and could hang forever despite the timeout — replaced with a bounded poll.

**5. Dependencies.** Unchanged: Roblox Studio, Rojo 7.4.4; dev: StyLua, Selene, Rust (tests only).

**6. Tests executed (cloud environment, no Studio)**
| Check | Result |
|---|---|
| `scripts/verify.sh` → StyLua (42 Luau files) | ✅ |
| Selene (offline std; planted-bug probe still detected) | ✅ 0 errors / 0 warnings |
| `rojo build` — new folders, configs, Players settings present in output | ✅ |
| Unit tests on the Luau VM | ✅ 35/35 (was 20) |
| `verify.sh` failure path (observed for real when a spec hit a missing `Enum` stub) | ✅ exits 1, reports which step |

**7. Not yet verified — requires Roblox Studio.** Everything in TEST_PLAN §2–§7, including the new 2.0 (R6 warning) and the boot messages in 2.1. **No Studio runtime test has been executed yet.**

**8. Remaining problems.** Same as Entry 1 §8. The official Roblox Selene std still can't be downloaded here (works on a normal machine).

**9. Next task.** Studio playtest of TEST_PLAN §2 (please send Output errors / observations). Then Step 5b — `AbilityService` + `AbilityController` reading `AbilityConfig`, enabled via `GameConfig.Features.Abilities`.

---

## Entry 3 — Stage 2: sword combat framework

**1. Objective.** A polished, server-authoritative sword combat framework: 4-hit M1 combos, heavy attacks, hit detection, hit reactions, block, perfect block, dodge, knockback and combo state, with responsive client presentation, plus complete setup instructions.

**Starting point.** All listed mechanics already existed from Entry 1. This stage audited them for problems that appear in real online play and fixed those rather than rewriting working code.

**Audit findings**
| # | Finding | Action |
|---|---|---|
| 1 | Perfect-block/dodge timing measured at server arrival: correct on-screen timing failed at normal ping | **Fixed**: hits on players resolve after `min(ping, 0.15 s)`; defence arriving in that window counts |
| 2 | Suspected attacker-position lag misplacing hitboxes | **Not a bug** on analysis — request and position replication share the same latency, so the server sees the attacker where their screen did. No change (a client-supplied origin would only add an exploit vector). |
| 3 | Chained inputs arriving milliseconds early were rejected, resetting the combo | **Fixed**: one-slot server queue within 0.12 s of the busy window ending |
| 4 | Sparring dummy used 0.12 s player windups — unreactable | **Fixed**: per-combatant `windupScale` (dummy 3.5×), real windup broadcast to clients |
| 5 | Defence rules entangled with side effects, untestable | **Fixed**: pure `DefenseResolver` + 19 tests |
| + | Hit reactions ignored direction | Added `HitReactBack` |

**2. Files created:** `src/shared/Combat/DefenseResolver.luau`, `tests/DefenseResolver.spec.luau`, `docs/COMBAT.md`, `docs/SETUP.md`.

**3. Files modified:** `CombatService.luau` (hit resolution via resolver, deferred player resolution, windup scale, grace queue; perfect block also resets the attacker's combo), `CombatState.luau` (`windupScale`, `queuedAttack`, cleared on stun), `CombatConfig.luau` (`Network` section), `EnemyService.luau` (`WindupScale`), `CombatController.luau` (server windup, directional reaction), `ProceduralPoses.luau` + `AnimationConfig.luau` (`HitReactBack`), docs (`MILESTONES`, `TEST_PLAN`, `README`).

**4. Behaviour change to know about.** Damage on players now appears up to 0.15 s after the attacker's swing connects (their ping, capped). That is the cost of honouring on-screen defence and is standard for action games; NPC victims are unaffected.

**5. Dependencies.** Unchanged.

**6. Tests executed (cloud, no Studio):** `scripts/verify.sh` — StyLua ✅, Selene (offline std) ✅ 0/0, Rojo build ✅, unit tests ✅ **54/54** (19 new).

**7. Not yet verified — requires Studio:** TEST_PLAN §2 and new §2b (2.18–2.22), including the lag test with Incoming Replication Lag. **No Studio runtime test has been executed yet.**

**8. Remaining problems.** As Entry 1 §8. `Player:GetNetworkPing()` is used as the latency estimate; if playtests show defence still feels late (or too lenient), tune `CombatConfig.Network.MaxLatencyCompensation`.

**9. Next task.** Studio playtest (SETUP.md "Try the combat" + TEST_PLAN §2b). Then Step 5b: Tidecaller abilities.

## Entry 4 — Stage 3: enemy AI framework and The Iron Captain

**1. Objective.** Enemy AI framework and the Iron Captain boss. Required: three phases, readable telegraphs, unique attack patterns, health UI, stagger, a defeat sequence and reward validation, all integrated with the Stage 2 combat framework without duplicating systems.

**Integration approach.** Enemies and the boss are ordinary `CombatState` combatants and act only through `CombatService`.
- New attack sources plug in through `AttackRegistry`.
- Area attacks (`ExecuteShapedAttack`) resolve through the same `ApplyHit → DefenseResolver` path as sword hits, so dodge, block, perfect block and guard break all apply.
- Poise and stagger reuse the existing `resolveStun` poise path. It now reports `poiseBroken`.

**2. Files created.**
- Shared: `Config/EnemyConfig`, `Config/BossConfig`, `Combat/AttackRegistry`.
- Server: `AI/AIUtil`, `AI/EnemyBrain`, `AI/DummyBrains`, `AI/BossLogic`, `Combat/Telegraph`, `Services/BossService`, `Services/RewardService`, `Utilities/RewardCalculator`.
- Client: `Controllers/EncounterController`.
- Tests: `Boss.spec`, `EnemyConfig.spec`, `RewardCalculator.spec`.
- Docs: `docs/ENEMIES_AND_BOSS.md`.

**3. Files modified.**
- `CombatService`: new signals; named, shaped and cancel attack entry points; invulnerability; poise replication.
- `CombatState`: poise and invulnerability fields and setters.
- `DefenseResolver`: `poiseBroken`.
- `AttackResolver`: delegates to the registry.
- `EnemyService`: rewritten as a data-driven framework with a brain registry, signals and stagger. The training dummies' behaviour is unchanged.
- `MapService`: pirate camp and boss arena.
- `WeaponBuilder`: weapon follows rig scale.
- `Net`: Stagger, Shockwave, BossStart, BossPhase, BossEnd and Reward events.
- `GameConfig`: v0.3.0, `Features.Boss = true`.
- `AnimationConfig` and `ProceduralPoses`: Roar.
- Client controllers:
  - `UIController`: boss bar phases and poise, banner, reward panel.
  - `CameraController`: `Focus`.
  - `VFXController`: glint, shockwave, boss slash styles.
  - `CombatController`: glint, stagger, shockwave and IMMUNE handling.
- Bootstraps: load order.
- Test runner: `SERVER` mount, plus `Color3` and `ReplicatedStorage` stubs.
- `Config.spec`: Boss flag is now expected on.
- Docs: MILESTONES, ARCHITECTURE, TEST_PLAN §2c, SETUP, GDD, README.

**4. Technical implementation.** See `docs/ENEMIES_AND_BOSS.md`. In brief:
- **Enemy AI.** One tick loop drives named brains. The melee state machine runs Idle → Engage/Wait → Return, with an engagement limiter of 2 attackers per player. Enemies react to player swings through the `AttackStarted` signal: blocking or timed perfect blocks. The Duelist back-steps after taking hits.
- **Boss.** An encounter state machine (Dormant → Intro → Active ⇄ Transition → Defeated, plus Reset) runs cancellable pattern coroutines. Ground markers come with a client-side fill timed to server `LandsAt`.
- **Rewards.** Payment is server-only: once per enemy, contribution of at least 5 %, player present, and for the boss, arena participation. The first-clear bonus is paid once.

**5. Dependencies.** No new external dependencies.

**6. Tests executed (cloud, no Studio).** `scripts/verify.sh`:
- StyLua ✅
- Selene (offline std) ✅ 0 errors, 0 warnings
- Rojo build ✅
- Unit tests ✅ **81/81** (27 new)

The new readability test caught a real defect during this stage: the Duelist's M1 windup was 0.23 s, too fast to read. Its windup scale was raised from 1.9 to 2.2.

**7. Not yet verified — requires Studio.** TEST_PLAN §2c (3.1–3.15). **No Studio runtime test has been executed.** Boss balance ("beatable solo at Lv 5") is untested. All numbers are first-pass estimates.

**8. Remaining problems / risks.**
- **Movement.** There is no pathfinding (straight-line `MoveTo`), so enemies can snag on camp props or pillars.
- **Charge.** The Charge resolves along the whole lane at the moment the marker completes.
- **Physics.** Knockback on scaled NPCs and the boss's charge burst depend on Roblox physics and must be checked in play.
- **Animation.** Boss poses are procedural.
- **Unbuilt GDD items.** The GDD's arena set pieces and the contribution % on the reward screen are not built.
- **Performance.** Telegraph parts replicate as normal parts. That is fine for the small counts here, but it needs checking on phones under StreamingEnabled.

**9. Next task.** Studio playtest (SETUP "Fight enemies and the boss" + TEST_PLAN §2c). Report errors and balance feedback. Then Step 5b (Tidecaller) and Step 10 (quest, wired to `RewardService.EnemyDefeated` / `BossService.Defeated`).

## Entry 5 — Stage 4: Saltmere Isle and the introductory quest

**1. Objective.** Build the first playable tropical island, with a harbor, village, forest, enemy camp, treasure location and boss arena. Implement the introductory quest, integrate all existing systems, and keep the map optimised for mobile.

**2. Files created.**
- Server: `Map/IslandLayout`, `Services/NPCService`, `Services/QuestService`.
- Shared: `Config/NPCConfig`, `Quest/QuestLogic`.
- Client: `Controllers/QuestController`.
- Tests: `Quest.spec`, `IslandLayout.spec`.
- Docs: `docs/ISLAND_AND_QUEST.md`.

**3. Files modified.**
- `MapService`: rewritten to build from the layout, adding the village, forest, treasure, ship, paths, signs, NPC and quest markers, and a budget report.
- `QuestConfig`: 7 steps, adding the Train step, dialogue, waypoints and stage rewards.
- `CombatService`: `HitResolved` now also passes `attackId`.
- `NPCFactory`: `ShowHealth` option.
- `Net`: QuestActions and QuestEvents.
- `PlayerDataService`: `PowerUnlocked` attribute.
- `Types`, `PlayerConfig`.
- `GameConfig`: v0.4.0, `Features.Quests = true`.
- `UIController`: quest progress, dialogue box, quest reward panel.
- `CombatController`: the skill-key message changes after the unlock.
- Bootstraps, `default.project.json` (streaming radii), `Config.spec`, and docs (GDD, MILESTONES, SETUP, TEST_PLAN §2d, ARCHITECTURE, README).

**4. Technical implementation.** See `docs/ISLAND_AND_QUEST.md`.
- **Island as data.** The island is pure data, so it can be tested: zone separation, props kept off paths, aggro safety from the camp, and part and light budgets.
- **Quest rules.** The rules are pure (`QuestLogic`). The server feeds them only server-validated events from the combat, reward, boss, NPC-prompt and zone systems.
- **Exactly-once payment.** Rewards are paid only on an advance inside a single data mutation.

**5. Dependencies.** No new external dependencies.

**6. Tests executed (cloud, no Studio).** `scripts/verify.sh`:
- StyLua ✅
- Selene ✅ 0 errors, 0 warnings
- Rojo build ✅
- Unit tests ✅ **97/97** (16 new)

The new layout tests caught two real errors during the stage, and both were fixed. The pirate camp extended past the plateau edge. Two village houses overlapped, and a third sat on the village–ring path.

**7. Not yet verified — requires Studio and a phone.** TEST_PLAN §2d (4.1–4.13). **No Studio runtime test and no device test have been executed.** The part count (about 275 estimated) and FPS have not been measured on a device.

**8. Remaining problems / risks.**
- **Terrain painting.** Path and plaza materials are painted with 4-stud-voxel terrain fills. Edges may look blocky, or slightly change the ground height. Check visually.
- **Roof wedges.** Roof orientation depends on Roblox's WedgePart convention (slope facing −Z). If roofs appear as a "V", flip the side sign in `buildHouse`.
- **Quest pacing.** The quest assumes a solo pace of about 15–25 minutes, untested. The boss may be too hard for a level that low; see the Stage 3 balance note.
- **Not built.** No weapon shop, and the arena has no flagship dressing.
- **No early chest.** The chest can't be opened before step 4, and reports a lock instead.

**9. Next task.** Playtest in Studio and on a phone (SETUP "Play the quest" + TEST_PLAN §2d). Then Step 5b: the Tidecaller skills, unlocked by this quest.

## Entry 6 — Stage 5: responsive PC and mobile interface

**1. Objective.** A complete responsive interface for PC and mobile:
- a virtual joystick;
- attack, dodge, block, skill and lock-on controls;
- health, energy and EXP;
- the quest tracker and boss health bar;
- checked across screen sizes, with no overlapping controls.

**2. Files created.**
- Shared: `UI/UILayout` (pure layout maths), `Config/UIConfig`.
- Client: `Controllers/TouchController` (virtual joystick, touch button cluster).
- Tests: `UILayout.spec` (43 tests).
- Tools: `tools/ui-preview/` (`preview.sh`, `dump.luau`, `render.js`).
- Docs: `docs/UI.md`.

**3. Files modified.**
- `UIController`: every panel is placed from the layout, each with its own UIScale; the old per-ScreenGui scale and the jump-button-relative mobile buttons are removed.
  - Boss poise bar, banner and toasts now fit any width.
  - Toasts are capped to the room available.
  - Combo "pop" is on an inner frame.
  - Action bar key hints follow keyboard or gamepad.
  - Layout warnings appear in Studio.
- `Bootstrap.client`: `TouchController` added to ORDER.
- `default.project.json`: `StarterGui.ScreenOrientation = LandscapeSensor`.
- `GameConfig`: v0.5.0.
- `.gitignore`: `ui-preview.png`.
- Docs: README (controls table), MILESTONES (S5), TEST_PLAN §3 (3.5–3.13), SETUP, ARCHITECTURE.

**4. Technical implementation.** See `docs/UI.md`.
- **One pure function decides placement.** `UILayout.compute(w, h, platform)` returns placement; `validate` states the rules, which are no overlaps, on-screen, ≥ 44 px touch targets and joystick fit. Both the tests and Studio (as warnings) run `validate`.
- **Touch layout.**
  - Left column: player panel and quest tracker.
  - Joystick zone below the left column.
  - ATTACK in the bottom-right, with two rings of buttons around it (HEAVY/BLOCK/DODGE, then skills 1–4, LOCK and JUMP).
  - Centre column for the boss bar, dialogue, toasts, guard, counter prompt, banners and rewards.
  - The button cluster is scaled separately (0.8–1.25) to the largest size that leaves the centre column ≥ 200 px.
- **Joystick.**
  - It is dynamic: it appears under the thumb, inside the zone.
  - It has a dead zone, and sprints when pushed to the rim (with hysteresis), using the existing `Sprint` action. That replaces the old RUN toggle button.
  - It is camera-relative through `Humanoid:Move(v, true)`.
  - Roblox's ControlModule is disabled only while touch is the active input, and is re-enabled for keyboard and gamepad.
  - Fallback: Roblox's default controls if the PlayerModule can't be reached.
- **Buttons.** They press and release the same InputController actions as the keys, so combat code is unchanged.
  - A finger sliding off a button still releases it.
  - LOCK is lit while locked on.
  - Skills show LOCKED until `PowerUnlocked`.

**5. Dependencies.** No new runtime dependencies. The preview tool uses the preinstalled Node + Playwright, development only.

**6. Tests executed (cloud, no Studio).** `scripts/verify.sh`:
- StyLua ✅
- Selene ✅ 0 errors, 0 warnings
- Rojo build ✅
- Unit tests ✅ **140/140** (43 new). The new tests cover 14 touch sizes (iPhone SE to iPad Pro, notch and raw variants) and 10 desktop sizes (800×600 to 3440×1440) × keyboard/gamepad.

Layout preview rendered with Playwright for 10 sizes. It checks the layout maths, not Roblox rendering. The first test run caught one real problem: the centre column on the iPhone SE was 190 px. The button cluster now also shrinks for width.

**7. Not yet verified — requires Studio and a phone.** TEST_PLAN §3 (3.1–3.13). **No Studio runtime test and no device test have been executed.** Nothing here has been seen rendered by Roblox, touched on a real screen, or measured for feel.

**8. Remaining problems / risks.**
- **Coordinate spaces.** The joystick assumes touch positions and ScreenGui positions share an inset space. If the stick appears offset on a notched phone, adjust `beginStick`/`updateStick`.
- **ControlModule disable.** Expected to hide the default thumbstick and jump on all devices, but unconfirmed. Re-enable on keyboard input (touch laptops) is unconfirmed too.
- **Small text.** At HUD scale 0.62, the smallest labels are about 7 px. A compact phone variant of the player panel may be needed.
- **Fallback overlap.** In fallback mode, Roblox's jump button overlaps our ATTACK.
- **Height reservations.** The quest tracker and dialogue grow with text, and their reserved heights (110 and 130 base px) assume today's text lengths.
- **Not built.** No settings menu (HUD scale slider, left-handed layout, button editor). Skills are still placeholders until Step 5b.

**9. Next task.** Playtest on Studio's device emulator and a real phone (TEST_PLAN §3). Then Step 5b: the Tidecaller skills, which plug into the existing skill buttons and cooldown overlays.

## Entry 7 — Stage 6: project audit

**1. Objective.** A complete project audit:
- inspect Luau errors, dependencies, networking, exploit resistance, DataStore handling, animation, mobile performance, VFX, sound and gameplay flow;
- fix confirmed bugs;
- run the available tests;
- document what still needs Studio.

**2. Files created.**
- Server: `Utilities/MovementCheck` (pure speed rule), `Utilities/ProfileSanitizer` (pure profile repair).
- Tests: `MovementCheck.spec` (5), `ProfileSanitizer.spec` (6).
- Docs: `docs/AUDIT.md`.

**3. Files modified.**
- Server:
  - `PlayerDataService`: leave/autosave race, sanitizer.
  - `AntiExploitService`: MovementCheck, `IsFlagged`, early-joiner exemption.
  - `NPCService`, `QuestService`: flagged players ignored.
  - `MapService`: stray template spawn removed.
  - `Combat/Telegraph`: ground ray ignores all combatants.
- Client: `EncounterController` (phase UI without the streamed model).
- `GameConfig`: v0.6.0.
- Docs: README, MILESTONES (S6), TEST_PLAN (5.5, 5.6, 6.5–6.7), ARCHITECTURE.

**4. Technical implementation.** See `docs/AUDIT.md` §1 (bugs F1–F8) and §2 (findings by area).

**5. Dependencies.** None added.

**6. Tests executed (cloud, no Studio).** `scripts/verify.sh`:
- StyLua ✅
- Selene ✅ 0/0
- Rojo build ✅
- Unit tests ✅ **151/151**

A Luau type check (`luau-lsp`) could not be run: the environment refused to execute the downloaded binary.

**7. Not yet verified.** AUDIT.md §4. **No Studio runtime test and no device test have been executed.**

**8. Remaining problems.**
- Fly/noclip isn't detected.
- Several sound IDs and every animation ID are empty.
- `AbilityRemote` has no listener.
- Terrain water memory on phones is unmeasured.
- Joystick coordinate spaces on notched phones are unverified.

**9. Next task.** Run AUDIT.md §4 in Studio and on a phone, then fix what it finds before new content.

---

## Entry 8 — Cinematic boss HUD

**1. Objective.** Replace the boss bar with a cinematic, modular boss encounter HUD: portrait, level, type, name, title, status icons, an ornamental HP bar, phase indicator and threat. It must work on PC and mobile, and gameplay must stay untouched.

**2. Files created.**
- `src/client/UI/BossHUD/{init,Kit,Portrait,HealthBar,PhaseIndicator,StatusIcons}.luau`
- `src/shared/Config/BossHUDConfig.luau`, `src/shared/UI/BossHUDModel.luau`
- `tests/BossHUD.spec.luau`
- `tools/ui-preview/{bosshud.luau,bosshud_render.js,bosshud.sh}`
- `docs/BOSS_HUD.md`, `docs/bosshud-preview.png`

**3. Files modified.**
- `UIController`: boss bar replaced by BossHUD; layouts can now pick variants. API: `ShowBoss`, `SetBossPhase`, new `BossDefeated`, `HideBoss`.
- `EncounterController`: passes phase count and an animate flag, plays the defeat animation, and no longer hardcodes the boss name in its messages.
- `BossService`: presentation attributes only.
- `BossConfig.Presentation`.
- `UIConfig`: boss HUD sizes and phone limits.
- `UILayout`: variant choice; on phones the HUD goes in the top strip and is fitted around the buttons.
- `tools/lint/roblox_lite.yml`: adds `Font`.
- Docs: `UI.md`, `TEST_PLAN.md`.

**4. Technical implementation.** See `docs/BOSS_HUD.md`.

**6. Tests executed (cloud, no Studio).**
- `scripts/verify.sh`: StyLua ✅, Selene (offline std) ✅, Rojo build ✅, unit tests ✅ **171/171**.
- `tools/ui-preview/bosshud.sh`: the real HUD modules ran on a mock engine through 5 fight states plus hide and missing-Humanoid checks, with no errors. Preview image produced.

**7. Not yet verified.** See BOSS_HUD.md, "Testing status", and TEST_PLAN H.1–H.9. **No Studio runtime test and no device test have been executed.**

**8. Remaining problems.**
- Status icons use text glyphs until icon assets are uploaded.
- Portrait framing of the ViewportFrame camera is untuned.
- Tooltips only align correctly while the HUD is unrotated.

**9. Next task.** Run TEST_PLAN H.1–H.9 in Studio and on a phone, then tune portrait framing and fonts.

## Entry 9 — Balancing and beatability update

**1. Objective.** The game was too hard to finish. Make it genuinely beatable with exactly three opponents: the WEST Veteran (easy), the EAST Elite (medium) and the NORTH Iron Captain (hard but beatable). Make progression matter, and keep combat fair. Do this without fake difficulty settings, client-trusted damage or an invincible player.

**2. Diagnosis.** See `docs/BALANCE.md` §1. In short:
- The player did not scale with level.
- There was no real healing.
- The boss had 2400 HP, heavy hits, escalating multipliers and short recoveries.
- A 7-enemy camp with long aggro range sat at the start.
- Enemies aggroed through walls.
- The Duelist parried 35 % of swings.
- Enemies had no punish windows.

**3. Changes.** All numbers are in `docs/BALANCE.md` §3, and code changes in §4.
- **Player.** 150 base HP, +15 HP / +8 % damage / +3 % defense per level. Stronger attacks. More forgiving dodge and parry. Server-side healing: regen, kill heal, parry heal, phase heal, level-up heal.
- **Enemies.** One Veteran in the west and one Elite at the east forest edge. They have line-of-sight aggro and recovery scaling.
- **Boss.** 1400 HP and lower damage. Long recoveries and gentle phase multipliers; phases add patterns.
- **Quest.** Now 8 steps: Veteran, then Elite.

**4. Tests executed (cloud, no Studio).** `scripts/verify.sh`: StyLua ✅, Selene (offline std) ✅, Rojo build ✅, unit tests ✅ **186/186**. New: `tests/Balance.spec.luau`. Updated: EnemyConfig, IslandLayout, Quest and Config specs.

**5. Not yet verified.** Win rates and feel, which need Studio playtests (`TEST_PLAN.md` §2e, B.1–B.14). **No Studio runtime test has been executed.**

**6. Remaining problems.** Abilities, crits and a coin shop do not exist yet, so they were not tuned (BALANCE.md §6). Old mid-quest saves shift one step.

**7. Next task.** Playtest B.1–B.14 with 3–5 fresh testers. Record win rates and tune with BALANCE.md §7.

## Entry 10 — NPC AI and combat damage repair

**1. Objective.** The three opponents did not react, chase or land attacks, and combat felt non-functional. Fix the underlying causes without rebuilding systems, keeping the map, UI and opponent locations.

**2. Root causes found (code inspection; no Studio access here).**
1. **`AIUtil.flatDistance` returned 0 or 1.** It computed `ModelUtil.flat(a - b).Magnitude`, but `flat()` returns a normalised direction. As a result:
   - Every enemy believed the player was always inside attack range. It never chased, and swung at the air from wherever it stood.
   - The leash and "back home" checks always passed.
   - `BossService.inArena` treated every player anywhere on the island as inside the arena. The boss fight started at spawn, the boss never walked to anyone, and ranged patterns were never chosen.
2. **Enemies ignored attacks.** A player who hit an enemy that had not detected them (e.g. from behind cover) was never targeted.
3. **No target loss or reacquire rule** beyond the leash. There was also no death reaction on the client.

**3. Changes.**
- `ModelUtil.flatDistance` (new) and `AIUtil.flatDistance` fixed.
- `server/AI/MeleeLogic.luau` (new, pure): the detection, drop and engage decisions.
- `EnemyBrain` rewritten around MeleeLogic:
  - modes Idle / Engage / Return, with per-tick actions Chase / Attack / Recover / Reassess / Wait / Dodge / Blocking / Stunned in the `AIState` attribute;
  - it aggros on whoever hits or threatens it;
  - it loses a target hidden and out of range after 4 s;
  - it reacquires on the way home.
- `CombatConfig.Debug.LogHits` and `EnemyConfig.Debug.LogAI` diagnostics.
- A client Death pose for enemies.
- `tests/MeleeLogic.spec.luau` (new); the test prelude stubs CollectionService.

**4. Damage pipeline.** Re-read end to end: client input → `CombatRemote` → rate limit → `CombatService.RequestAttack` (server CanAct and cooldowns) → `AttackResolver` → `ExecuteAttack` (server windup, then `Hitbox.QueryBox` from the server's copy of the attacker) → `ApplyHit` (PvP / NPC rules) → `DefenseResolver` → `dealDamage` (`Humanoid:TakeDamage`, attribution per player) → `HitResolved` / VFX → client hit reaction, damage numbers and boss HUD (`HealthChanged`). No defect was found in this chain by inspection, and damage is computed only on the server. The new logs show exactly where a hit stops if Studio testing disagrees.

**5. Tests executed (cloud, no Studio).** `scripts/verify.sh`: StyLua ✅, Selene ✅, Rojo build ✅, unit tests ✅ **196/196** (10 new: distance regression, detection, target drop, engage decisions, a full idle→chase→attack→recover→reassess→attack loop, enemy reach).

**6. Not verified.** Everything that needs the engine: pathing, raycast line of sight on the real map, hit registration and the HUD. **No Studio runtime test has been executed.** Follow `TEST_PLAN.md` §2f (C.1–C.14).


## Entry 11 — Tutorial removed; opponents and damage verified end to end (v0.7.0)

**1. Objective.** Remove Harbor Master Wren and the whole tutorial, so a player can spawn and fight immediately. Make sure the three opponents (WEST Veteran, EAST Elite, NORTH Iron Captain) detect, chase and damage the player, that the player's hits lower their real HP, and that all three can be beaten. The user reported they "do absolutely nothing" and that HP does not decrease.

**2. Tutorial removal.**
- `NPCConfig.Npcs = {}`: no Wren, no NPC.
- `QuestConfig.Quests = {}`: no First Voyage quest, no forced sequence, no progression gate.
- `IslandLayout`: no Wren stand and no `HarborMasterWren` quest point; the hut stays as scenery.
- `AbilityConfig.UnlockedBy = nil`.
- The quest tracker is hidden until a quest exists, and has no default "practise on the dummies" text.
- The quest and NPC engines remain, idle, for future content.
- Tests were rewritten to use a fixture quest. A "Tutorial removed" suite checks there is no Wren and no auto-start quest.

**3. Diagnosis.** There is no Studio access here, so a **headless simulation** was built, `tools/server-sim`. It runs the unmodified `src/` server and client scripts on a fake engine. In strict mode every property, method, event and enum the scripts use is also checked against Roblox's published API dump. Findings:
- With the Entry 10 distance fix in place, the server logic works end to end. Boot, spawning, detection, chase, enemy attacks landing on the player, player attacks lowering enemy HP, deaths, rewards, boss intro, phases, victory and boss HUD numbers all behave correctly in the sim. No API misuse was found in any exercised path.
- The **client** boots, a click sends `M1`, Q sends `Dodge`, F sends block, and the boss HUD follows the boss Humanoid's real health.
- The sim therefore could not reproduce "do nothing" / "HP does not decrease" with this code. Remaining likely causes in Studio:
  - an older build: the flatDistance bug produced exactly these symptoms;
  - a failure specific to the place. Before this entry, one service failing at boot disabled *everything*, and an enemy whose setup failed after it was placed stood in the world with no brain and no combat state: visible, ignoring players, and immune to damage.

**4. Changes (hardening for those cases, plus two real gaps the sim found).**
- `Bootstrap.server` / `Bootstrap.client`: a failing service or controller is reported in red (`... FAILED - this system is disabled`) and the **others keep running**. `ReplicatedStorage.BootErrors` counts the failures. Before, a single failure aborted the whole boot.
- `EnemyService.Spawn`: the setup after the rig is built runs protected. On failure the model is removed and Output says why (`... failed to spawn and was removed: ...`), so no inert enemy is ever left standing. Opponents now spawn in order, and Output lists them: `[EnemyService] opponents ready: ...`.
- `MeleeLogic.HearRange = 12`: a player this close is noticed even without line of sight. A terrain bump or crate edge between two eye lines can no longer leave an enemy ignoring someone next to it.
- `CombatConfig.HitboxBehindReach = 1.5` / `Hitbox.MeleeBox`: every melee box also reaches 1.5 studs behind the attacker's centre. Found by the sim: a lunge could carry an enemy *through* a player who stood still, and every following swing missed because the box only extended forwards. In Studio, collisions make this rarer, but point-blank targets are now always hit.
- `GameConfig.Version` 0.7.0: Output's `[Bootstrap]` line shows which build is running.

**5. Tests executed (cloud, NOT Roblox Studio).**
- `scripts/verify.sh`: StyLua ✅, Selene ✅, Rojo build ✅, unit tests ✅ **198/198**, server simulation ✅.
- `tools/server-sim/run.sh` with the API dump (strict): **server 23/23, client 14/14**. Results in the sim:
  - The bot walks from the pier. The Veteran (moves ~20 studs to it) and the Elite detect it, chase it and damage it. The bot kills the Veteran in ~12 s and the Elite in ~32–39 s with no deaths, using only M1, plus dodges against the Elite.
  - In the arena, BossStart is sent and the boss walks to the bot. Phases 2 and 3 are announced.
  - The bot is killed on purpose at 75 % boss HP. The boss resets when the arena empties; the bot respawns, walks back and wins, and `BossEnd "Defeated"` is sent.
  - The naive bot needed several attempts after the reset (Slam and Cleave did most damage), so the boss is hard but beatable even without blocking.
- No Studio runtime test has been executed.

**6. Not verified.** Everything the fake engine cannot model: real physics, collisions and terrain shape, replication and network ownership, animation playback, rendering, and feel. Follow `TEST_PLAN.md` §2g (tests A–G) in Studio.
