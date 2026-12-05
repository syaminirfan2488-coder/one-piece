# Asset Guide

The prototype runs with **zero uploaded assets**: weapons and rigs are built from primitives, combat poses are procedural, particle textures and the swing sounds are Roblox's built-in client content (`rbxasset://`). No asset IDs have been invented anywhere.

## Animations
Keys live in `src/shared/Config/AnimationConfig.luau`. Each key falls back to `ProceduralPoses` until you set an `Id`.

1. In Studio, insert an R15 rig (Avatar → Rig Builder → R15 Block Rig).
2. Open **Avatar → Animation Editor**, select the rig, animate (combat swings: 0.3–0.6 s; put the impact frame at the attack's `Windup` time from `CombatConfig`).
3. **File → Publish to Roblox.** Publish under the **same user or group that owns the experience**, otherwise it will not play in-game.
4. Copy the asset ID and set e.g. `M1_1 = { Id = "rbxassetid://1234567890", Priority = Enum.AnimationPriority.Action }`.
5. Play. If an ID fails to load, the output says which key and the game keeps running.

Needed keys: `M1_1 M1_2 M1_3 Finisher Heavy Launcher AirSlam DashStrike Counter Block BlockImpact Dodge HitReact Stagger Land Death` (+ optional `CombatIdle Sprint`).

## Sounds
`src/shared/Config/SoundConfig.luau`. Use audio you made, bought with a licence, or from the Roblox Creator Store with a licence that permits use. Upload (Creator Hub → Audio), then set `Id = "rbxassetid://<id>"`. Empty `Id` = silent.
Still needed: impact (flesh/metal), block clang, perfect-block ring, guard break, dodge whoosh, landing thump, ambient ocean/forest/village loops, boss theme.

## Models
Drop models into `ServerStorage.Assets` and they replace the generated ones automatically:
- `Weapons/<Name>` — a Model with a `Handle` part and a `Blade` part (`Cutlass`, `IronCleaver`).
- `EnemyModels/<TemplateName>` — a rigged R15 Model with a Humanoid.
- `BossModels/IronCaptain` — used from Step 8.

## VFX
Current slashes/rings are Neon parts. For polish, replace them with MeshParts (crescent slash meshes) and textured beams; keep total emitted particles per hit ≤ 15 on mobile.
