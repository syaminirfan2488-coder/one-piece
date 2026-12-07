# A. Production Game Design Document

**Project:** PROJECT GRAND LINE — Chapter 1: *The First Voyage*
**Genre:** Third-person anime pirate action RPG · **Engine:** Roblox (Luau) · **Platforms:** PC, mobile, gamepad
**Prototype scope:** one island, one complete gameplay loop, combat first.

> **Naming & IP note.** "Grand Line" is a well-known place name from an existing anime franchise. Treat
> *Project Grand Line* as an **internal codename only** and pick a distinct public title before
> release. Every character, location, power, model, animation and sound in this project is original
> or properly licensed. Combat takes *genre* inspiration (fast M1 chains, perfect blocks, cinematic
> specials) and copies no proprietary code, animation, model, music or asset.

---

## 1. Pillars

| Pillar | What it means in practice |
|---|---|
| **Combat feel first** | Every system is judged by how a fight *feels*: instant input, readable windups, weighty hits (hit-stop, shake, sparks), fair defence. Nothing else ships until this is good. |
| **Readable, fair challenge** | Enemies telegraph. Every attack can be blocked, perfect-blocked or dodged. Bosses punish greed, not reaction time. |
| **Co-op adventure** | Friends fight the same enemies and boss together; rewards are shared fairly by contribution. |
| **Small but complete** | One island, one quest, one boss, one power — fully polished — beats a big empty map. |

## 2. Core loop

```
Arrive at harbor ─► Talk to Harbor Master ─► Fight pirate soldiers ─► Find hidden treasure
       ▲                                                                       │
       │                                                                       ▼
 Rewards (EXP, coins, power) ◄── Return to NPC ◄── Defeat the Iron Captain ◄── Enter boss arena
```
Moment-to-moment loop: **approach → read telegraph → defend (block / perfect block / dodge) → punish (M1 chain → finisher / launcher → air slam) → reposition**.

## 3. Player character

| State | Behaviour | Status |
|---|---|---|
| Walk / Run / Sprint | 10 / 18 / 28 studs/s. Hold `Ctrl` to walk, `Shift` to sprint (touch: RUN toggle). Sprint widens FOV. | ✅ Step 3 |
| Jump / Fall / Land | Default Roblox locomotion animations. Hard landings dip the camera, kick up dust. | ✅ |
| Dodge | `Q` / B / DODGE. 72 studs/s burst for 0.2 s, **0.35 s i-frames**, 1.1 s cooldown, ground only. | ✅ |
| Combat stance | Attack/block slow movement (6 / 7 studs/s); stun and knockdown freeze movement and jumping. | ✅ |
| Lock-on | `T` / middle mouse / R3 / LOCK. Picks the enemy closest to screen centre; over-shoulder framing; character faces target. | ✅ |

## 4. Combat system

### 4.1 Offence (all values in `src/shared/Config/CombatConfig.luau`)

| Attack | Input | Dmg | Notes |
|---|---|---|---|
| M1_1–M1_3 | `LMB` (hold to chain) | 7 / 7 / 8 | 0.12–0.14 s windup, short stun, small lunge |
| **Finisher** (M1_4) | 4th M1 | 14 | Spinning slash, knockdown, big knockback, strong hit-stop |
| **Heavy** | `R` | 18 | Slow 0.42 s windup, **breaks guard**, knockdown, 3.5 s cooldown |
| **Launcher** | `R` during an M1 chain | 10 | Launches target upward; ends chain |
| **Air Slam** | Any attack while airborne | 12 | Drives target (and you) down; knockdown; 1.2 s cooldown |
| **Dash Strike** | `LMB` within 0.4 s after a dodge | 11 | Long thrust lunge; 2 s cooldown |
| **Counter** | Attack within 0.7 s after a perfect block | 20 | Fast, knockdown |

Signature route: `M1 → M1 → R (Launcher) → jump → M1 (Air Slam)`.

### 4.2 Defence

| Mechanic | Rule |
|---|---|
| Block (`F`, hold) | Only from the front. 90 % damage reduction, drains a 100-point guard meter (dmg × 1.6). Regenerates after 1 s. |
| **Perfect block** | Hit lands within **0.22 s** of raising guard → attacker staggered 1.1 s, you earn a 0.7 s **Counter**. Re-raising block within 0.35 s of dropping it gives no perfect window (anti-spam). |
| Guard break | Heavy attacks or an empty guard meter → 1.4 s stun. |
| Dodge | I-frames beat everything, including heavies. |
| Stun resistance | 7 hits inside 2.4 s → 1.1 s stun immunity. Knockdowns grant 0.7 s get-up protection. Elites/bosses use **poise** (hyper-armour until broken). |

### 4.3 Feel and presentation
Hit-stop (45–140 ms per attack), trauma-based camera shake (capped, decays, reduced on mobile), FOV punch on heavy hits, weapon trails, slash arcs, impact sparks, shockwave rings, damage numbers (white / gold heavy / blue block / cyan perfect / orange guard break / grey MISS), screen flash on perfect block and when hit, combo counter.

## 5. Elemental power (Step 5) — **Tidecaller**
Original water/storm power. All four skills validated server-side (energy, cooldown, range, hitbox).

| Slot | Skill | Role | Draft numbers |
|---|---|---|---|
| Z | **Riptide Bolt** | Fast projectile | 25 energy · 4 s · 14 dmg · 60 studs |
| X | **Maelstrom** | AoE whirlpool around you, pulls in | 40 energy · 10 s · 6×4 ticks · r=14 |
| C | **Surge Step** | Water dash through enemies, i-frames | 20 energy · 6 s · 10 dmg · 30 studs |
| V | **Leviathan's Wake** (ultimate) | 1.6 s cinematic: camera sweep, giant wave crashes forward | 100 energy · 60 s · 60 dmg cone. Player regains control ≤ 1.6 s. |

## 6. Enemies (Step 7)

| Type | HP | Behaviour |
|---|---|---|
| **Deckhand** (basic pirate soldier) | 80 | Patrols in pairs, 3-hit chain, occasionally blocks. |
| **Duelist** (advanced sword fighter) | 160 | Strafes, perfect-blocks on a timer, dodges backwards after being hit twice. |
| **Bosun Brute** (elite) | 400 | Poise 60, heavy guard-breaking overhead, charge. Telegraphs with a red glint. |

**Superseded by the beatability update:** the island now has exactly three opponents (Pirate Veteran, Elite Bosun, Iron Captain); see `docs/BALANCE.md`. Implemented in Stage 3 (`docs/ENEMIES_AND_BOSS.md` has the exact behaviour). Differences from the plan above: Deckhands patrol individually (not in pairs); the Duelist perfect-blocks reactively (35 %) instead of on a timer; the Brute has no charge yet — its guard-breaking Heavy carries the red glint.

## 7. Boss — **The Iron Captain** (Step 8)
Huge armoured pirate (≈1.8× scale) with a cleaver-anchor (`IronCleaver`). Intro: arena gate slams, camera pans to him stepping off his ship, name card.

| Phase (HP) | New behaviour |
|---|---|
| 1 (100–66 %) | 3-hit cleaver combo · ground slam (circle telegraph) · straight charge (lane telegraph) |
| 2 (66–33 %) | Faster combos, 2-slam chains with wider shockwaves, charge → slam follow-up, poise up |
| 3 (<33 %) | Cinematic transition (armour cracks, roar, arena floods ankle-deep) · ultimate **Anchorfall**: leaps, 3 anchor impacts telegraphed in sequence · enrage |

Stagger meter: depleting poise staggers him for 2.5 s (counter opportunity). *Stage 3 implements all three phases and their attacks; the gate slam, ship entrance, armour crack and arena flooding set pieces are not built yet.* Defeat animation → reward screen (EXP, coins, contribution %). Fairness rules: every attack ≥0.5 s telegraph, no unblockable without a dodge window, no off-screen attacks.

## 8. Quest — *The First Voyage* (Step 10) — REMOVED
*Removed in Entry 11: no tutorial, no Wren; the player fights WEST Veteran → EAST Elite → NORTH Iron Captain freely. The original design, for reference:*
1. Talk to **Harbor Master Wren** → 2. Finish a 4-hit combo on a Training Dummy → 3. Defeat the Pirate Veteran → 3b. Defeat the Elite Bosun → 4. Find the hidden chest in the Whispering Forest (the Tidecaller's Shell) → 5. Enter the boss arena → 6. Defeat the Iron Captain → 7. Return to Wren. Reward: 600 EXP, 500 coins, **Tidecaller** unlocked. *Implemented in Stage 4; see `docs/ISLAND_AND_QUEST.md`.* (The cliff cave and waterfall were dropped for a forest hiding spot, which is cheaper on mobile.)
All progress and rewards are granted by the server; the client only displays them.

## 9. Starter island — *Saltmere Isle* (Step 9)
Harbor (spawn, weapon shop) → village → forest trail → enemy camp → cliffs (hidden treasure) → boss arena (stone ring on a wrecked flagship). Training ring next to the village. ~300 × 300 studs: small, dense, readable. Stage 4 build: harbor (pier, wrecked ship, harbor hut), village, training ring, pirate camp, Whispering Forest with the hidden chest, boss arena, dirt paths and signposts. Not built yet: weapon shop and the wrecked-flagship dressing of the arena.

## 10. Progression & economy
Level 1–50, EXP to next = `100 × level^1.45`. 150 base HP, +15 max HP, +8 % damage and +3 % defense (cap 40 %) per level; see `docs/BALANCE.md`. Currency: **coins** (weapon shop). Saved: level, EXP, coins, quests, unlocked abilities, weapon.

## 11. UI direction
Dark navy panels (`#0C1626`), gold accents (`#DEB252`), Gotham typography, subtle glow, short eased transitions. HUD: player panel, guard meter, action/skill bar with cooldowns, quest tracker, boss bar, combo counter, toasts. Mobile: buttons placed relative to Roblox's own jump button, no overlaps (layout verified mathematically, see TEST_PLAN).

## 12. Audio direction
Short, punchy, layered: whoosh on windup, metal on block, bright ring on perfect block, low thump on knockdown. Currently Roblox built-in placeholder swing sounds; everything else waits for licensed assets (see `docs/ASSETS.md`).
