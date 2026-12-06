# F. Prototype Testing Plan

Two kinds of verification, kept strictly separate:

| Kind | Where | Who/what | Status |
|---|---|---|---|
| **Static & unit** | Any machine | StyLua (Luau parse + format), Selene (lint), `rojo build`, Luau unit tests on the real Luau VM | ✅ automated, passing |
| **Runtime / gameplay** | Roblox Studio + devices | A human playtester following §2–§5 | ⬜ **not yet executed** |

## 1. Automated checks (run before every commit)

```bash
scripts/verify.sh   # stylua --check, selene, rojo build, Luau unit tests
```
Current unit coverage (54 tests) also includes `DefenseResolver`: every verdict branch, late dodge/block inside the latency allowance, spam-protected block, back hits, guard depletion pace, stun-resistance chain/window/immunity, poise absorb/break/refill, and that a full 4-hit chain is never cut by stun resistance. Earlier coverage (35 tests): `AttackResolver` (chain, reset window, launcher, heavy cooldown, air slam, dash strike fallback, counter priority, config completeness), `RateLimiter` (burst, refill, cap, key isolation), and shared config sanity (version format, feature flags, EXP curve, health scaling, save template, lock vs autosave timing, ability slots/bindings/fields/energy/ultimate lockout, quest stage flow and data, rewards, dodge i-frames vs cooldown).

## 2. Studio smoke test — single player (Steps 2–6)
Setup: `rojo serve`, connect the Rojo plugin, **Play** (F5). Turn on `CombatConfig.Debug.ShowHitboxes` for 2.6–2.8.

| ID | Steps | Expected |
|---|---|---|
| 2.0 | Game Settings → Avatar → R6, press Play | Warning in output + on-screen "needs R15" message; nothing hangs. Set back to R15. |
| 2.1 | Press Play | Output shows `[Bootstrap] Project Grand Line v0.2.0 server ready in …s` (and per-service Init timings in Studio), then `[Bootstrap] client ready`. No errors. Island, pier, training ring, 5 dummies appear. In Studio without API access: a clear "NOTHING WILL BE SAVED" warning. |
| 2.2 | Spawn | You stand on the pier holding a cutlass. HUD: player panel, action bar, quest tracker. |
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
| 3.1 | Walk towards the camp | Deckhands patrol near home; within ~40 studs they run at you. Every enemy swing shows a gold glint first. |
| 3.2 | Stand among 4+ Deckhands | At most 2 attack at once; others circle at range (Properties → attribute `AIState` = Wait). |
| 3.3 | Run ~80 studs from the camp | Enemies give up, walk home, heal to full. |
| 3.4 | Kill a Deckhand | Toast `Deckhand defeated +35 EXP +12 Coins`; Coins in leaderstats rise; it respawns after 20 s. |
| 3.5 | Swing at the Duelist repeatedly | Sometimes "PERFECT" on you (it parried) — you are stunned; it back-steps after 2 clean hits. |
| 3.6 | Fight the Bosun Brute | Light hits don't flinch it; after ~60 damage: gold ring, "STAGGER", it stands helpless ~1.8 s. Its Heavy shows a **red** glint (guard break). |
| 3.7 | Enter the arena | Boss bar + "THE IRON CAPTAIN" banner, roar, camera eases toward him; you can still move. Hits during intro show "IMMUNE". |
| 3.8 | Phase I | Cleave combo (3 swings, glints), Slam (red circle filling in ~1 s), Charge (red lane). Dodging out/through avoids damage; perfect block works on cleaves. |
| 3.9 | Break poise | Poise bar (thin gold under health) empties → stagger 2.5 s, markers on the ground vanish. |
| 3.10 | Bring him below 66 % / 33 % | Phase banner, roar, brief IMMUNE; phase label updates; Phase III adds Anchorfall (3 circles at your position in sequence). |
| 3.11 | Leave the arena mid-fight | "You left the arena", bar hides; after 6 s alone the boss resets (full health). |
| 3.12 | Die to the boss | Bar hides; boss resets 6 s later if nobody else is inside. |
| 3.13 | Defeat him | VICTORY banner + camera focus, then reward panel (+600 EXP +400 Coins, plus first-clear bonus once). Second kill: no bonus. Respawns after 60 s. |
| 3.14 | 2 players: one deals a single hit, the other the rest | Only the player above 5 % of damage is paid. |
| 3.15 | Performance | Server Script Activity: EnemyService + BossService well under 3 % with all enemies active. |

### 2d. Stage 4 — island and quest
| ID | Steps | Expected |
|---|---|---|
| 4.1 | Play | Output: `[MapService] Saltmere Isle built: N parts, M lights` with N ≤ 700, M ≤ 16. No yellow budget warning. |
| 4.2 | Look around from the pier | Wrecked ship beside the pier, Wren in front of a hut, harbor sign, dirt path inland; waypoint diamond over Wren with distance. |
| 4.3 | Walk each path | Village (6 houses, well, stalls), ring, camp (west), forest (east), arena (north). No floating/buried props, roofs are pitched (not V-shaped), doors face the plaza. |
| 4.4 | Talk to Wren (E / tap) | 4 lines of dialogue; tapping finishes/advances; tracker → "2/7 Finish a full 4-hit combo..."; waypoint moves to the ring. Talking again: an ambient line. |
| 4.5 | 4-hit combo on a Training Dummy | Toast, +60 EXP, step 3/7, waypoint at the camp. Combos on the Guard Dummy do not count. |
| 4.6 | Kill Deckhands | Tracker counts (1/5)...(5/5); Duelist/Brute kills don't count; at 5 the toast hints at the forest. |
| 4.7 | Search the chest | Before step 4: "rusted lock" message, nothing granted. On step 4: TREASURE FOUND banner, +120 EXP +150 Coins, step 5/7. Searching again: lock message, no second reward. |
| 4.8 | Walk into the arena | Step 6/7 immediately (and the boss intro starts). |
| 4.9 | Defeat the boss | Step 7/7, waypoint back to Wren. |
| 4.10 | Talk to Wren | Dialogue, QUEST COMPLETE banner, reward panel with +600 EXP +500 Coins and "POWER AWAKENED: TIDECALLER". Pressing Z afterwards: "Tidecaller awakened..." |
| 4.11 | Rejoin (published place) mid-quest | Tracker resumes at the same step and count. |
| 4.12 | Phone / device emulator | Dialogue box, tracker and boss bar never overlap the thumbstick or buttons; Talk/Search prompts are tappable; waypoint readable. |
| 4.13 | Performance (phone) | MicroProfiler / Shift+F5: ≥ 30 FPS on a low-end phone, 60 on mid-tier around the village and forest. |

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
| 3.9 | Skills before/after the quest | 1–4 dim with "LOCKED" before; normal after Tidecaller is earned. |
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
| 6.5 | Teleport own root 200 studs (client command bar), then stand still | Pulled back to the start point after the strikes; no quest progress at the destination. |
| 6.6 | While flagged (6.3/6.5), trigger an NPC or chest prompt | Nothing happens. |
| 6.7 | Respawn / quest teleports | Never flagged. |

## 7. Performance budget
Server heartbeat < 2 ms with 3 players + 10 enemies; client 60 FPS PC, ≥ 50 FPS mid-range phone in combat; remote traffic < 5 KB/s per player in combat. Measure with MicroProfiler and the Network stats panel — no numbers have been measured yet.

## Boss HUD (docs/BOSS_HUD.md)

| # | Test | Expected |
|---|---|---|
| H.1 | Enter the arena | HUD slides in: portrait (live render of the Iron Captain), LV 18, BOSS · ISLAND WARLORD, name types in, HP fills, phase 1 medallion, threat HIGH, Immune icon during the intro |
| H.2 | Hit the boss | Fill drops, amber chip drains after a beat, numbers count down; big hits flash and shake the bar |
| H.3 | Break its poise | Gold poise line empties; Staggered icon with a draining cooldown |
| H.4 | Cross 66 % / 33 % | Medallion rolls to 2 / 3 with burst, segment fills, gold sweep, portrait ring; threat SEVERE / EXTREME; Fury and Haste light up with +% badges |
| H.5 | Hover / tap an icon | Tooltip with name, state and description; clicking over icons still attacks |
| H.6 | Kill the boss | HP drains, portrait greys, DEFEATED stamp; HUD exits after the VICTORY banner |
| H.7 | Leave the arena / boss resets | HUD exits cleanly; re-entering shows it again |
| H.8 | Join mid-fight (2 players) | Correct phase, HP and threat without a phase animation |
| H.9 | PC 1280×720, 1920×1080, 800×600 window; phone emulator 667×375, 844×390; iPad | Full variant on PC/tablet, compact on phones; nothing overlaps; text legible |
