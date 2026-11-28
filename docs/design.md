# Design notes

## Goal

One gamepad button (Y = PAD4) should cover quest item use, a chosen ground
spell, and the native extra action, without copying Forever UI and without a
macro addon such as GSE.

## Sequence, not state

`SpellIsTargeting()` cannot be read from a secure context, so the addon does not
try to detect whether targeting started. The `OnClick` pre-body swaps a step
counter 1 to 2 and back on every press.

| Step | Action |
|---|---|
| 1 | extra branch (below) then `/cast <spell>` (or `/use`), targeting starts |
| 2 | `/stopspelltarget` then `/cast [@cursor] <spell>` (default) or `[@target]` |

## Why PAD4 replaces the old ALT-PAD4

Y alone is `EXTRAACTIONBUTTON1` in the default ConsolePort layout, so binding the
smart button to Y means the extra action must stay reachable from the same
press. The old build used `ALT-PAD4` (RB+Y), which left plain Y untouched and
required a chord. The rename moves the override to plain `PAD4`; install calls
`ClearOverrideBindings` on our own button so the previous `ALT-PAD4` override is
dropped, and `/cpeq bind off` releases our override so the game's native Y
binding returns.

## Extra action: secure `[extrabar]`, not detection

`[extrabar]` is a protected macro conditional the client evaluates at execution
time, including during combat. Press 1 is prefixed with:

```
/click [extrabar] ExtraActionButton1
/stopmacro [extrabar]
```

so when the extra bar is up only ExtraActionButton1 fires and the targeting
sequence does not start. `db.extra` selects `auto` (conditional, default), `on`
(unconditional click then stop) or `off` (no branch). Changing the mode rewrites
macro text, which is insecure and therefore deferred in combat; the already
stamped conditional keeps working while the mode is unchanged. Polling
`IsShown()` and swapping protected attributes in combat were rejected because
they can fail exactly when the extra bar appears.

## Anchor default: cursor

SoftTip draws the crosshair at `CursorCenteredYPos`, so the game cursor and the
crosshair coincide; `[@cursor]` now matches what the player sees. Older saves
with `target` are migrated to `cursor` exactly once (`db.anchorMigrated`), then
`/cpeq anchor target` remains available as the manual offset workaround.

## Item mode resolution

1. Direct quest log scan through `C_QuestLog` and global API.
2. `ExtraQuestButton` `item` attribute, only when that addon is loaded.
3. `/click ExtraQuestButton`, only when loaded.
4. `/click ExtraActionButton1` (native fallback).

The third-party addon is optional. When it is absent the addon never emits a
`/click ExtraQuestButton` line, so it cannot print a missing-button error; the
quest log scan or the native extra action covers the press.

## Crossbar icon overlay

ConsolePort creates protected slots named `ConsolePortGamepadBar%dSlot%d`
(`Model/Game/Actionbar.lua`, `Controller/GamepadActions.lua`). The addon reads
the public `ConsolePort:GetCurrentBindings()` table read-only, finds the set for
`PAD4`, and parses the `ConsolePortGamepadBar%dSlot%d` target. If unavailable it
probes `ConsolePortGamepadBar1Slot4` and `ConsolePortGamepadBar2Slot4`; if no
frame exists it draws nothing and reports `iconSlot=missing` rather than
guessing. The overlay is an insecure frame anchored to the secure slot, so icon
refreshes are deferred in combat.

Icon priority is `extra` (extra bar applies) then `spell` then `item`, matching
what the next Y press will do. The hover tooltip uses the shared Blizzard
`GameTooltip` (`SetItemByID` / `SetSpellByID`); no tooltip frame is created.
This is a display-only exception to the SoftTip ownership rule.

## CVars

Only two writes exist, both approved for targeting:
`GamePadCursorCenteredEmulation='1'` and `CursorCenteredYPos='0.675'`.
`/cpeq y <range>` can change the Y value while testing, which is a diagnostic
escape hatch, not the default path.

## Crosshair

Own frame `CPEQCrosshairFrame` with bundled BLPs. `ConsolePort_CombatModeCrosshair`
is disabled in the install list to avoid two crosshairs. Colors react to soft
enemy and soft interact events.

## Tooltip

No SoftTip tooltip. ConsolePort's targeting module already shows it. The only
tooltip use is the crossbar icon's hover on Blizzard's global `GameTooltip`.

## Rejected ideas

- GSE style sequences: the client blocks the state reads they need during combat.
- Detecting targeting state: unavailable in a secure context.
- Polling `ExtraActionButton1:IsShown()` to swap protected attributes: fails in
  combat; the secure `[extrabar]` conditional replaces it.
- Copying Forever UI wholesale: too much surface area for one button.
