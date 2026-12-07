# Responsive HUD and touch controls (Stage 5)

The whole interface is built from code. One pure module decides where everything goes. That module is checked by tests at 34 screen-size/platform combinations, so it can be checked without Roblox.

| Piece | File | Job |
|---|---|---|
| Layout maths | `src/shared/UI/UILayout.luau` | `compute(width, height, platform)` returns a pixel rectangle for every panel, button and the joystick zone. `validate(layout)` lists any overlaps, off-screen items or too-small buttons. |
| Tunables | `src/shared/Config/UIConfig.luau` | Base sizes, margins, scale limits, button ring geometry, joystick feel, the `CustomJoystick` switch. |
| HUD | `src/client/Controllers/UIController.luau` | Builds the panels, applies the layout on every resize or platform change, and drives the bars, tracker, dialogue, boss HUD, toasts, banners and rewards. |
| Boss HUD | `src/client/UI/BossHUD/` | Cinematic boss encounter HUD; full and compact variants chosen by UILayout. See `docs/BOSS_HUD.md`. |
| Touch controls | `src/client/Controllers/TouchController.luau` | Virtual joystick, touch buttons, and handing movement over from Roblox's default thumbstick. |
| Tests | `tests/UILayout.spec.luau` | 14 touch sizes, 10 desktop sizes × keyboard and gamepad, plus behaviour checks. |
| Preview | `tools/ui-preview/preview.sh` | Draws the computed layouts into one PNG, to check the maths by eye. It is not a Roblox render. |

## What the player sees

### PC and gamepad
- **Top row.** Player panel on the left (level, name, coins, health, energy, EXP). Boss bar in the centre, only during the boss fight. Quest tracker on the right.
- **Under the boss bar.** Notifications ("toasts").
- **Right edge.** Combo counter.
- **Bottom centre, top to bottom.** COUNTER! prompt, NPC dialogue, guard meter, action bar (Dodge, Heavy, Skills 1–4).
  - The action bar's key hints switch between Q/R/Z X C V and B/Y/D-pad when you change device.
- On narrow windows, the boss bar and toasts move under the top row instead of squeezing between the panels.

### Phone and tablet (landscape, enforced by `StarterGui.ScreenOrientation = LandscapeSensor`)
- **Left column.** Player panel, and the quest tracker under it.
- **Joystick zone.** Everything below the left column.
  - The stick appears wherever your thumb lands in the zone, and fades back to its home spot when you let go.
  - Pushing it to the rim (92 % of the way) sprints. Easing off below 82 % stops sprinting.
  - It is camera-relative, like Roblox's own stick.
- **Bottom-right cluster.**
  - **ATTACK** is the largest button, in the thumb corner.
  - Inner ring: **HEAVY**, **BLOCK**, **DODGE**.
  - Outer ring: skills **1–4** (show "LOCKED" until Tidecaller is earned), **LOCK** (turns gold while locked on), and **JUMP**.
- **Top-right.** Combo counter.
- **Centre column, between the stick and the buttons.**
  - From the top: boss bar, dialogue, toasts.
  - From the bottom: guard meter and the COUNTER! prompt.
  - The victory panel and banners float here too, so they never cover a control.

## Rules the tests enforce, at every size
1. Everything is inside the safe area: no notch, no Roblox top bar.
2. No two HUD panels overlap (player panel, quest tracker, boss bar, dialogue, toasts, guard, combo, counter prompt).
3. No HUD element overlaps a control: the touch buttons, the joystick zone, or the PC action bar. Banners and the reward panel are included.
4. Touch buttons:
   - are at least **44 px**, and ATTACK at least **64 px**;
   - keep at least 4 px apart;
   - stay out of the joystick zone.
5. The joystick zone fits the whole stick and stays on the left 45 % of the screen.
6. The centre column stays at least 200 px wide, and there is room for two notifications.
7. Attack is the biggest button and sits in the bottom-right fifth of the screen.

### How sizes adapt
- **Panel scale.** `min(width / 1280, height / 720)`, clamped to 0.7–1.6 on desktop and 0.62–1.0 on touch. Each panel has its own `UIScale`, so text, bars and borders scale together.
- **Touch button scale.** Separate: 0.8–1.25. The cluster is as large as possible while:
  - staying under the combo counter;
  - leaving the centre column at least 200 px wide.
- **Recalculation.** Happens on window resize, rotation, safe-area change (notch), and when you switch between touch, keyboard and gamepad on a hybrid device.
- **Studio warnings.** In Studio, any layout problem on the actual screen size is printed as an `[UILayout]` warning, the device emulator included.

## Changing the layout
- **Sizes and gaps.** Edit `UIConfig`. Then run `scripts/verify.sh`: the tests tell you which size breaks and how.
- **Buttons.** Edit `UIConfig.Touch.Ring1` and `UIConfig.Touch.Ring2`. Angle 0 is directly left of ATTACK and 90 is directly above it.
  - The outer ring has room for 6 buttons at its current size.
  - Adding a seventh means a third ring, or smaller buttons.
- **Preview.** `tools/ui-preview/preview.sh out.png` draws the result, once Node and Playwright are installed.

## Fallback
If `PlayerScripts.PlayerModule` can't be required (for example, a forked PlayerModule), TouchController logs a warning and goes back to Roblox's own thumbstick and jump button, hiding ours. Setting `UIConfig.CustomJoystick = false` does the same.

**Known limit of the fallback:** Roblox's jump button sits where our ATTACK button is. The fallback is a safety net, not a supported layout.

## Not verified yet (needs Studio and a real phone)
- Touch positions vs. `ScreenGui.AbsolutePosition`. The joystick assumes touch positions and GUI positions share the same inset space, which is Roblox's documented behaviour for `IgnoreGuiInset = false`. Confirm the stick appears under the thumb on a notched phone.
- That disabling the ControlModule on touch hides the default thumbstick and jump button on every device.
- Text legibility at the smallest scale (0.62 on phones): the 11–12 px labels become about 7 px.
- Feel: joystick dead zone (12 %), sprint threshold, button reach on large tablets.
