# Agent notes: ConsolePort_SmartExtraButton

ConsolePort child addon. One gamepad button (RB+Y = `ALT-PAD4`) runs a two step
sequence: quest item use, or a user chosen ground/AoE spell.

## What it does

- Owns a secure button `CPSEBSmartButton` and overrides `ALT-PAD4` to it.
- Press 1: `/cast` (or `/use`) with no target, so targeting starts. Press 2:
  `/stopspelltarget` then `/cast [@target] <spell>` (default) or `[@cursor]`.
- Item mode falls back through ExtraQuestButton, a quest log scan, then
  `/click ExtraQuestButton` and `/click ExtraActionButton1`.
- Draws its own crosshair `CPSEBCrosshairFrame` with reaction colors.

## Layout

| Path | Purpose |
|---|---|
| `ConsolePort_SmartExtraButton.lua` | Everything: secure button, sequence, item mode, crosshair, slash command |
| `ConsolePort_SmartExtraButton.toc` | Metadata, SavedVariables `CPSEBDB` |
| `assets/crosshairDefault.blp` | Crosshair texture |
| `assets/crosshairDefault-hit.blp` | Hostile texture |
| `tests/smart-extra-button.lua` | Stubbed test harness |

## Dev loop

1. Edit the Lua file.
2. `luac -p ConsolePort_SmartExtraButton.lua`
3. `lua tests/smart-extra-button.lua` and `luajit tests/smart-extra-button.lua`.
   Expected baseline is `passed=254 failed=0 scenarios=49`, grow it, never shrink it.
4. Deploy the runtime files (`lua`, `toc`, `assets/`) to
   `/home/deck/Games/World of Warcraft/_retail_/Interface/AddOns/ConsolePort_SmartExtraButton/`
5. `sha256sum` repo and install copies, they must match.
6. Commit with a clean tree.

## Hard constraints

- The button is secure: `SecureActionButtonTemplate,SecureHandlerBaseTemplate`
  plus `SecureHandlerWrapScript(button, 'OnClick', header, PRE)`. A plain
  `_onclick` attribute is never called on this template.
- State must advance unconditionally 1 to 2 to 1. `SpellIsTargeting()` is not
  readable in a secure context, so cooldown, resource and buff branching is
  impossible.
- Only two CVars may be written, both targeting related:
  `GamePadCursorCenteredEmulation='1'` and `CursorCenteredYPos='0.675'`.
  Everything else is read only. `ConsolePortSettings` and the CPAPI are not used.
- Crosshair stays at the original height 0.675. `mouseAlwaysCentered` stays
  false. Never change ConsolePort settings.
- No new tooltip. ConsolePort `Controller/Targeting.lua` owns tooltips; earlier
  builds regressed by adding a second tooltip.
- Secret values in 12.x: read defensively, never compare secret strings.

## Known state

- Default anchor is `target`; `@cursor` is the fallback and sits about 140 px
  below the crosshair.
- In game verification is manual, tests cover logic only.

## Language

Source comments are Korean with English identifiers. Commit messages are English.

## Deploy script

`scripts/deploy.sh` runs the syntax check, runs the luajit tests, rotates the
hidden backups, copies the runtime files plus `assets/`, and verifies sha256.
`--force` skips the test gate. Override the target with `WOW_ADDONS`.
