# Sword Combat Framework

Server-authoritative melee combat shared by players and NPCs, with client-side prediction for instant feel.

## Files
| File | Side | Role |
|---|---|---|
| `src/shared/Config/CombatConfig.luau` | shared | **Every number**: attacks, block, dodge, stun resistance, movement, network tolerances |
| `src/shared/Combat/AttackResolver.luau` | shared | Input + context → which attack (M1 chain, Heavy, Launcher, AirSlam, DashStrike, Counter). Client predicts with it; server decides with it. |
| `src/shared/Combat/DefenseResolver.luau` | shared | Attack + defender snapshot → Dodged / PerfectBlock / GuardBreak / Block / Hit; stun resistance and poise. Pure, unit-tested. |
| `src/shared/Combat/Physics.luau` | shared | Lunges, dodges, knockback (owner of the assembly applies it) |
| `src/server/Combat/CombatState.luau` | server | Per-combatant state + replicated attributes |
| `src/server/Combat/Hitbox.luau` | server | Box/radius queries, ground check |
| `src/server/Services/CombatService.luau` | server | Validation, timing, hit resolution, side effects, broadcasts |
| `src/client/Controllers/CombatController.luau` | client | Prediction, input buffer, presentation of server events |
| `src/client/Controllers/AnimationController.luau` + `Animation/ProceduralPoses.luau` | client | Uploaded animations or procedural fallback; hit-stop |
| `src/client/Controllers/VFXController.luau`, `AudioController.luau`, `CameraController.luau` | client | Sparks, slashes, numbers, trails, sound, shake, lock-on |

## Moves
| Move | Input | How it's chosen |
|---|---|---|
| M1_1 → M1_4 | LMB (hold to chain) | `ComboIndex` advances while the previous M1 was < `ComboResetTime` ago; M1_4 (finisher) ends the chain |
| Heavy | R | No live chain; 3.5 s cooldown; breaks guard |
| Launcher | R during a live chain (after hit 1–3) | Ends chain; launches target |
| AirSlam | Any attack while airborne (server raycast) | 1.2 s cooldown |
| DashStrike | LMB within 0.4 s of a dodge | 2 s cooldown; falls back to the chain if on cooldown |
| Counter | Any attack within 0.7 s of a perfect block | Can be used straight out of block |

## Lifecycle of one swing
```
client press ─► predict (resolver, pose, trail, sound, lunge, local busy lock) ─► CombatRemote "M1" {dir}
server       ─► rate limit ─► validate ─► CanAct? ── busy but ≤ ServerInputGrace left ─► queue, retry when free
                                          └─ ok ─► resolver ─► busy/cooldowns ─► VFX "Attack"(windup)
                                                   ─► after windup (cancelled if stunned): hitbox query
                                                   ─► per victim: NPC → resolve now
                                                                   player → resolve after min(ping, 0.15 s)
                                                   ─► DefenseResolver verdict ─► damage, guard, stun,
                                                      knockback/knockdown, attribution ─► VFX "Hit"/"Block"/…
all clients  ─► sparks, slash, damage number, hit-stop, hit reaction (front/back), shake, combo counter
```

## Rules (as implemented)
- **Damage** is computed only on the server: `attack.Damage × attacker.damageMultiplier × verdict.damageScale`, applied with `Humanoid:TakeDamage` (respects ForceFields), attributed per attacker for shared rewards.
- **Block** works only facing the attacker (`FrontAngleDot`). Chip 10 %, guard −(damage × 2.2), guard regenerates 22/s after 1 s.
- **Perfect block**: hit within 0.18 s of raising block → attacker stunned 1.1 s and its combo reset; defender gets a 0.7 s counter. Re-raising within 0.35 s of lowering gives no perfect window.
- **Guard break**: GuardBreak attacks or empty guard → 1.4 s stun, 50 % damage.
- **Dodge**: 0.28 s i-frames, 1.5 s cooldown, ground only.
- **Stun**: interrupts the victim's windup, drops their block, clears queued input, resets their combo. 7 hits in 2.4 s → 1.1 s stun immunity; knockdowns add 0.7 s get-up protection; `poise` gives hyper-armour.
- **Telegraphs**: `windupScale` slows a combatant's windups (sparring dummy 3.5×); clients are told the real windup.

## Network fairness
| Problem | Solution | Setting |
|---|---|---|
| Block/dodge pressed in time on screen but arriving late | Hits on players resolve after `min(ping, cap)`; defence that arrives in that window counts | `Network.MaxLatencyCompensation` (0.15) |
| Chained click arriving a few ms early | Queued (one slot) instead of rejected | `Network.ServerInputGrace` (0.12) |
| Client and server disagree | Server sends `Rejected`; client restarts its chain | — |
| Spam | 8 M1/s, 3 heavy/s, 3 dodge/s per player, 30 total | `AntiExploitService` |

## Extending
**New attack**: add an entry to `CombatConfig.Attacks` (copy one), add a rule in `AttackResolver.resolve`, add a pose in `ProceduralPoses.Poses` and a key in `AnimationConfig`, a slash style in `VFXController` (`SLASH_STYLES`), then a test in `tests/AttackResolver.spec.luau`.
**NPC using combat**: `CombatState.Register(model)` then call `CombatService:RequestAttack(state, "M1", direction)`, `:SetBlock`, `:RequestDodge` from its brain — see `EnemyService`.
**React to results**: `CombatService.HitResolved:Connect(function(attacker, victim, damage, result) … end)` and `CombatService.Killed`.
