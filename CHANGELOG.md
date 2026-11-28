# Changelog

## 2026-11-23

- `15dc311` Default the second press anchor to `target`.
- `0da1197` Restore the original crosshair height (`CursorCenteredYPos` 0.675).
- `9af0e96` Merge the crosshair and the smart button into one addon.
- `ead581d` Persist the two approved targeting CVars.
- `7c92399` Selectable cast anchor (`target` / `cursor`).
- `a42b5e6` Self contained quest item resolution plus cursor diagnostics.
- `747fff7` Initial ConsolePort_SmartExtraButton.

## State

- Tests: `passed=254 failed=0 scenarios=49` under `lua` and `luajit`.
- Lua sha256 `0535a1a7259e44548a844babae7954e9670f230a5d26e4dc0aec5288ebacf13a`
  matched repo, Deck install and the local mirror at the time of writing.
- Not verified in game: the deployed `anchor=target` default after reload.
