# Development Guide

How to work on Project Grand Line day to day. Architecture lives in `ARCHITECTURE.md`; the running log in `PROGRESS.md`.

## 1. Setup (once)
1. Install [Rokit](https://github.com/rojo-rbx/rokit), then in the repo: `rokit install` (Rojo 7.4.4, Selene, StyLua — versions pinned in `rokit.toml`).
2. Roblox Studio → install the Rojo plugin: `rojo plugin install`.
3. Optional, for unit tests: [Rust](https://rustup.rs) (`cargo`).
4. Studio → Game Settings → **Avatar → Avatar Type: R15** (combat poses and weapon grip need R15; the server warns if a player spawns as R6).
5. To test saving in Studio: publish the place, then Game Settings → Security → **Enable Studio Access to API Services**. Without it the game runs with in-memory data and says so in the output.

## 2. Daily loop
```bash
rojo serve                 # then Connect in the Studio Rojo plugin, press Play
scripts/verify.sh          # before every commit: format, lint, build, unit tests
```
No Rojo? `rojo build -o ProjectGrandLine.rbxlx` (or use a built file) and open it in Studio.

## 3. Where things go
| You want to… | Put it in |
|---|---|
| Tune a number (damage, cooldown, speed, EXP) | `src/shared/Config/*.luau` — never in logic |
| Add server gameplay | a service in `src/server/Services/` |
| Add client presentation/input | a controller in `src/client/Controllers/` |
| Share pure logic between client and server | `src/shared/Combat/` or `src/shared/Utilities/` |
| Talk between client and server | an existing remote in `Shared/Utilities/Net.luau` (add a message name, not a new remote) |
| Replace a generated model | drop it in `ServerStorage.Assets` (see `ASSETS.md`) |

## 4. Adding a service / controller
```lua
-- src/server/Services/ExampleService.luau
local ExampleService = {}

function ExampleService:Init()
	-- wire up: connect signals/remotes, build state. Do not depend on another
	-- service having *started*.
end

function ExampleService:Start()
	-- begin loops and player-facing work. Runs in its own thread.
end

return ExampleService
```
Then add `"ExampleService"` to `ORDER` in `src/server/Bootstrap.server.luau`, **after every service it requires**. Unlisted modules are reported and not started. Controllers work the same with `src/client/Bootstrap.client.luau`.

Boot guarantees: a `require`/`Init` failure aborts boot with the module named; a `Start` failure is reported and the rest keep running; clients start after `ReplicatedStorage.ServerReady` (or after `GameConfig.ClientReadyTimeout` with a warning).

## 5. Rules that keep the game fair and stable
1. **Never trust the client.** Remotes carry intent only. Validate every argument (`server/Utilities/Validate.luau`), rate-limit with `AntiExploitService:CheckRemote`, and decide outcomes on the server.
2. **Rewards only through `PlayerDataService`** (`AddExp`, `AddCoins`, `Update`). Nothing else touches the DataStore.
3. **Server state → client via attributes**; the client never writes them.
4. **One loop per system**, not a Heartbeat per object. Pool anything created per hit.
5. **Cosmetics on `VFXEvent`** (unreliable); gameplay state on reliable remotes.
6. **No invented asset IDs.** Leave `Id = ""` and document what's needed.
7. **New features behind `GameConfig.Features`** until they are complete.

## 6. Code style
- Luau, tabs, 110 columns, formatted by StyLua (`stylua src`). Compact data tables may use `-- stylua: ignore start/end`.
- Every module starts with a block comment saying what it owns and why.
- PascalCase modules and public methods; camelCase locals; `UPPER_CASE` constants.
- Type annotations on public functions; shared types in `Shared/Types.luau`.

## 7. Tests
- Pure logic (no engine APIs) → a `tests/*.spec.luau` unit test (see `tests/README.md`).
- Anything with instances, physics, networking or UI → a case in `TEST_PLAN.md`, run in Studio.
- Bug fixed? Add the test that would have caught it.

## 8. Linting
`selene src` uses the official Roblox API std (downloaded automatically on first run). If that download is impossible (offline/sandboxed), `scripts/verify.sh` falls back to `tools/lint/selene.toml`, which knows Luau builtins and Roblox globals but cannot check Roblox API member names.

## 9. Commits & progress
Small commits with a message saying *why*. After each step, add an entry to `PROGRESS.md` (objective, files, implementation, dependencies, tests run, results, remaining problems, next task) and update `MILESTONES.md`. Always separate "verified by tooling" from "verified in Studio".
