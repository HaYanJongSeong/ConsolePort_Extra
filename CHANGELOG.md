# Changelog

## 2026-11-29

- Rename the addon to `ConsolePort_ExtraQuestButton` (`CPEQ*` globals/frames,
  `CPEQDB` SavedVariables, `/cpeq` command with `/cpsmart` and `/cpsb` aliases).
  `CPSEBDB` is inherited once and then dropped.
- Bind Y (`PAD4`) instead of `ALT-PAD4` (RB+Y). Install clears the old override
  on our own button; `/cpeq bind on|off` controls our override only.
- Keep the native extra action on the same press with the secure `[extrabar]`
  macro conditional. `db.extra` = `auto` (default), `on`, `off`.
- Default second-press anchor is now `cursor`; stored `target` is migrated once
  (`anchor=cursor (migrated)` in status). `target` stays a manual option.
- ExtraQuestButton is optional: quest log scan first, its `item` attribute only
  when loaded, `/click ExtraQuestButton` only when loaded, then the native
  `/click ExtraActionButton1`.
- Add a crossbar Y-slot icon overlay (`iconSlot`, `iconSource`, `iconTexture`,
  `/cpeq icon on|off`) with a hover tooltip on Blizzard's shared `GameTooltip`.
- Tests: `passed=354 failed=0 scenarios=67` under `luajit`.

## 2026-11-23

- `15dc311` Default the second press anchor to `target`.
- `0da1197` Restore the original crosshair height (`CursorCenteredYPos` 0.675).
- `9af0e96` Merge the crosshair and the smart button into one addon.
- `ead581d` Persist the two approved targeting CVars.
- `7c92399` Selectable cast anchor (`target` / `cursor`).
- `a42b5e6` Self contained quest item resolution plus cursor diagnostics.
- `747fff7` Initial ConsolePort_SmartExtraButton.

## State

- Tests: `passed=354 failed=0 scenarios=67` under `luajit`.
- Not verified in game: `PAD4` override + `[extrabar]` behavior, the
  `anchor=cursor` migration after reload, real ConsolePort slot names/layout for
  the icon overlay, and tooltip placement. Slot discovery failure safely draws
  nothing (`iconSlot=missing`).
