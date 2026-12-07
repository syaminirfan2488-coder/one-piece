# Setup Instructions (exact steps)

Two ways to run the game. **Option A needs nothing but Roblox Studio.**

## Option A — open the place file (5 minutes)
1. Install **Roblox Studio**: go to `create.roblox.com`, click **Start Creating**, install, sign in.
2. Get `ProjectGrandLine.rbxlx`:
   - from the chat (attached file), **or**
   - build it yourself (Option B, step 5).
3. In Studio: **File → Open from File…** → choose `ProjectGrandLine.rbxlx`.
4. **View → Output** (keep this window open; errors appear here).
5. **Home → Game Settings → Avatar → Avatar Type → R15 → Save.**
   (If Game Settings asks you to publish first, do step 8 now, then come back.)
6. Press **Play** (F5).
7. Check the Output shows, in this order:
   - `[PlayerData] DataStore unavailable in Studio … NOTHING WILL BE SAVED.` (yellow — expected before publishing)
   - `[Bootstrap] Project Grand Line v0.2.0 server ready in …s: AntiExploitService, …`
   - `[Bootstrap] client ready (server v0.2.0)`
8. *(Saving / phone testing)* **File → Publish to Roblox → Create new experience → Create.** Then **Game Settings → Security → Enable Studio Access to API Services → Save.**

## Option B — sync from the source code with Rojo (for development)
1. Download the code: on GitHub open the repository, switch the branch selector to `ccr-2f4a2475-ajfhjh`, **Code → Download ZIP**, unzip. (Or `git clone` and `git checkout ccr-2f4a2475-ajfhjh`.)
2. Install **Rokit**: follow `github.com/rojo-rbx/rokit` (one install command for Windows/macOS/Linux).
3. In a terminal inside the project folder: `rokit install` (installs Rojo 7.4.4, Selene, StyLua as pinned in `rokit.toml`).
4. Install the Studio plugin: `rojo plugin install`, then restart Studio.
5. Either **build a file**: `rojo build -o ProjectGrandLine.rbxlx` → continue at Option A step 3,
   **or live-sync**: `rojo serve` → in Studio open a new **Baseplate** → **Plugins → Rojo → Connect** → continue at Option A step 4. Edits to `src/` now appear in Studio instantly.
6. Before committing changes: `scripts/verify.sh` (needs Rust for the unit-test step: `rustup.rs`).

## Play: the three opponents
You spawn on the pier and can move and fight at once: no tutorial, no NPC to talk to.
1. **WEST: Pirate Veteran** at the pirate camp (easy).
2. **EAST: Elite Bosun** at the forest edge (medium).
3. **NORTH: The Iron Captain** in the stone arena (hard, 3 phases). Walk into the ring to start the fight; if everyone in the arena dies or leaves, it resets to full health.

Each win gives EXP (levels raise your health, damage and defense) and coins. Output shows `[EnemyService] opponents ready: ...` when the Veteran and Elite are up. The full Studio check is `docs/TEST_PLAN.md` §2g (tests A–G).

Testing tip: data is saved per player in Studio's mock store only for the session, so each Play starts at level 1.

## Try the combat (training ring, straight inland from the pier)
| Goal | Do this | You should see |
|---|---|---|
| 4-hit combo | Click ×4 (or hold) on a **Training Dummy** (tan) | 4 swings, numbers 7/7/8/14 at level 1 (+8 % per level), 4th knocks it down and away |
| Heavy | **R** | Slow overhead, 18 dmg, Heavy slot cooldown 3.5 s |
| Launcher → air | Click, click, **R**, then **Space** + click | Dummy flies up, you slam it down |
| Dash attack | **Q** then click | Dodge, then a long thrust |
| Guard & guard break | Hit the **Guard Dummy** (blue); then press **R** | "BLOCK" numbers; Heavy shows "GUARD BREAK" |
| Block | Hold **F** next to the **Sparring Dummy** (red) | Its slow 3-hit chain shows "BLOCK"; guard meter drains |
| Perfect block + counter | Tap **F** as its blade comes down, then click | "PERFECT", cyan flash, "COUNTER!", knockdown counter |
| Dodge | **Q** through its swing | "MISS" |
| Lock-on | **T** | Gold outline, camera frames you and the target |

## Fight enemies and the boss (Stage 3)
| Where | What | Tips |
|---|---|---|
| **Pirate camp** — from the training ring, head west (left when facing inland from the pier) | **Pirate Veteran** (easy) | Gold glint = block or parry; **red** glint = guard break, dodge it. After each attack it pauses: hit back then. |
| **Forest edge** — east of the ring | **Elite Bosun** (medium) | Ignores flinching until ~40 damage breaks its poise. Dodge its red-glint Heavy. |
| **Boss arena** — north of the ring, stone circle | **The Iron Captain** | Red ground markers fill in, then hit: get out before the fill reaches the edge. Break his poise (thin gold bar) to stagger him. |

Full details and tuning: `docs/ENEMIES_AND_BOSS.md`. Balance numbers and how to tune them: `docs/BALANCE.md`.

**Test with lag** (checks the network fairness features): **File → Studio Settings → Network → Incoming Replication Lag = 0.1** → Play. Perfect blocks and dodges should still work when your timing is right on screen. Set it back to 0 afterwards.

**Test multiplayer**: **Test** tab → Clients and Servers → **2 Players** → **Start**.

**Test mobile**: **Test** tab → **Device** → pick a phone (try iPhone SE, a notched iPhone and an iPad) → Play. Move with the joystick by touching anywhere in the bottom-left area; push it to the rim to sprint. Buttons sit bottom-right (ATTACK is the big one). If anything overlaps, the Output shows a `[UILayout]` warning naming it. Layout details: `docs/UI.md`. Or publish (step 8) and open the game from the Roblox app on your phone (Profile → Creations).

## Tuning
All combat numbers: `src/shared/Config/CombatConfig.luau` (with Rojo, save the file and press Play again). Turn on `Debug.ShowHitboxes = true` to see every hitbox as a red box. See `docs/COMBAT.md` for what each value does.

## Troubleshooting
| Symptom | Cause / fix |
|---|---|
| Red error starting `[Bootstrap] <Name>:Init FAILED` (or `:Start` / `:require`) | That one system is disabled; the others still run. ReplicatedStorage's `BootErrors` attribute counts the failures. Copy the whole red block and send it. |
| An enemy is missing, or Output shows `[EnemyService] <Name> failed to spawn and was removed: ...` | Its setup failed; nothing half-built is left in the world. Copy the line and send it. |
| Enemies stand still / your hits do nothing | Turn on `CombatConfig.Debug.LogHits` and `EnemyConfig.Debug.LogAI` (TEST_PLAN §2f) and send the Output. Check you opened the **latest** `ProjectGrandLine.rbxlx` (Output's `[Bootstrap]` line shows the version). |
| "This game needs R15 avatars" | Game Settings → Avatar → R15 (step 5). |
| No dummies in the ring + `[NPCFactory] could not build rig` | Rig creation failed in your environment. Put any R15 rig named `Training Dummy` in `ServerStorage.Assets.EnemyModels`, or send the error. |
| Kicked: "save data could not be loaded safely" | DataStore outage or API access off in a published place. Rejoin; check step 8. Nothing was overwritten. |
| No enemies at the camp / `[EnemyService] ... brain error` | Copy the red/orange text and send it. |
| `[BossService] no BossArenaCenter / IronCaptain markers` | You use a hand-built `Map` without the boss markers. Tag a part `SpawnMarker:BossArenaCenter` and one `SpawnMarker:IronCaptain`, or delete the Map. |
| Startup warning `[MapService] over mobile budget` | Too many parts/lights were added; see `docs/ISLAND_AND_QUEST.md`. |
| Island missing, flat grey plate | Something named `Map` already exists in Workspace (the generator then assumes a hand-built map). Delete it. |
| Attacks feel unresponsive | Make sure nothing else is bound to LMB/R/F/Q; check the Output for `[AntiExploit]` warnings. |
| Phone shows Roblox's own thumbstick and jump instead of ours, and Output says `[TouchController] PlayerModule unavailable` | A custom/forked PlayerModule is in StarterPlayerScripts. Remove it, or set `UIConfig.CustomJoystick = false` to keep Roblox's controls on purpose. |
| `[UILayout] ... overlaps ...` warning in Studio | The screen size hit a layout case the tests don't cover. Copy the warning (it names the size) and send it. |
| On a phone the stick appears offset from your thumb | Report the device model: the safe-area/inset assumption in `TouchController` needs adjusting (see `docs/UI.md`). |
| Pressing Shift toggles a lock cursor | Shift-lock option is disabled by the project; if you built your own place, set StarterPlayer → EnableMouseLockOption = false. |
