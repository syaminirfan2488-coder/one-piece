# F. Prototype Testing Plan

Two kinds of verification, kept strictly separate:

| Kind | Where | Who/what | Status |
|---|---|---|---|
| **Static & unit** | Any machine | StyLua (Luau parse + format), Selene (lint), `rojo build`, Luau unit tests on the real Luau VM | ✅ automated, passing |
| **Headless simulation** | Any machine | `tools/server-sim/run.sh`: the real server and client scripts on a fake engine (see §1b). An approximation, **not** Roblox | ✅ automated, passing |
| **Runtime / gameplay** | Roblox Studio + devices | A human playtester following §2–§5 | ⬜ **not yet executed** |

## 1. Automated checks (run before every commit)

```bash
scripts/verify.sh   # stylua --check, selene, rojo build, Luau unit tests
```
Current unit coverage (54 tests) also includes `DefenseResolver`: every verdict branch, late dodge/block inside the latency allowance, spam-protected block, back hits, guard depletion pace, stun-resistance chain/window/immunity, poise absorb/break/refill, and that a full 4-hit chain is never cut by stun resistance. Earlier coverage (35 tests): `AttackResolver` (chain, reset window, launcher, heavy cooldown, air slam, dash strike fallback, counter priority, config completeness), `RateLimiter` (burst, refill, cap, key isolation), and shared config sanity (version format, feature flags, EXP curve, health scaling, save template, lock vs autosave timing, ability slots/bindings/fields/energy/ultimate lockout, quest stage flow and data, rewards, dodge i-frames vs cooldown).

## 1b. Headless server/client simulation (`tools/server-sim`)

```bash
tools/server-sim/run.sh                                   # server scenario (run by verify.sh)
ROBLOX_API_DUMP=path/to/API-Dump.json tools/server-sim/run.sh   # + strict API checks + client scenario
```
It boots the unmodified `src/` scripts on a small fake engine (virtual clock, instances, attributes, tags, humanoid walking on a flat plane, oriented-box hitbox queries, raycasts) and:
* **server**: boots every service, checks the three opponents exist where they should, then a bot player walks from the pier and fights WEST Veteran → EAST Elite → NORTH Iron Captain only through `CombatRemote` (M1 / Dodge), dies once on purpose mid-boss, respawns, walks back and wins. Checks detection, chasing, damage both ways, deaths, boss HUD events (BossStart / BossPhase / BossEnd Defeated), no tutorial, no errors.
* **client** (strict mode only): boots every controller as a LocalPlayer, checks a click sends `M1`, Q a Dodge, F BlockStart/BlockEnd, that enemy swing/hit broadcasts are handled, and that the boss HUD opens on BossStart and its numbers follow the boss Humanoid's real health.
* **strict mode** checks every property write, method call, event and enum the scripts use against Roblox's published API dump (e.g. from github.com/MaximumADHD/Roblox-Client-Tracker), so a misspelt member or wrong value type fails here as it would in Studio.

What it can NOT show: real physics (character collisions, terrain shape, falling), replication and network ownership, animation playback, rendering, or how the game feels. It is evidence that the scripts' logic works end to end; Studio testing (§2g) is still the acceptance test.

## 2. Studio smoke test — single player (Steps 2–6)
Setup: `rojo serve`, connect the Rojo plugin, **Play** (F5). Turn on `CombatConfig.Debug.ShowHitboxes` for 2.6–2.8.

| ID | Steps | Expected |
|---|---|---|
| 2.0 | Game Settings → Avatar → R6, press Play | Warning in output + on-screen "needs R15" message; nothing hangs. Set back to R15. |
| 2.1 | Press Play | Output shows `[Bootstrap] Project Grand Line v0.2.0 server ready in …s` (and per-service Init timings in Studio), then `[Bootstrap] client ready`. No errors. Island, pier, training ring, 5 dummies appear. In Studio without API access: a clear "NOTHING WILL BE SAVED" warning. |
| 2.2 | Spawn | You stand on the pier holding a cutlass. HUD: player panel, action bar. No quest tracker, no dialogue, no tutorial. |
| 2.3 | Walk/run/sprint | Default 18, `Shift` 28 with wider FOV, `Ctrl` 10. No Shift-lock toggling. |
| 2.4 | Jump off a height | Hard landing dips camera and puffs dust. |
| 2.5 | `LMB` ×4 on Training Dummy | 4 distinct swings, trails, damage numbers 6/6/7/12, 4th knocks the dummy down and away, combo counter shows. |
| 2.6 | Hold `LMB` | Chain continues automatically, short pause after finisher. |
| 2.7 | `LMB, LMB, R` | Third action is Launcher; dummy flies up. Then jump + `LMB` → Air Slam drives it down. |
| 2.8 | `R` alone | Slow overhead, 15 dmg, Heavy slot shows 3.5 s cooldown. |
| 2.9 | `Q` then `LMB` | Dodge burst + DashStrike thrust. Dodge slot shows 1.5 s cooldown. |
| 2.10 | `LMB` on Guard Dummy | "BLOCK" numbers, low chip damage; after enough hits → "GUARD BREAK". `R` breaks guard immediately. |
| 2.11 | Stand by Sparring Dummy, hold `F` | Its 3-hit chains show "BLOCK"; your guard meter drains then refills. |
| 2.12 | Tap `F` just as its swing lands | "PERFECT", cyan flash, dummy staggers, "COUNTER!" prompt. Press `LMB` (still holding F is fine) → Counter knockdown. |
| 2.13 | `Q` through its swing | "MISS" over you, no damage. |
| 2.14 | Spam `F` | Re-raising within 0.35 s never yields "PERFECT". |
| 2.15 | Let it hit you repeatedly | You get stunned, knocked back; after ~7 hits in 2.4 s you stop being stunned briefly. |
| 2.16 | `T` near dummies | Gold outline + diamond on the most central target, camera frames both, character faces it. `T` again or walk 95 studs away releases. |
| 2.17 | Kill a dummy | It dies, disappears, respawns after ~4 s. |

### 2b. Stage 2 additions
| ID | Steps | Expected |
|---|---|---|
| 2.18 | Watch the Sparring Dummy | Its swings visibly wind up (~0.4 s) before connecting; pose and slash line up with the hit. |
| 2.19 | Studio Settings → Network → Incoming Replication Lag 0.1, then perfect-block / dodge the Sparring Dummy | Still works when timed on screen. Damage numbers on you appear up to ~0.15 s after the hit (expected). |
| 2.20 | Hold LMB with lag 0.1 | Chain never resets to hit 1 mid-combo. |
| 2.21 | Hit a dummy from behind | It pitches forward (back-hit reaction) instead of back. |
| 2.22 | Perfect-block the Sparring Dummy mid-chain | Its chain stops; it restarts from hit 1 later. |

### 2c. Stage 3 — enemies and the Iron Captain
Pirate camp: west of the training ring. Arena: north (stone circle with pillars, open to the south).

| ID | Steps | Expected |
|---|---|---|
| 3.1 | Walk towards the camp | Exactly **one** enemy there: the Pirate Veteran. It notices you only within ~26 studs **and** with a clear line of sight (hide behind a tent: it does not aggro through it). Every swing shows a gold glint first. |
| 3.2 | Walk east to the forest edge | Exactly **one** Elite Bosun at the forest's west edge, facing the island centre. Nothing else attacks you on the way. |
| 3.3 | Run ~55 studs from either enemy | It gives up, walks home, heals to full. |
| 3.4 | Kill the Veteran | Toast `Pirate Veteran defeated +150 EXP +50 Coins`; you heal ~35 % and reach level 2 (full heal, max HP 165); it respawns after 30 s. |
| 3.5 | Fight the Elite | Light hits don't flinch it until ~40 damage lands, then "STAGGER" for 2 s. Its Heavy shows a **red** glint (guard break: dodge it). It sometimes (~12 %) perfect-blocks a swing and back-steps after 3 hits. |
| 3.6 | After any enemy pattern | It stands still for a visible beat (long recovery + pause): you always have time for at least 2 hits. |
| 3.7 | Enter the arena | Boss bar + "THE IRON CAPTAIN" banner, roar, camera eases toward it; you can still move. Hits during intro show "IMMUNE". |
| 3.8 | Phase I | Cleave combo (3 swings, glints), Slam (red circle filling in ~1 s), Charge (red lane). Dodging out/through avoids damage; perfect block works on cleaves. |
| 3.9 | Break poise | Poise bar (thin gold under health) empties → stagger 2.5 s, markers on the ground vanish. |
| 3.10 | Bring it below 66 % / 33 % | Phase banner, roar, brief IMMUNE, every fighter heals 20 %; phase label updates; Phase III adds Anchorfall (3 circles at your position in sequence). |
| 3.11 | Leave the arena mid-fight | "You left the arena", bar hides; after 6 s alone the boss resets (full health). |
| 3.12 | Die to the boss | Bar hides; boss resets 6 s later if nobody else is inside. |
| 3.13 | Defeat it | VICTORY banner + camera focus, then reward panel (+600 EXP +400 Coins, plus first-clear bonus once). Second kill: no bonus. Respawns after 60 s. |
| 3.14 | 2 players: one deals a single hit, the other the rest | Only the player above 5 % of damage is paid. |
| 3.15 | Performance | Server Script Activity: EnemyService + BossService well under 3 % with all enemies active. |

### 2d. Stage 4 — island
(The *First Voyage* tutorial quest and Harbor Master Wren were removed in Entry 11; their steps are gone.)

| ID | Steps | Expected |
|---|---|---|
| 4.1 | Play | Output: `[MapService] Saltmere Isle built: N parts, M lights` with N ≤ 700, M ≤ 16. No yellow budget warning. |
| 4.2 | Look around from the pier | Wrecked ship beside the pier, the empty harbor hut, harbor sign, dirt path inland. No NPC, no waypoint diamond. |
| 4.3 | Walk each path | Village (6 houses, well, stalls), ring, camp (west), forest (east), arena (north). No floating/buried props, roofs are pitched (not V-shaped), doors face the plaza. |
| 4.7 | Forest chest | Still there as scenery; it has no Search prompt (it belonged to the removed quest). |
| 4.12 | Phone / device emulator | Boss bar never overlaps the thumbstick or buttons. |
| 4.13 | Performance (phone) | MicroProfiler / Shift+F5: ≥ 30 FPS on a low-end phone, 60 on mid-tier around the village and forest. |

### 2e. Balance & beatability (acceptance)
Numbers come from `docs/BALANCE.md`. `tests/Balance.spec.luau` checks the maths; these steps check the *feel* and are the only way to measure win rates. Use a fresh profile (Studio play solo uses an in-memory profile, so every Play starts at level 1). Record wins/losses per fight; aim for Veteran 85–95 %, Elite 65–80 %, boss 50–70 % over ~10 attempts each by testers who have not memorised the fights.

| ID | Steps | Expected |
|---|---|---|
| B.1 | Count opponents (Explorer → Workspace → Enemies while playing) | Training dummies + `Pirate Veteran` + `Elite Bosun` + `The Iron Captain`. Nothing else, no duplicates after respawns. |
| B.2 | Level 1, fight the Veteran using only M1 | Win with health to spare. Dying takes ~27 slashes. |
| B.3 | Fight the Veteran while blocking every swing | Very little damage gets through (chip only); guard lasts several patterns. |
| B.4 | Dodge through a Veteran swing | No damage (0.35 s i-frames); dodge is ready again after 1.1 s. |
| B.5 | Level 2, fight the Elite | Needs blocking or dodging its red-glint Heavy; ~11 full combos to kill; dying takes ~25 slashes or ~10 heavies. |
| B.6 | Stand out of combat for 5 s after a fight | Health regenerates ~6 % of max per second (full in ~17 s). While fighting: only a slow trickle. |
| B.7 | Perfect-block (tap block just before a hit) | "PERFECT", the attacker is stunned, you heal 4 % of max HP. |
| B.8 | Level 3, boss Phase I | Each attack has a clear tell (glint or ground marker) and a visible recovery after it. A 4-hit combo fits after Slam / Charge / the third cleave. |
| B.9 | Boss Phase II / III | Phase banner heals you 20 %. New attacks appear (Double Slam, Charge→Slam, then Anchorfall); damage rises only 10 % / 20 %. |
| B.10 | Take hits on purpose in Phase III | You survive ~9 of the biggest hits from full health at level 3. |
| B.11 | Try to get stun-locked by any opponent | Never: after the last hit of a pattern you can always move/dodge before the next one. |
| B.12 | Hide behind a wall/rock/tent near an enemy | It does not notice you until you step into view (or within its range with sight). |
| B.13 | 2 players vs the boss | Both get phase heals and rewards (≥ 5 % damage each); only one enemy attacks each player at a time from the Veteran/Elite. |
| B.14 | Exploit check: client command bar `game.Players.LocalPlayer.Character.Humanoid.Health = 9999` | Not replicated; the server value is unchanged (health is server-owned). |

### 2f. NPC AI & damage pipeline (combat repair acceptance)
**Turn on the diagnostics first** (Studio only, turn them off again before publishing):
- `src/shared/Config/CombatConfig.luau` → `Debug.LogHits = true`. Output prints one line per resolved hit, like `[Combat] Player1 -> Pirate Veteran M1_2: Hit 7.0 dmg, health 156/170`. A player swing that touches nobody prints `hitbox found no combatant`.
- `src/shared/Config/EnemyConfig.luau` → `Debug.LogAI = true`. Prints `[AI] Pirate Veteran: target Player1 (detected)`, `dropped target (leash)` and mode changes.
- While playing, select an enemy under **Workspace → Enemies**. Its **AIState** attribute shows the live action: Idle / Chase / Attack / Recover / Reassess / Wait / Dodge / Blocking / Stunned / Return.
- To inspect every enemy at once, use the Studio command bar on the **Server** view during Play: `for _, m in workspace.Enemies:GetChildren() do print(m.Name, m:GetAttribute("AIState"), m.Humanoid.Health) end`

| ID | Test | Steps | Expected |
|---|---|---|---|
| C.1 | Veteran detects + chases | From the training ring, walk west into the camp opening | Within ~26 studs (with a clear view) AIState goes Idle → Chase. It runs to you and stops ~6 studs away. Output: `target ... (detected)`. |
| C.2 | Veteran attacks | Stand still in front of it | It turns to face you. A gold glint plays, then the swing. Your health bar drops; the damage number and red flash appear; Output shows `Pirate Veteran -> <you> M1_1: Hit`. It stands in **Recover**, then **Reassess** (a 2–3 s pause), then attacks again. It never swings continuously. |
| C.3 | Player damages Veteran | Click 4 times next to it | Each hit: damage number, the enemy flinches, and its nameplate bar shrinks. Output shows `-> Pirate Veteran ... Hit`, with health decreasing on each line. |
| C.4 | Defeat Veteran | Keep attacking | At 0 HP it collapses (Death pose), disappears after 1.5 s, the reward toast reads +150 EXP +50 Coins, you heal, and it respawns at the **same spot** 30 s later (only one Veteran). |
| C.5 | Respond to attacks | Walk up behind an idle Veteran out of its view (behind a tent) and hit it | It turns on you at once (`target ... (attacked)`). |
| C.6 | No wall aggro | Stand behind a camp tent within 20 studs | It does not notice you until you step into view. |
| C.7 | Lose target / reacquire | Aggro it, then run > 50 studs from its home | `dropped target (leash)`, AIState Return, it walks home and heals to full. Walk back in: it detects you again. |
| C.8 | Elite: C.1–C.4 | Forest edge, east of the ring | Same, plus: a red-glint Heavy (guard break), an occasional block or perfect block, a back-step after 3 quick hits, and a stagger once 40 damage breaks its poise. |
| C.9 | Boss detects only in the arena | Stand at the arena entrance (outside the stone ring) | Nothing happens, and there is no boss bar. Step inside: intro, then the boss bar. (Before the fix the fight started as soon as you spawned anywhere on the island.) |
| C.10 | Boss attacks | Fight in Phase I | It walks to you, cleaves (3 swings) and slams (a red circle filling in). Charge only starts from range. Hits lower your health (check Output). |
| C.11 | Boss takes damage, HUD | Hit it after the intro | Damage numbers appear and the HP bar drops with each hit. During the intro or a phase change, Output shows `Invulnerable` and the HUD shows the Immune icon. |
| C.12 | Defeat boss | Bring it to 0 | VICTORY banner, boss bar drains and closes, reward panel. |
| C.13 | 2 players | Test → Clients and Servers → 2 players; both hit the Veteran, then the boss | Output lines carry each player's name. Each player who did at least 5 % of the damage gets the reward; the boss pays both if both were in the arena. Each enemy attacks one player at a time. |
| C.14 | Locations | Count enemies in Workspace.Enemies | 3 training dummies, Pirate Veteran (west camp), Elite Bosun (east forest edge), The Iron Captain (north arena). No duplicates after respawns. |

If any test fails, copy the Output lines from the diagnostics above. They show which step failed: no `target` line means detection failed; `hitbox found no combatant` means the swing missed; no line at all means the server never received the attack.

### 2g. Urgent update acceptance — tests A–G (Studio)
Build or sync the project, open it in Studio, **Play** (F5). Turn on `CombatConfig.Debug.LogHits` and `EnemyConfig.Debug.LogAI` (§2f) so every step leaves a line in Output. Before starting, Output must show:
`[Bootstrap] ... server ready ...` with **no** "FAILED" text, and `[EnemyService] opponents ready: Elite at (52, -6), Veteran at (-89, -11)` (order may vary; the boss spawns separately in the arena).

| ID | Test | Steps | Pass when |
|---|---|---|---|
| A | Veteran | From the pier walk west to the pirate camp. Stop ~15 studs from the Veteran and wait 10 s. Then fight it with clicks. | It turns, walks to you and swings (gold glint, then the slash); your health bar drops (Output `Pirate Veteran -> <you> ...: Hit`). Each of your clicks shows a damage number and its bar shrinks (`<you> -> Pirate Veteran ...: Hit ..., health N/170` with N falling). It dies, a reward toast appears. |
| B | Elite | Walk east to the forest edge, same as A. | Same as A, plus a red-glint Heavy and occasional blocks. It dies. |
| C | Boss attacks | Walk north into the stone ring. | Intro (banner + roar, boss invulnerable ~3 s), then it walks to you, cleaves and slams with red ground markers; your health drops on hits. |
| D | Boss is damaged and dies | Fight it; dodge (Q) or step out of the red markers. | Every hit after the intro lowers its HP; phase banners at 66 % and 33 % HP; it dies; VICTORY banner. If you die it resets to full HP once nobody is in the arena: come back and try again. |
| E | Boss HP bar | During D, compare the bar's numbers with the Output lines. | The `health N/1400` in Output and the bar's `N / 1,400` match after every hit (the number counts down within ~0.35 s). It never shows a value the server did not send. |
| F | Locations | During Play, Explorer → Workspace → Enemies. | `Pirate Veteran` (west camp), `Elite Bosun` (east forest edge), `The Iron Captain` (north arena), plus the 5 training dummies in the ring. No other opponents; after each respawn still exactly one of each, at the same spot. |
| G | No tutorial | From spawn, do nothing but walk and fight. | No Wren, no dialogue, no quest tracker, no "talk to" prompt, nothing blocks movement or combat from the first second. |

If anything fails: copy the Output lines (the diagnostics above say which stage failed) and the `BootErrors` attribute of ReplicatedStorage (0 = clean boot).

## 3. Mobile (Studio device emulator + one real phone)
| ID | Check | Expected |
|---|---|---|
| 3.1 | iPhone SE / 14 / iPad emulation | Layout as in `docs/UI.md`: no Roblox thumbstick/jump visible, no overlaps, nothing under the notch, no `[UILayout]` warnings in Output (layout maths verified by `tests/UILayout.spec.luau`; this checks the real render). |
| 3.2 | Hold ATTACK | Chain continues. |
| 3.3 | Hold BLOCK, tap DODGE, LOCK, JUMP | Same behaviour as PC. LOCK turns gold while locked on. |
| 3.5 | Touch anywhere in the bottom-left zone and drag | Stick appears under the thumb (not offset — check on a notched phone), character moves camera-relative, camera does not rotate. Release: character stops, stick fades back home. |
| 3.6 | Push the stick to its rim | Sprint (FOV widens, rim turns bright gold); easing off slows to a run. |
| 3.7 | Drag the camera with the right thumb while moving | Camera turns; buttons still respond (multi-touch). |
| 3.8 | Slide a finger off BLOCK and lift | Block releases (no stuck button). |
| 3.9 | Skill buttons | 1–4 dim with "LOCKED" (the Tidecaller power has no unlock since the tutorial quest was removed). |
| 3.10 | Rotate the phone / resize the emulator / Studio window | Layout re-flows immediately, no overlaps. |
| 3.11 | Touch laptop: use keyboard, then touch, then keyboard | Controls swap each time; WASD works again after touching. |
| 3.12 | Gamepad | Action bar hints change to B / Y / D-pad. |
| 3.13 | Boss fight on a phone | Compact boss HUD in the top strip, readable, clear of every button; banner/reward panel never cover buttons; CONTINUE tappable. |
| 3.4 | Particle load | VFX quality "Low" auto-selected; dense fight stays ≥ 50 FPS on a mid-range phone (MicroProfiler). |

## 4. Multiplayer (Studio → Test → 2–3 players)
| ID | Check | Expected |
|---|---|---|
| 4.1 | Two players hit the same dummy | Both see each other's swings, hits and numbers. Health in sync. |
| 4.2 | PvP | Players cannot damage each other (`PvPEnabled = false`). |
| 4.3 | Attribution | (Step 10) contribution split visible in reward screen. |
| 4.4 | One player lags (Network sim 200 ms) | Own swings still feel instant; server still resolves hits; no double-hits. |

## 5. Persistence (published place, API access on)
| ID | Check | Expected |
|---|---|---|
| 5.1 | Gain EXP/coins (Step 10; or via command bar `PlayerDataService:AddExp`) → rejoin | Values restored. |
| 5.2 | Join a second server while still in the first | Second waits for lock; first save releases it; no data loss. |
| 5.3 | Shut down server (Studio stop) | BindToClose saves everyone. |
| 5.4 | Force load failure (temporarily rename the DataStore to an invalid name) | Player is kicked with an explanation; nothing is written. |
| 5.5 | Leave right as an autosave fires (set `AutosaveInterval` to 5 for the test), then join a different server at once | Loads within a few seconds; no 10-minute lock wait. |
| 5.6 | Write a corrupted profile with the command bar (e.g. `Level = "x"`, `Coins = -5`, `Quests = 3`), then join | Joins normally; output shows `repaired ... profile`; Level 1, Coins 0. |

## 6. Exploit checks (Studio command bar on client, test only)
| ID | Check | Expected |
|---|---|---|
| 6.1 | Fire `CombatRemote` 100×/frame | Requests dropped; one warning in output; server stable. |
| 6.2 | Fire unknown action / bad payload types / NaN direction | Ignored silently. |
| 6.3 | Set own WalkSpeed to 200 | Rubber-banded after 3 strikes. |
| 6.4 | Attack while server says stunned | Rejected; no damage. |
| 6.5 | Teleport own root 200 studs (client command bar), then stand still | Pulled back to the start point after the strikes. |
| 6.6 | While flagged (6.3/6.5), trigger an NPC or chest prompt | Nothing happens. |
| 6.7 | Respawn | Never flagged. |

## 7. Performance budget
Server heartbeat < 2 ms with 3 players + 10 enemies; client 60 FPS PC, ≥ 50 FPS mid-range phone in combat; remote traffic < 5 KB/s per player in combat. Measure with MicroProfiler and the Network stats panel — no numbers have been measured yet.

## Boss HUD (docs/BOSS_HUD.md)

| # | Test | Expected |
|---|---|---|
| H.1 | Enter the arena | HUD slides in: portrait (live render of the Iron Captain), LV 8, BOSS · ISLAND WARLORD, name types in, HP fills, phase 1 medallion, threat HIGH, Immune icon during the intro |
| H.2 | Hit the boss | Fill drops, amber chip drains after a beat, numbers count down; big hits flash and shake the bar |
| H.3 | Break its poise | Gold poise line empties; Staggered icon with a draining cooldown |
| H.4 | Cross 66 % / 33 % | Medallion rolls to 2 / 3 with burst, segment fills, gold sweep, portrait ring; threat SEVERE / EXTREME; Fury and Haste light up with +% badges |
| H.5 | Hover / tap an icon | Tooltip with name, state and description; clicking over icons still attacks |
| H.6 | Kill the boss | HP drains, portrait greys, DEFEATED stamp; HUD exits after the VICTORY banner |
| H.7 | Leave the arena / boss resets | HUD exits cleanly; re-entering shows it again |
| H.8 | Join mid-fight (2 players) | Correct phase, HP and threat without a phase animation |
| H.9 | PC 1280×720, 1920×1080, 800×600 window; phone emulator 667×375, 844×390; iPad | Full variant on PC/tablet, compact on phones; nothing overlaps; text legible |
