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
