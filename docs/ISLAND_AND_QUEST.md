# Saltmere Isle and *The First Voyage* (Stage 4)

## Map

```
                    N (-Z)
              The Iron Captain's Arena
                  (0,-80)  r34
   [hill]            |  path                [hill]
                     |
Pirate Camp ---- Training Ring ----- Whispering Forest
(-95,-5)           (0,40)               (85,-15)  * hidden chest (100,-32)
                     |   \
                     |    Saltmere Village (55,75): 6 houses, well, 2 stalls
   [rock hill]       |   /
               Harbor (0,125): Wren, hut, lanterns
                     |
                pier + spawn + wrecked ship  -> sea
                    S (+Z)
```

| Zone | What is there |
|---|---|
| **Harbor** | Spawn on the pier, the wrecked ship you "arrived" on, crates, Harbor Master Wren and his hut, lanterns, sign |
| **Village** | 6 houses around a cobbled plaza, a well and 2 market stalls, plus 4 lanterns |
| **Training ring** | Unchanged from Stage 2: training, guard and sparring dummies, and torches |
| **Pirate camp** | Palisade, tents and a campfire. One Pirate Veteran (the easy first opponent) |
| **Whispering Forest** | 34 trees on leafy ground with boulders. One Elite Bosun guards its west edge (`IslandLayout.EliteSpawn`). The treasure chest is tucked between the rocks |
| **Boss arena** | Unchanged from Stage 3. Pillar ring with the entrance facing south |

Dirt paths (terrain) link every zone, and signposts mark each one.

**Files.**
- `src/server/Map/IslandLayout.luau` holds the whole island as data.
- `src/server/Services/MapService.luau` builds the island from that data.

To move something, edit the layout and run `scripts/verify.sh`. The layout tests catch overlaps, props on paths, props off the plateau, aggro leaks and budget overruns.

### Mobile optimisation

| Measure | Detail |
|---|---|
| Terrain for bulk | Ground, paths, plaza, forest floor, rocks and hills are Terrain voxels, so they cost no parts |
| Part budget | 700 parts allowed. The test estimates about 275, and MapService prints the real count at startup and warns if it goes over |
| Light budget | 16 allowed and 13 used. Every light has `Shadows = false` |
| Decoration | Leaves, fronds, signs, lanterns, doors and awnings have collision, queries and touch off. Small pieces cast no shadow |
| No meshes or unions | Only simple blocks, wedges, cylinders and balls |
| Anchored NPCs | Wren costs no physics |
| Streaming | `StreamingTargetRadius` is 360 (the whole island but not the far ocean) and `StreamingMinRadius` is 128 |
| Cheap waypoint | One BillboardGui, refreshed 5 times a second |
| Cheap treasure glimmer | A single 3-particle-per-second emitter on the chest |

## Quest: *The First Voyage* (8 steps)

| # | Kind | Objective | How it completes (server) | Reward |
|---|---|---|---|---|
| 1 | Talk | Talk to Harbor Master Wren | Use the prompt (E / gamepad X / tap). The server re-checks distance and applies a 1 s cooldown | Intro dialogue |
| 2 | Train | Finish a full 4-hit combo on a Training Dummy | `HitResolved` reports a "Hit" with `M1_4` on a `TrainingDummy` | 60 EXP |
| 3 | Defeat | Defeat the Pirate Veteran (west camp) | `RewardService.EnemyDefeated`, which means you dealt at least 5 % of the damage | (enemy rewards: 150 EXP, 50 coins) |
| 4 | Defeat | Defeat the Elite Bosun (east forest edge) | Same | (enemy rewards: 450 EXP, 150 coins) |
| 5 | Discover | Find the hidden treasure | Use the "Search" prompt on the chest (0.6 s hold). The server re-checks distance | 120 EXP, 150 coins |
| 6 | Enter | Enter the Iron Captain's arena | A server zone check every 0.5 s | — |
| 7 | DefeatBoss | Defeat the Iron Captain | The boss reward was granted to you, so you were a participant with at least a 5 % share | (boss rewards) |
| 8 | Talk | Return to Wren | His prompt | 600 EXP, 500 coins, **Tidecaller unlocked** |

**How rewards are paid exactly once.**
- The stage advances inside one `PlayerDataService:Update` mutation.
- Rewards are paid only when that mutation reports a real advance.
- Events for any stage other than the current one are ignored, and finished quests ignore everything.
- Saved quest data is repaired on load if it is malformed (`QuestLogic.sanitize`).
- Sword hits never write data unless they match the current stage, because a read-only pre-check runs first.

**Client.**
- **Quest tracker** (top-right): the quest name, step n/7 and the objective with progress (for example "(2/5)").
- **Waypoint:** a gold diamond with the distance, shown through walls and hidden within 14 studs.
- **Dialogue box:** top-centre, clear of the touch controls. A tap finishes the line, the next tap advances, and lines auto-advance.
- **Treasure banner** when the chest is found.
- **Quest complete:** a banner, then the reward panel with a "POWER AWAKENED" line.

**Integration with earlier stages.**
- **Combat (Stage 2):** step 2.
- **Enemy rewards and contribution (Stage 3):** step 3.
- **Boss participation and share (Stage 3):** step 6.
- **Saving (Stage 1):** progress, rewards and the power unlock all go through `PlayerDataService`.

After the quest, the skill keys say "Tidecaller awakened" instead of "not yet awakened". The skills themselves are Step 5b.

## Add a quest

1. Add the quest to `QuestConfig.Quests`, using any of the six stage kinds.
2. Add any new map points to `IslandLayout.QuestPoints`, and NPCs to `NPCConfig` plus `IslandLayout.Npcs`.
3. Run the tests. `Quest.spec` checks that every NPC, enemy, attack and waypoint the quest names actually exists.
