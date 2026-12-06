# Tests

Unit tests for **pure-logic** modules (no engine APIs): `*.spec.luau` files in this folder.
They run on the real Luau VM through `tools/luau-test-runner` (Rust + mlua), which mounts
`src/shared` as a fake `ReplicatedStorage.Shared` so `require(script.Parent...)` works.

```bash
cargo run --release --manifest-path tools/luau-test-runner/Cargo.toml -- .
```

Globals available in specs: `SHARED` (the mounted Shared folder), `describe`, `it`, `expectEqual`,
`__advance(seconds)` (moves the fake `os.clock`). Minimal stand-ins exist for `Vector3.new`, `task`,
`Enum` (items become strings like `"KeyCode.Q"`) and `game:GetService("RunService")`. Anything that needs instances, physics or
networking is tested in Studio instead (`docs/TEST_PLAN.md`).

`*.spec.luau` files are excluded from the Rojo build.
