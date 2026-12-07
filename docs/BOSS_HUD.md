# Cinematic Boss HUD

The old boss bar was a 540×64 strip. It is replaced by a full encounter HUD with:
- a framed portrait, level badge, BOSS badge and boss type;
- a large serif name, a separator and the title;
- status icons;
- an ornamental HP bar with chip damage, heal preview and the poise gauge;
- a phase track with a central phase medallion, and a threat level.

Everything is built in code from separate Roblox UI elements: Frame, TextLabel, ImageLabel, ViewportFrame, UIStroke, UICorner, UIGradient, UIListLayout, UIPadding, UIScale and UITextSizeConstraint. Nothing is a flattened image, and no image assets are required.

![preview](bosshud-preview.png)

*`docs/bosshud-preview.png` is drawn by `tools/ui-preview/bosshud.sh`. That tool runs the real HUD modules on a mock engine and draws the resulting UI tree in HTML. It is an approximation, not a Roblox render: fonts are stand-ins and the portrait shows the monogram fallback.*

## Files

| File | Role |
|---|---|
| `src/client/UI/BossHUD/init.luau` | Composes the HUD, binds it to the boss and runs the entrance, phase, defeat and exit animations |
| `src/client/UI/BossHUD/Portrait.luau` | Portrait, ornamental frame, level badge, defeat stamp |
| `src/client/UI/BossHUD/HealthBar.luau` | HP bar: fill, delayed damage overlay, heal overlay, glow, hit flash/shake, sweep, phase ticks, poise, numbers |
| `src/client/UI/BossHUD/PhaseIndicator.luau` | Phase segments (any count), central phase medallion, threat pips |
| `src/client/UI/BossHUD/StatusIcons.luau` | Status icons with tooltip, badge (stacks or %), cooldown sweep, active/inactive |
| `src/client/UI/BossHUD/Kit.luau` | Builder, ornaments (diamonds, brackets, separators), Fader |
| `src/shared/Config/BossHUDConfig.luau` | Colours, fonts, status definitions, threat names, layout variants, timings |
| `src/shared/UI/BossHUDModel.luau` | Pure logic (number formatting, phase track, threat, status evaluation); unit-tested |
| `tests/BossHUD.spec.luau` | 20 tests: formatting, phases, statuses, layout per screen size |

## Hierarchy (as seen in the Explorer, `PlayerGui.BossUI`)

```
BossHUD
  MainContainer
    Backdrop
    BossPortrait
      Backplate (PortraitImage | PortraitViewport | Monogram, Shade, RevealCover)
      PortraitFrame (InnerFrame, PulseRing, CornerBrackets, Stud x4, Crest)
      DefeatStamp
      LevelBadge
    BossInformation
      TypeRow (BossTypeBadge, BossType)
      BossName
      NameSeparator
      BossTitle
      BossStatus (StatusLabel, StatusIcons/Status_<Id>..., Tooltip)
      BossHealth (Glow, HealthFrame/Track: HealOverlay, DamageOverlay, HealthFill, HitFlash,
                  Sweep, PhaseTicks, Poise, HPLabel, HealthText)
      BossPhase (PhaseBar/PhaseSegments, CurrentPhase, ThreatLevel)
```

## Where the data comes from

The HUD only reads data. Gameplay code never reads anything the HUD writes.

| Shown | Source |
|---|---|
| Name, title, phase count | `UIEvent` BossStart payload, unchanged |
| Current phase + transition | `UIEvent` BossPhase, unchanged; `BossPhase` attribute for late joiners |
| HP / max HP | Boss `Humanoid.Health` / `MaxHealth`, replicated by Roblox |
| Poise gauge | `Poise` / `MaxPoise` attributes (CombatState) |
| Level, type, portrait, phase thresholds | Attributes `BossLevel`, `BossType`, `BossPortrait`, `BossPhaseCount`, `BossPhaseThresholds`, set by `BossService` from `BossConfig.Presentation` |
| Threat | `BossThreat` attribute, set on every phase change from `BossConfig.Presentation.ThreatByPhase` |
| Immune | `Invulnerable` attribute (intro and phase changes) |
| Staggered (with countdown) | `StunnedUntil` attribute |
| Guarding | `Blocking` attribute |
| Fury (+% damage) | `BossDamageMultiplier` attribute, the phase's `DamageMultiplier` |
| Haste (+% speed) | `BossSpeedScale` attribute, the phase's `WindupScale` |

**What changed on the server.** `BossService` now sets the presentation attributes listed above, and nothing else. Combat, damage, phase logic, remotes and rewards are untouched.

## Changing things

- **Portrait.**
  - **Default:** a live head-and-shoulders render of the boss's own rig, cloned into a ViewportFrame.
  - **Use an image instead:** upload it (Creator Hub → Development Items → Decals), copy its asset ID and set `BossConfig.Presentation.Portrait = "rbxassetid://<id>"`.
  - **Fallback:** if neither works, the boss's initial is shown.
- **Level / type / threat.** Edit `BossConfig.Presentation`.
- **A new boss.** Set the same attributes on its model and fire the same `BossStart` / `BossPhase` / `BossEnd` events. Phase count and thresholds can be anything.
- **Status icons.** Add an entry to `BossHUDConfig.Statuses`:
  - Pick a rule: `Flag`, `Deadline`, `Above` or `Below`.
  - `Attribute` names the boss attribute the icon reads.
  - Optional: `StackAttribute` for a stack count, and `Image = "rbxassetid://..."` for a real icon. Without an image, the `Glyph` text is drawn.
  - Every icon must read a real attribute.
- **Look.** Colours, fonts and timings live in `BossHUDConfig`. Element positions per variant are in `BossHUDConfig.Variants`. Each variant's size must equal `UIConfig.Panels` (a test checks this).

## Responsive behaviour

`UILayout` picks the variant and scale. `tests/BossHUD.spec.luau` and `tests/UILayout.spec.luau` check every listed size for overlaps and minimum scale.

| Platform | Variant | Placement and size |
|---|---|---|
| PC | **Full** (600×158 base) | Top centre, between the player panel and the quest tracker. Scales 0.7–1.6. If the gap is too narrow, it drops under the top row. |
| Narrow windows | **Compact** (440×134) | As PC. |
| Phones | **Compact** | In the top strip between the left column and the combo counter, as large as possible (up to 0.8 scale). Never covers a touch button, and never takes more than 30 % of the screen height. Measured scale is 0.63 on a 667×317 phone and 0.8 on an 844×390 phone. |
| Tablets | **Full** | 0.8 scale or more. |

## Animations

| Moment | What plays |
|---|---|
| **Entrance** | The HUD slides and fades in. The portrait scales in and fades up from dark. The name types in while the separator draws outward. The HP bar fills from empty with a light sweep. Phase segments light up in turn and the medallion pops in. |
| **Damage** | The fill drops at once. The amber chip overlay holds for 0.45 s, then drains. The number counts down. Hits of 4 % or more flash the bar and shake it. Below 25 % HP the glow pulses faster and redder. |
| **Heal / max HP change** | A green preview jumps ahead and the fill rises to meet it. When max HP changes, the bar re-scales smoothly. |
| **Phase change** | The medallion number rolls over with a burst and an elastic pop. The new segment fills. A gold sweep runs along the HP bar. The portrait sends out a ring pulse and the name pops. Threat pips pop. |
| **Defeat** | The bar drains with a flash and shake. The portrait turns grey and darkens. A red DEFEATED stamp slams on. The name greys. |
| **Exit** | Fade and slide up. |

## Testing status

**Verified here:**
- `scripts/verify.sh` passes: format, lint, Rojo build, 171 unit tests.
- `tools/ui-preview/bosshud.sh` ran every HUD module on a mock engine through these states, with no runtime errors:
  - entrance;
  - damage and big numbers;
  - phase change;
  - status icons;
  - healing;
  - a 5-phase boss;
  - defeat;
  - hide (asserted invisible after Hide);
  - a model without a Humanoid (refused cleanly).

**Not verified (needs Roblox Studio and a phone):**
- The actual look in Roblox: Bodoni/Garamond rendering, the `◈ ✕ ▣ ▲ »` glyphs, and UIStroke/UIGradient appearance.
- The ViewportFrame portrait: camera framing on the scaled rig, and clothing rendering.
- Tween timing and feel.
- Hover tooltips with a mouse and tap tooltips on a phone.
- Readability on a real phone.
- Multiplayer: a late joiner sees the right phase and threat.
- Performance: the status icons read attributes about 15× a second while the HUD is shown.
