# Enemy AI Framework and The Iron Captain (Stage 3)

Everything here goes through the Stage 2 combat framework. Enemies and the boss
register with `CombatState` and attack through `CombatService` exactly like
players do. That means every rule applies to them:
- blocking, perfect block and counter, guard break,
- dodge i-frames,
- stun resistance and the latency fairness rules.

No combat system is duplicated.

## Files

| File | Role |
|---|---|
| `src/shared/Config/EnemyConfig.luau` | All archetypes as data: rig, weapon, health, windup scale, poise, rewards, AI tuning |
| `src/shared/Config/BossConfig.luau` | Iron Captain: attacks, telegraph shapes, patterns, 3 phases, arena, rewards |
| `src/shared/Combat/AttackRegistry.luau` | One lookup for player and boss attacks (duplicate ids are a load error). `AttackResolver.get` delegates here |
| `src/server/Services/EnemyService.luau` | Spawning, brain registry, one tick loop, stagger on poise break, death, corpse, respawn |
| `src/server/AI/AIUtil.luau` | Targeting, movement, engagement limiter (max attackers per player) |
| `src/server/AI/EnemyBrain.luau` | "Melee" state machine for pirates |
| `src/server/AI/DummyBrains.luau` | Training dummies (moved from Stage 2, same behaviour) |
| `src/server/AI/BossLogic.luau` | Pure: phase for health, weighted pattern choice (unit-tested) |
| `src/server/Combat/Telegraph.luau` | Ground markers for shaped attacks |
| `src/server/Services/BossService.luau` | Encounter state machine, boss brain, patterns, participants, reset, defeat |
| `src/server/Services/RewardService.luau` | The only code that pays for kills; validation listed below |
| `src/server/Utilities/RewardCalculator.luau` | Pure eligibility and totals (unit-tested) |
| `src/client/Controllers/EncounterController.luau` | Telegraph fill animation, boss intro, phase and defeat presentation, rewards |

What changed in existing files:
- **CombatService** gained the `PoiseBroken` and `AttackStarted` signals, and the NPC-only `RequestNamedAttack`, `ExecuteShapedAttack` and `CancelAttack`. It also ignores hits on invulnerable combatants and replicates poise.
- **CombatState** gained `maxPoise`, `invulnerable`, `SetPoise` and `SetInvulnerable`.
- **DefenseResolver.resolveStun** now reports `poiseBroken`.
- **WeaponBuilder** scales weapons to scaled rigs.
- **UIController** adds the boss bar (phase ticks, poise bar, phase label and title), `Banner` and the reward panel.
- **CameraController** adds `Focus`, which turns the view without taking control.
- **VFXController** adds `Glint` and `Shockwave`.
- **MapService** adds the pirate camp (west) and the boss arena (north).

## Telegraph language (what the player learns)

| Signal | Meaning |
|---|---|
| **Gold glint** on an enemy's blade | A swing is coming. You can block it, perfect-block it or dodge it. |
| **Red glint** | A guard-breaking attack is coming. Dodge it, or perfect-block it (a perfect block still beats guard break). |
| **Red ground marker** with a fill growing inward-out | An area attack. When the fill reaches the edge, it hits. Get out, or dodge through it with i-frames. |
| **Gold ring + "STAGGER"** | Poise broke. The enemy is helpless for `StaggerTime`. |
| **"IMMUNE"** | The boss is in its intro or a phase change. Hits are ignored. |

Every enemy windup is slowed with `WindupScale` so it lasts at least `EnemyConfig.GlintThreshold` (0.25 s). Tests enforce this.

## Enemies

The island has **exactly three opponents** (plus the training dummies). Full numbers and the reasoning are in `docs/BALANCE.md`.

| | Pirate Veteran | Elite Bosun | The Iron Captain |
|---|---|---|---|
| Where | WEST: pirate camp | EAST: west edge of the forest | NORTH: boss arena |
| Difficulty | easy (first fight) | medium | hard (3 phases) |
| HP | 170 (scale 1.1) | 420 (scale 1.3) | 1400 (scale 1.9) |
| Damage × | 0.8 | 1.0 | 1.0 / 1.1 / 1.2 by phase |
| Windup × / Recovery × | 3.0 / 3.0 | 2.2 / 2.0 | per attack (see below) |
| Patterns | M1, M1×2, M1×3, Heavy; pause 2.2–3.2 s | M1×3, M1→Heavy, Heavy, M1×2; pause 1.4–2.2 s | see the phase table |
| Defence | blocks 8 % of swings | Poise 40 (then 2 s stagger), blocks 15 %, perfect-blocks 12 %, back-steps after 3 hits | Poise 70 / 90 / 110 |
| Detect / leash | 26 / 50 studs, needs line of sight | 28 / 55 studs, needs line of sight | arena participants only |
| Rewards | 150 EXP, 50 coins, heals the killer 35 % | 450 EXP, 150 coins, heals the killer 35 % | 600 EXP, 400 coins (+300/200 first clear) |

**Melee brain** (`server/AI/EnemyBrain.luau`, decisions in the pure, unit-tested `server/AI/MeleeLogic.luau`):

```
Idle ──visible player within DetectRange & leash──▶ Engage
Engage, each tick:  Chase (out of AttackRange) → Attack (one pattern input)
                    → Recover (busy: punish window) → Reassess (pattern pause)
                    → Attack ...   plus Wait / Dodge / Blocking / Stunned
Engage ──target dead, past leash, or hidden AND out of range for 4 s──▶ Return
Return ──home──▶ Idle (full heal, damage attribution cleared)
```
Hitting an enemy always makes it target you (if it has no living target), even without line of sight. The live action is in the model's `AIState` attribute. Debug logging: `EnemyConfig.Debug.LogAI`, `CombatConfig.Debug.LogHits`.

**Original melee brain states (still accurate):**
- **Idle:** stands still, or patrols around home.
- **Engage:** chases, then runs patterns with pauses between them.
- **Wait:** at most `MaxAttackers` enemies attack one player (1 for both opponents). The rest circle at range until a slot frees.
- **Line of sight:** an idle enemy only notices a player it can see (`AIUtil.hasLineOfSight`: a raycast from eye height that ignores non-collidable parts and other combatants). It never aggros through walls, tents or rocks.
- **Recovery:** `RecoveryScale` multiplies the recovery after each enemy attack, so every pattern ends with a punish window.
- **Return:** if the target leaves `LeashRange`, the enemy walks home. There it heals fully and forgets all damage attribution, so a leash can't be used to farm rewards.

Stunned enemies stop moving. Every action is a `CombatService` request, so an enemy hit during its windup is interrupted, exactly like a player.

**Add an enemy:**
1. Add an entry to `EnemyConfig.Archetypes` with `Brain = "Melee"`.
2. Place markers with `marker("<Name>", position, folder, yaw)` in MapService, or tag any part `SpawnMarker:<Name>` in a hand-built map.

**New behaviour:** call `EnemyService:RegisterBrain(name, { Tick, OnSpawn?, OnThreat?, OnDamaged?, OnDespawn? })`.

## The Iron Captain

Scale 1.9, 1400 HP, IronCleaver.
- Spawns at the north end of the arena.
- Invulnerable while dormant and during its intro and phase changes.

| Phase | Health | Windup × | Damage × | Poise | Pause | Patterns |
|---|---|---|---|---|---|---|
| I | > 66 % | 1.0 | 1.0 | 70 | 1.8–2.6 s | Cleave Combo (3 swings, last knocks down) · Slam (circle r14) · Charge (lane 8 wide) |
| II | 66–33 % | 0.9 | 1.1 | 90 | 1.4–2.0 s | Cleave Combo · Slam · Double Slam (second ring ×1.35) · Charge → Slam |
| III | < 33 % | 0.85 | 1.2 | 110 | 1.1–1.6 s | Cleave Combo · Double Slam · Charge → Slam · **Anchorfall**: 3 impacts at each player's position, 0.45 s apart (18 s cooldown) |

Damage: Cleave 10 / 10 / 16, Slam 18, Charge 15, Anchorfall 18. Recovery after them: 0.45 / 0.45 / 1.1, 1.2, 1.4, 1.5 (+0.4) s, so every combo ender and special leaves time for a full player combo. Later phases get harder through new patterns and shorter pauses, not big multipliers. Each phase change heals every participant 20 %.

- **Pattern choice.** Patterns are picked by weight among those whose distance band fits the target and whose cooldown is ready (`BossLogic.choosePattern`). Pauses between patterns shrink each phase.
- **Stagger.** When poise breaks, the boss is staggered for 2.5 s. The current pattern is cancelled and its markers vanish.
- **Phase change.** Health crossing a threshold starts the change:
  - The current pattern is cancelled.
  - The boss becomes invulnerable and roars, with a harmless gold shockwave.
  - A banner appears and the camera eases toward the boss. Players keep full control.
  - The new parameters apply.
  - The change lasts 2 s for phase II and 3 s for phase III.
- **Defeat.** The boss falls and a VICTORY banner appears with a camera focus. After 3.2 s the reward panel opens. The corpse stays 6 s and the boss respawns after 60 s.
- **Reset.** If no living participant stays inside the arena for 6 s, the boss despawns and a fresh one spawns. Players who leave the arena (radius + 6) or die get `BossEnd` and their boss bar hides.

**Fairness rules (checked by `tests/Boss.spec.luau`):**
- Every area telegraph lasts at least 0.5 s in every phase. The fastest is Phase III Slam at 0.8 s.
- Every melee windup lasts at least 0.4 s.
- Every guard-breaking boss attack has a ground marker.
- The intro and phase changes never lock player controls.

## Reward validation (server only)

`RewardService` is the only code that pays for kills, and no client remote reaches it.

1. **Once per enemy instance.** A weak-keyed ledger records each paid enemy.
2. **Contribution threshold.** Players are paid only if they dealt at least `MinContributionShare` (5 %) of all player damage. Attribution comes from `CombatService`. Every eligible player gets the full reward.
3. **Presence.** Players must still be in the server with loaded data.
4. **Leash resets.** Leash returns and boss resets clear attribution.
5. **Boss participation.** Boss rewards also require that the player was an arena participant during this spawn. The first boss clear adds `FirstClearBonus` once, keyed on `Stats.BossesDefeated == 0`.
6. **Saving.** Stats (`EnemiesDefeated`, `BossesDefeated`), EXP and coins are saved through `PlayerDataService`.
7. **Quest hook.** `RewardService.EnemyDefeated(player, archetype)` fires for the quest system (Step 10).

## Tuning

| Want | Change |
|---|---|
| Easier boss | `BossConfig.Phases[n].WindupScale` up, `Poise` down, `PatternPause` up |
| Bigger/smaller slam | `BossConfig.Shapes.SlamRadius`, `Phases[n].SlamRadiusScale` |
| Boss HP | `EnemyConfig.Archetypes.IronCaptain.Rig.MaxHealth` |
| Fewer enemies at once | `AI.MaxAttackers` |
| Enemies parry less | `AI.ReactiveBlockChance` |

## Known limits

- **No pathfinding.** Brains walk in straight lines (`Humanoid:MoveTo`). The island is open terrain, but enemies can snag on tents and pillars. Add `PathfindingService` if playtests show it.
- **Charge timing.** The Charge damages the whole marked lane at the moment the marker completes, as the boss starts to dash, not as its body passes. That is readable, but the hit lands slightly before the body reaches far targets.
- **No real animations.** Boss poses are procedural (Roar, Heavy and so on). Real animations need uploading (see ASSETS.md).
- **Not yet in the boss fight:** the GDD's arena-flooding and armour-crack set pieces, and the contribution % on the reward screen.
