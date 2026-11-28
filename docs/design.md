# Design notes

## Goal

One gamepad button should cover both quest item use and a chosen ground spell,
without copying Forever UI and without a macro addon such as GSE.

## Sequence, not state

`SpellIsTargeting()` cannot be read from a secure context, so the addon does not
try to detect whether targeting started. The `OnClick` pre-body swaps a step
counter 1 to 2 and back on every press.

| Step | Action |
|---|---|
| 1 | `/cast <spell>` (or `/use`), targeting starts, crosshair shows |
| 2 | `/stopspelltarget` then `/cast [@target] <spell>` (default) or `[@cursor]` |

## Anchor default: target

The crosshair sits at `CursorCenteredYPos` 0.675, which is about 140 px above
the actual cursor point. `[@cursor]` therefore casts above where the crosshair
looks. `[@target]` matches what the player sees and is the default. `@cursor`
stays available as `/cpsmart anchor cursor` for ground effects aimed at the
cursor itself.

## Item mode resolution

1. `ExtraQuestButton` `item` attribute when the addon is loaded.
2. Direct quest log scan through `C_QuestLog` and global API.
3. `/click ExtraQuestButton`, then `/click ExtraActionButton1`.

The chain means the button works even when ExtraQuestButton is not loaded.

## CVars

Only two writes exist, both approved for targeting:
`GamePadCursorCenteredEmulation='1'` and `CursorCenteredYPos='0.675'`.
`/cpsmart y <range>` can change the Y value while testing, which is a diagnostic
escape hatch, not the default path.

## Crosshair

Own frame `CPSEBCrosshairFrame` with bundled BLPs. `ConsolePort_CombatModeCrosshair`
is disabled in the install list to avoid two crosshairs. Colors react to soft
enemy and soft interact events.

## Tooltip

None. ConsolePort's targeting module already shows the soft target tooltip. A
second tooltip caused duplicate windows in an earlier build, so the addon never
creates a `GameTooltip` frame.

## Rejected ideas

- GSE style sequences: the client blocks the state reads they need during combat.
- Detecting targeting state: unavailable in a secure context.
- Copying Forever UI wholesale: too much surface area for one button.
