# Balance & beatability

This document records the beatability update: why the game was too hard, what changed (every number, before → after), how it is checked, and what still needs playtesting. The design targets are win rates of **Veteran 85–95 %, Elite 65–80 %, Iron Captain 50–70 %** for a first-time player who follows the quest. They are targets, not measurements. Only Studio playtests can measure them (`docs/TEST_PLAN.md` §2e).

## 1. Diagnosis: why it was too hard

| # | Root cause | Effect |
|---|---|---|
| 1 | **Player barely scaled.** +6 max HP per level, no damage or defense growth. | Levelling did almost nothing. A level-3 player had 112 HP against a boss built for much more. |
| 2 | **No healing** except Roblox's default regen script (1 % / s, client-visible, outside our rules). | Every mistake was permanent for the whole fight. |
| 3 | **Boss numbers.** 2400 HP, hits of 14–26 with ×1.15 / ×1.3 phase multipliers, poise up to 150, recoveries of 0.15–0.8 s, pauses down to 0.8 s. | Anchorfall in phase III hit for 34, about 30 % of a level-3 player's health per impact, with 3 impacts. About 77 full combos to kill. Little time to punish. |
| 4 | **The camp was a gauntlet.** 7 enemies (5 Deckhands, a Duelist, a Bosun Brute) with 40–45 stud aggro, 2 attackers at a time. | A new player was surrounded. |
| 5 | **Aggro through walls.** Target search was a pure distance check. | Enemies noticed players behind tents, rocks and buildings. |
| 6 | **Duelist perfect-blocked 35 % of swings.** Each parry stuns the player for 1.1 s. | Attacking it felt like a coin flip. |
| 7 | **Short enemy recovery.** Enemy recovery was the player's own (0.22–0.45 s). | No clear punish window: blocking was the only safe option. |
| 8 | **Abilities, crits and a shop do not exist yet.** AbilityConfig has data, but the server does not run the skills. There is no crit system, and coins have nothing to buy. | These could not be "rebalanced". Faking them would break the rule against fake systems. See §6. |

## 2. The three opponents

The user chose **exactly three opponents**. The 7 camp pirates are replaced; the training dummies stay. Locations are unchanged, and the Iron Captain keeps its marker.

| | WEST: Pirate Veteran | EAST: Elite Bosun | NORTH: The Iron Captain |
|---|---|---|---|
| Marker | `IslandLayout.CampSpawns.Veteran` (camp centre + (6, −6)), faces +X | `IslandLayout.EliteSpawn` (52, −6), faces −X, just outside the forest's west edge | unchanged (arena north end) |
| Quest | step 3 | step 4 | step 7 |
| Expected player level (no grinding) | 1 | 2 | 3 |

A unit test checks that there is exactly one Veteran marker and exactly three rewarded opponents. `tests/IslandLayout.spec.luau` checks that neither enemy can aggro into the harbor, village, training ring or arena.

## 3. Every changed number (before → after)

### Player (`PlayerConfig`, `CombatConfig`)
| Stat | Before | After |
|---|---|---|
| Base HP | 100 | **150** |
| HP per level | +6 | **+15** |
| Outgoing damage per level | none | **+8 %** (`DamagePerLevel`) |
| Defense per level | none | **3 % less damage taken, cap 40 %** (`DefensePerLevel`, `MaxDefense`) |
| Energy regen | 8 / s | 10 / s |
| M1 chain damage | 6 / 6 / 7 / 12 (31) | **7 / 7 / 8 / 14 (36)** |
| Heavy | 15 | **18** |
| Counter (after a perfect block) | 14 | **20** |
| Launcher / Air Slam / Dash Strike | 9 / 10 / 9 | **10 / 12 / 11** |
| Dodge cooldown | 1.5 s | **1.1 s** |
| Dodge i-frames | 0.28 s | **0.35 s** |
| Perfect-block window | 0.18 s | **0.22 s** |
| Guard drain (× damage) | 2.2 | **1.6** |
| Out-of-combat regen | Roblox default script | **6 % max HP / s**, starting 5 s after the last hit dealt or taken (server) |
| In-combat regen | Roblox default script | **0.5 % max HP / s** |
| Heal on Veteran / Elite kill | none | **35 %** |
| Heal on perfect block | none | **4 %** |
| Heal on boss phase change | none | **20 %**, every participant |
| Heal on level up | keeps ratio | **full** |

Windups, recoveries, hitboxes, stun and the stun-resistance rules are unchanged. They already prevented infinite chains, and the existing tests cover them.

### Enemies (`EnemyConfig`)
| | Deckhand ×5 / Duelist / Brute (before) | **Veteran** | **Elite** |
|---|---|---|---|
| HP | 80 / 160 / 400 | **170** | **420** |
| Damage × | 0.7 / 0.9 / 1.3 | **0.8** | **1.0** |
| Windup × | 2.4 / 2.2 / 2.2 | **3.0** | **2.2** |
| Recovery × (new) | 1 | **3.0** | **2.0** |
| Pause between patterns | 1.4–2.2 / 0.9–1.6 / 1.6–2.4 s | **2.2–3.2 s** | **1.4–2.2 s** |
| Block / perfect block | 15 % / 20 + 35 % / 0 | **8 % / 0** | **15 % / 12 %** |
| Poise | – / – / 60 | **none** (always flinches) | **40**, 2 s stagger |
| Detect / leash | 40–45 / 70–80 | **26 / 50** + line of sight | **28 / 55** + line of sight |
| Attackers per player | 2 | **1** | **1** |
| Rewards (EXP / coins) | 35/12 · 70/25 · 150/60 | **150 / 50** | **450 / 150** |
| Respawn | 20 / 30 / 45 s | 30 s | 45 s |

### Iron Captain (`EnemyConfig.IronCaptain`, `BossConfig`)
| Stat | Before | After |
|---|---|---|
| HP | 2400 | **1400** |
| Cleave 1 / 2 / 3 damage | 14 / 14 / 22 | **10 / 10 / 16** |
| Slam / Charge / Anchorfall damage | 22 / 18 / 26 | **18 / 15 / 18** |
| Cleave windups | 0.55 / 0.5 / 0.75 | 0.6 / 0.55 / 0.8 |
| Recoveries (Cleave 1/2/3, Slam, Charge, Anchorfall) | 0.3 / 0.3 / 0.6, 0.7, 0.8, 0.15 | **0.45 / 0.45 / 1.1, 1.2, 1.4, 1.5** |
| Cleave hitbox | 13×11×12 (14×12×13), offset 7 (7.5) | **11×10×10 (12×11×11), offset 6 (6.5)** |
| Phase damage × | 1.0 / 1.15 / 1.3 | **1.0 / 1.1 / 1.2** |
| Phase windup × | 1.0 / 0.85 / 0.8 | 1.0 / 0.9 / 0.85 |
| Phase poise | 90 / 120 / 150 | **70 / 90 / 110** |
| Phase pause | 1.4–2.0 / 1.0–1.6 / 0.8–1.3 s | **1.8–2.6 / 1.4–2.0 / 1.1–1.6 s** |
| Phase patterns | I: Cleave, Slam, Charge · II: Cleave, DoubleSlam, ChargeSlam · III: + Anchorfall | II now also keeps **Slam**, so each phase only *adds* moves |
| Slam radius × by phase | 1.0 / 1.3 / 1.4 | 1.0 / 1.15 / 1.25 |
| DoubleSlam / ChargeSlam / Anchorfall cooldown | 7 / 8 / 15 s | 8 / 9 / 18 s |
| HUD level | 18 | 8 |

The boss's difficulty now comes from new patterns in each phase, shorter pauses and slightly faster windups. Stat multipliers rise only 10 % and 20 %. The fairness rules in `tests/Boss.spec.luau` still hold: area telegraphs last at least 0.5 s and melee windups at least 0.4 s in every phase.

### Quest (`QuestConfig.FirstVoyage`) — removed in Entry 11
The tutorial quest no longer exists. The route below is now simply the intended order of the three fights; `tests/Balance.spec.luau` computes the arrival levels from the opponents' own EXP rewards (Veteran at level 1, Elite at level 2, boss at level 3), unchanged by the removal.

History: before, there were 7 steps: Talk → Train → Defeat 5 Deckhands → Treasure → Arena → Boss → Talk. Now there are **8**: Talk → Train → **Defeat the Veteran (west)** → **Defeat the Elite (east)** → Treasure (in the forest behind the Elite) → Arena → Boss → Talk. Following the quest, the player arrives at the Veteran at level 1, the Elite at level 2 and the boss at level 3. `tests/Balance.spec.luau` computes these levels.

## 4. Code changes (server-authoritative; the client sends no damage or heal values)
| File | Change |
|---|---|
| `server/Combat/CombatState.luau` | New fields `recoveryScale` and `damageTakenMultiplier`, both default 1. |
| `server/Services/CombatService.luau` | `dealDamage` applies the victim's `damageTakenMultiplier`, so defense works for every damage source, chip included. Both busy-time calculations multiply recovery by the attacker's `recoveryScale`. |
| `server/Services/EnemyService.luau` | Applies `RecoveryScale` from config. |
| `server/AI/AIUtil.luau`, `server/AI/EnemyBrain.luau` | `AIUtil.hasLineOfSight` raycasts from eye height to eye height. It ignores non-collidable parts and other combatants. Idle enemies only acquire targets they can see. |
| `server/Services/CharacterService.luau` | Applies level damage and defense to the CombatState on spawn, data load and level up. Level up fully heals. Removes the default `Health` regen script. Health regen (in and out of combat) runs in the existing loop. `CharacterService:Heal(player, fraction)` is now the one heal path. Perfect blocks heal. |
| `server/Services/RewardService.luau` | New `heal` grant option. Veteran and Elite kills heal the paid players. |
| `server/Services/BossService.luau` | A phase change heals every participant. |
| `server/Map/IslandLayout.luau`, `server/Services/MapService.luau` | One Veteran marker at the camp, plus the Elite marker and the `EliteGround` quest waypoint at the forest edge. |
| Configs | `PlayerConfig`, `CombatConfig`, `EnemyConfig`, `BossConfig`, `QuestConfig`, `NPCConfig` (Wren's hint). |

Multiplayer is unchanged. Every scaling value lives on the per-character server state. PvP stays off. Rewards and heals go to each eligible player separately, with the existing 5 % contribution rule.

## 5. How it is checked

`scripts/verify.sh` runs StyLua, Selene, the Rojo build and the Luau unit tests. In this environment all checks pass (**186 tests**). New or changed tests:
- `tests/Balance.spec.luau` (new): follows the quest's EXP to get the arrival levels, then checks the following.
  - **Hits to die:** Veteran ≥ 20 slashes, Elite 12–30, boss ≥ 7 of its biggest phase-III hits.
  - **Combos to kill:** Veteran ≤ 6, Elite ≤ 14, boss ≤ 40, increasing from fight to fight.
  - **Rewards** increase with difficulty.
  - **Level scaling** is capped and never makes the player invincible.
  - **Phases** stay within the multiplier limits and only add patterns.
  - **Punish windows:** every enemy and boss pattern ends with a window long enough to punish, and the player is never still stunned or knocked down when the next attack starts.

  Current model output:

  ```
  level on arrival: Veteran 1, Elite 2, Iron Captain 3
  Veteran @Lv1: player dies after 27 slashes or 11 heavies;  4.7 full combos to defeat
  Elite   @Lv2: player dies after 25 slashes or 10 heavies; 10.8 full combos to defeat
  Boss    @Lv3: dies after 9 of its biggest phase-3 hits, 20 phase-1 cleaves; 33.5 full combos
  ```

- `tests/EnemyConfig.spec.luau`: checks there are exactly three opponents and that they run easy → medium → hard. Every melee enemy must have recovery × ≥ 1.5, perfect-block chance ≤ 20 % and detect range ≤ 30.
- `tests/IslandLayout.spec.luau`: one Veteran in the camp; the Elite stands just outside the forest edge, clear of trees, and cannot aggro into safe zones or the arena.
- `tests/Quest.spec.luau`, `tests/Config.spec.luau`: the 8-step flow; kills out of order do not count.

**Not verified here (needs Roblox Studio):**
- the real win rates;
- how the fights feel;
- raycast line of sight against the real map parts;
- removal of the default `Health` script;
- HUD heal feedback.

Follow `docs/TEST_PLAN.md` §2e (B.1–B.14), then 3.1–3.6 and 4.4–4.10.

## 6. Not done, by design (would need new systems)
- **Skills and abilities.** Tidecaller numbers exist in `AbilityConfig`, but the server does not execute them, so there is nothing to tune yet.
- **Critical hits.** There is no crit system. Adding a random crit would be a new mechanic, not a rebalance.
- **Coins.** They have no use yet (no shop). The coin rewards scale with difficulty, so a shop can use them later.
- **Old saves.** A profile saved mid-quest keeps its stage number. A player who had reached the old "find the treasure" step (4) is now on "defeat the Elite". The progress log says no live saves exist yet.

## 7. Tuning cheatsheet
| Want | Change |
|---|---|
| Veteran / Elite easier or harder | `RecoveryScale`, `AI.PatternPause`, `DamageMultiplier` in `EnemyConfig` |
| Boss easier overall | `IronCaptain.Rig.MaxHealth`, `BossConfig.Phases[n].PatternPause` |
| Boss phase harder without stat inflation | add a pattern to `BossConfig.Phases[n].Patterns` |
| Levelling matters more or less | `PlayerConfig.DamagePerLevel`, `DefensePerLevel`, `HealthPerLevel` |
| More forgiving defence | `CombatConfig.Block.PerfectWindow`, `Dodge.IFrames` |
| More / less sustain | `PlayerConfig.Healing` |

After any change, run `scripts/verify.sh`. `tests/Balance.spec.luau` fails if a change breaks a design target.
