# Stage 6 — Project audit (v0.6.0)

**Scope:** every Luau module under `src/`, the Rojo project, the configs and the tests. The audit covered Luau errors, dependencies, networking, exploit resistance, DataStore handling, animation, mobile performance, VFX, sound and gameplay flow.

**How it was done:** by reading the code, plus Selene, StyLua, a Rojo build and the Luau unit tests in this repository.
- **No Roblox Studio session and no device were available.** Every finding below comes from code inspection and offline tests, not from gameplay.
- **No Luau type checker ran.** Running `luau-lsp analyze` needed a downloaded binary, and the environment refused to run it. Type errors that only the Roblox type checker would catch may still exist. Run *Script Analysis* in Studio once (see §4).

Legend: ✅ fixed in this stage · 📝 documented, not changed · 🔍 needs Studio/device to confirm

---

## 1. Confirmed bugs fixed

| # | Area | Bug | Fix | Proof |
|---|---|---|---|---|
| F1 | DataStore | **The session lock could be re-taken after a player left.** An autosave queued behind the leave-save waited for it, then wrote again with `Session = thisServer`. The player was locked out of every other server for `SessionLockTimeout` (600 s). | `PlayerDataService`: a `leaving` set. The autosave loop skips leaving players. A non-release save that waited re-checks `leaving` and the profile identity, and returns without writing. | Code review. 🔍 TEST_PLAN 5.5 |
| F2 | DataStore | **A corrupted or hand-edited profile could break the server or grant things.** The old `reconcile` only filled missing keys. A string `Level`, a NaN `Coins`, a negative EXP or a non-table `Quests` went straight into gameplay. | New pure `Utilities/ProfileSanitizer`. It fills missing keys, replaces values of the wrong type with defaults, clamps Level/Exp/Coins/Stats to whole finite numbers in range, and drops junk ability and quest entries. Repairs are logged. | `tests/ProfileSanitizer.spec` (6) |
| F3 | Exploits | **A teleport was accepted after one strike.** After a too-fast step, the speed check measured the *next* step from the teleported position, so standing still at the destination cleared the strike. | New pure `Utilities/MovementCheck`. Speed is measured from the last *valid* position and time. A strike keeps that position. A player is pulled back to it after 3 strikes. | `tests/MovementCheck.spec` (5) |
| F4 | Exploits | **Quest and NPC interactions trusted a position that was under suspicion.** A player mid-teleport could complete Talk, Discover or Enter stages from the illegal position. | `AntiExploitService:IsFlagged`. NPCService prompts, the Discover prompt and the Enter zone check ignore flagged players. | Code review |
| F5 | Exploits | Players who joined before `AntiExploitService:Init` ran (Studio Play Solo) got no `CharacterAdded` exemption, so a respawn could strike them. | Init also watches players already present. | Code review |
| F6 | Gameplay flow | **Players could spawn inside terrain.** The place template's `SpawnLocation` sits at the origin, which is buried under the island ground inside the training ring. | `MapService` removes stray `SpawnLocation`s directly under Workspace when it generates the island. `HarborSpawn` on the pier is the only spawn. | Code review. 🔍 TEST_PLAN 2.1 |
| F7 | VFX / combat | **Anchorfall circles could float.** The telegraph ground raycast ignored only the attacker. The boss aims Anchorfall at players, so the ray hit their head and the danger circle drew on top of them. | `Telegraph.groundY` excludes every tagged combatant. | Code review. 🔍 TEST_PLAN 2.x boss |
| F8 | UI / streaming | **The boss phase bar didn't update if the boss model hadn't streamed in** for a client (StreamingEnabled). The handler returned early when the model was nil. | `EncounterController.onBossPhase` always updates the bar and banner. Only the camera focus and the roar need the model. | Code review |

## 2. Area-by-area findings

### Luau errors / dependencies
- ✅ Selene: 0 errors, 0 warnings. StyLua is clean. Rojo builds.
- ✅ There are no circular `require`s. Services start in `Bootstrap.server` ORDER and controllers in `Bootstrap.client` ORDER. Each Init/Start is pcall-wrapped and logs its module name.
- ✅ There are no third-party packages (no Wally). All modules are first-party.
- 📝 No static type check ran (see the top of this document).

### Networking
- ✅ Every RemoteEvent is created by the server under one `Net` folder. The client only `WaitForChild`s.
- ✅ Every `OnServerEvent` validates action strings against an enum, checks types and NaN/inf vectors (`Validate`) and is rate limited (`AntiExploitService:CheckRemote` token buckets).
- ✅ VFX uses an UnreliableRemoteEvent, so a lost effect never blocks gameplay.
- 📝 `AbilityRemote` exists but has no server listener yet. Devil-fruit-style powers are out of scope for this prototype. Messages to it are dropped harmlessly.
- 📝 Roblox queues an event that arrives before the first listener connects, then delivers the queue to that first listener only. Two client controllers listen on `Net.UI`. Both connect during the same bootstrap frame, before the server sends anything to that player, so the risk is low. 🔍

### Exploit resistance
- ✅ Combat is server-authoritative: the server owns state, cooldowns, hitboxes, damage, block and dodge windows and rewards.
- ✅ Rewards pay once per enemy and need a minimum damage share. Quest stages advance inside a single data mutation, so each pays exactly once.
- 📝 **Flying and vertical movement are not checked.** The speed rule is horizontal only, so jumps, falls and knockback don't false-flag. A noclip or fly exploit can move slowly through the air.
- 📝 Attack direction comes from the client's own character facing (Roblox replicates the character's physics from the client). It can't add reach or damage: the server-side hitbox and range still apply.

### DataStore
- ✅ F1, F2. A session lock with a timeout, UpdateAsync only, retries with backoff, a kick (no default overwrite) when a load fails, a release on leave and BindToClose with a 25 s budget. Studio falls back to an in-memory store and warns about it.
- 📝 There is no per-key write throttle. One autosave every 120 s plus one leave-save stays far below Roblox limits.
- 🔍 All persistence checks need a published place with API access: TEST_PLAN §5.

### Animation integration
- ✅ Every animation key that code plays has a procedural fallback pose (Motor6D C0 tweens), so nothing errors without assets.
- 📝 **Every `AnimationConfig` ID is empty, deliberately.** No asset IDs were invented. Real animations need uploading and their IDs filled in (see `docs/ASSETS.md`).
- 🔍 Procedural poses depend on standard R15 Motor6D names. A custom rig or a layered-clothing avatar needs checking in Studio.

### VFX
- ✅ Effects are pooled (`Pool`) and capped. Telegraphs carry `LandsAt` in server time, so circles shrink on time for laggy clients. F7.
- 🔍 Particle counts and transparency costs on low-end phones haven't been measured.

### Sound
- ✅ AudioController skips empty IDs silently. Some keys use built-in `rbxasset://sounds/` files.
- 📝 `Impact`, `Block`, `PerfectBlock`, `GuardBreak`, `Dodge` and `Land` have **empty IDs**, so those actions are silent. They need licensed sounds uploaded to the group or account. There is no music yet.

### Mobile performance
- ✅ StreamingEnabled (target 360, min 128). NPC models use Atomic streaming. Enemy brains run in one loop at a fixed tick rather than one thread per enemy.
- 📝 Terrain water is one 1024×1024 block. Its memory cost on phones hasn't been measured.
- 📝 `AIUtil` engagement sets can hold a dead enemy's model until the next count. This is a small, temporary leak.
- 🔍 There is no FPS or memory measurement yet. TEST_PLAN §7 sets the budget.

### Gameplay flow
- ✅ The quest chain is Talk → Train → Defeat → Discover → Enter → DefeatBoss → Talk. Every stage is driven by a server event. A missing Discover marker produces a startup warning. F6, F8.
- 🔍 The pacing and difficulty of the boss fight need a playtest.

## 3. Test results (cloud, this stage)

`scripts/verify.sh`:
- StyLua ✅
- Selene ✅ (0 / 0)
- Rojo build ✅
- Luau unit tests ✅ **151 / 151** (11 new: MovementCheck 5, ProfileSanitizer 6)

**No Studio runtime test and no device test have been executed.**

## 4. Still requires Roblox Studio / a device

1. **Script Analysis** (View → Script Analysis): confirm there are no type errors. This replaces the type check that couldn't run here.
2. TEST_PLAN §2: the full single-player run, including spawning on the pier (F6) and boss Anchorfall circles on the ground (F7).
3. TEST_PLAN §3: touch controls on a real phone. Check the joystick's offset on notched phones and the hand-over to Roblox's ControlModule when switching input.
4. TEST_PLAN §4: multiplayer, including a second client joining during the boss phase change (F8).
5. TEST_PLAN §5: persistence in a published place, including 5.5 (leave and rejoin another server at once, F1) and 5.6 (corrupted profile, F2).
6. TEST_PLAN §6: exploit checks, including 6.5 (teleport correction, F3) and 6.6 (prompts while flagged, F4).
7. TEST_PLAN §7: performance on a mid-range phone.
