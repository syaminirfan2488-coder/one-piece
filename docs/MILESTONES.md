# E. Development Milestones

Status legend: ✅ done (code complete, statically verified) · 🟡 partial · ⬜ not started.
"Done" here means implemented and passing all checks available in this environment. **None of it has been run in Roblox Studio yet** — see `PROGRESS.md`.

| # | Milestone | Deliverable | Exit criteria | Status |
|---|---|---|---|---|
| 1 | Inspect environment | Tooling report | Know what can/can't be verified | ✅ |
| S1 | Stage 1 foundation | Structure audit, hardened bootstraps, GameConfig/AbilityConfig/QuestConfig, R15 player check, verify script, DEVELOPMENT.md | `scripts/verify.sh` passes | ✅ |
| S2 | Stage 2 combat framework | DefenseResolver (pure, tested), favour-the-defender latency handling, server input grace queue, NPC telegraph scaling, directional hit reactions, COMBAT.md, SETUP.md | `scripts/verify.sh` passes (54 tests) | ✅ code / ⬜ Studio |
| S3 | Stage 3 enemies + boss | EnemyConfig/BossConfig, AttackRegistry, EnemyService refactor + brains, BossService, RewardService, telegraphs, boss UI, camp + arena, ENEMIES_AND_BOSS.md | `scripts/verify.sh` passes (81 tests) | ✅ code / ⬜ Studio |
| S4 | Stage 4 island + quest | Data-driven Saltmere Isle (harbor, village, forest, camp, treasure, arena), NPCService, QuestService + QuestLogic, 7-step quest, tracker/waypoint/dialogue UI, mobile budgets, ISLAND_AND_QUEST.md | `scripts/verify.sh` passes (97 tests) | ✅ code / ⬜ Studio |
| S5 | Stage 5 responsive UI | UILayout (pure, tested at 34 size/platform combos), UIConfig, TouchController (virtual joystick, button cluster, auto-sprint), UIController on layout rects, gamepad key hints, landscape lock, UI.md, layout preview tool | `scripts/verify.sh` passes (140 tests) | ✅ code / ⬜ Studio + device |
| S6 | Stage 6 audit | Full audit (AUDIT.md); 8 bugs fixed: save re-lock race, profile sanitizing, teleport laundering, flagged interactions, exemption for early joiners, buried template spawn, floating Anchorfall circles, phase bar without streamed boss | `scripts/verify.sh` passes (151 tests) | ✅ code / ⬜ Studio + device |
| 2 | Architecture | Rojo project, folders, remotes, bootstraps, configs, utilities, persistence, anti-exploit | Rojo builds, lint clean, unit tests green | ✅ |
| 3 | Movement & camera | Walk/run/sprint, dodge, landing, lock-on, shake, FOV | Feels responsive on PC and touch | ✅ code / ⬜ Studio |
| 4 | Basic combat | 4-hit chain, heavy, launcher, air, dash, counter, server hits | Dummy takes correct damage in Studio | ✅ code / ⬜ Studio |
| 5 | Animation + hit detection | Animation config + procedural fallback, hitboxes, hit-stop | Swings line up with hits | 🟡 procedural only; real anims need upload |
| 5b | Elemental power | Tidecaller Z/X/C/V with server validation | All 4 usable, ultimate ≤1.6 s lockout | ⬜ |
| 6 | Defence | Block, perfect block, guard break, dodge i-frames, counter, stun resistance | Sparring dummy can be perfect-blocked and countered | ✅ code / ⬜ Studio |
| 7 | Enemies & AI | Deckhand, Duelist, Bosun Brute (patrol, aggro, patterns, death, rewards) | Enemies fight back and are beatable | ✅ code / ⬜ Studio |
| 8 | Iron Captain | 3 phases, telegraphs, stagger, intro/defeat, reward screen | Beatable solo at Lv 5, fair | ✅ code / ⬜ Studio (balance unverified) |
| 9 | Saltmere Isle | Harbor, village, forest, camp, training area, arena, NPC, shop, treasure | 60 FPS mid-tier phone | 🟡 all zones + NPC + treasure built; shop not built; FPS unmeasured |
| 10 | Quest & rewards | 7-step quest, dialogue, markers, server rewards | Completes start→finish, rewards once | ✅ code / ⬜ Studio |
| 11 | UI | PC + mobile HUD, boss bar, quest tracker, dialogue | No overlap at 16:9, 19.5:9, 4:3 | ✅ code / ⬜ device check |
| 12 | Persistence & MP | Save/load, multi-player validation, contribution rewards | 2-client test passes | 🟡 persistence done; MP not tested |
| 13 | Polish | Real anims, licensed SFX, VFX meshes, camera tuning | Playtest feedback addressed | ⬜ |
| 14 | QA | Full TEST_PLAN pass, profiling, bug fixes | No critical bugs | ⬜ |

**Next task:** Studio + phone playtest of Stages 2–4 (TEST_PLAN §2–§2d, §3), fix what it finds, then Step 5b (Tidecaller skills).
