# Project Grand Line — *The First Voyage*

Roblox third-person anime pirate action RPG prototype (codename). Combat-first, server-authoritative, PC + mobile.

> Codename only — pick an original public title before release (see `docs/GDD.md`).

## Status
Stages 1–6 complete in code: **Saltmere Isle** (harbor, village, training ring, pirate camp, forest with hidden treasure, boss arena), no tutorial (you spawn and fight at once), movement, lock-on, 9 sword attacks, block/perfect block/counter/dodge, three opponents balanced to be beatable (Pirate Veteran, Elite Bosun and **The Iron Captain** boss with 3 phases; `docs/BALANCE.md`), a responsive HUD for PC, gamepad and touch (virtual joystick, touch button cluster, layouts tested at 34 screen sizes) and saving. Audited in Stage 6 (`docs/AUDIT.md`). Statically verified (lint, build, 198 unit tests) and run end to end in a headless simulation of the real scripts (`tools/server-sim`), **but not yet run in Roblox Studio**. See `docs/PROGRESS.md`.

## Run it
1. Install the toolchain: [Rokit](https://github.com/rojo-rbx/rokit) then `rokit install` (Rojo, Selene, StyLua).
2. Install the Rojo plugin in Studio (`rojo plugin install`).
3. `rojo serve`, open a new Baseplate place in Studio, connect via the Rojo plugin (the default Baseplate part is removed automatically), press **Play**.
   - Or build a file: `rojo build -o ProjectGrandLine.rbxlx` and open it.
4. Game Settings → Avatar → **Avatar Type: R15** (required for combat poses).
5. For saving in Studio: Game Settings → Security → *Enable Studio Access to API Services* (the place must be published). Without it, data is kept in memory and the output says so.

## Controls
| Action | PC | Gamepad | Touch |
|---|---|---|---|
| Move | WASD | Left stick | Joystick (touch anywhere bottom-left) |
| Jump | Space | A | JUMP |
| Attack (hold to chain) | LMB | R2 | ATTACK |
| Heavy / Launcher (mid-chain) | R | Y | HEAVY |
| Block (tap on impact = perfect block) | F (hold) | L2 | BLOCK |
| Dodge (then attack = Dash Strike) | Q | B | DODGE |
| Sprint / Walk | Shift / Ctrl | L3 | push the joystick to its rim |
| Lock-on | T or MMB | R3 | LOCK |
| Air Slam | attack while airborne | | |
| Skills (unlocked by the quest) | Z X C V | D-pad | 1 2 3 4 |

## Checks
```bash
scripts/verify.sh   # format, lint, build, unit tests - must pass before every commit
```

## Docs
`docs/SETUP.md` (exact setup steps) · `docs/UI.md` (HUD + touch controls) · `docs/COMBAT.md` (combat framework) · `docs/DEVELOPMENT.md` (workflow, conventions) · `docs/GDD.md` (design) · `docs/ARCHITECTURE.md` (architecture, folders, dependency map) · `docs/MILESTONES.md` · `docs/TEST_PLAN.md` · `docs/ASSETS.md` (adding animations/sounds/models) · `docs/BALANCE.md` (difficulty, all balance numbers) · `docs/PROGRESS.md` (log — start here when resuming).
