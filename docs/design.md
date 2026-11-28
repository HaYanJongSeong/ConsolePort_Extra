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
| 1 | extra branch (below) then the press-1 cast (mode dependent) |
| 2 | `/stopspelltarget` then `/cast [@cursor] <spell>` (default) or `[@target]` |

## Press-1 cast mode: soft (default) vs aim

The user asked for one press to fire the AoE at the soft target without aiming,
while keeping manual aiming on the second press. `db.castmode` (default `soft`)
selects the step-1 body; step 2 is identical in both modes.

`soft` emits this ordered macro body (item mode swaps `/cast` for `/use`):

```
/cast [@target,harm,exists,nodead] <spell>
/cast [@softenemy,exists,harm,nodead] <spell>
/cast [@softinteract,exists] <spell>
/cast <spell>
```

- `@softenemy` is already used as a macro unit token by AzerPad
  (`Bindings.lua:584`), so the token itself is a real client feature.
- The manual target line is first: an RT-locked target is honored. If it is
  friendly or otherwise non-harmful the condition is false, the line is skipped,
  and **the manual target is not cleared or changed** -- no `/target`,
  `/cleartarget`, `/targetenemy` or `/startattack` appears anywhere.
- If no condition matches, the bare `/cast` makes the game enter its own
  targeting mode, so press 2 still confirms at the crosshair. This is also the
  fallback for ground-targeted spells that reject `@softenemy`; whether such a
  spell actually accepts it is unverified in game.

`aim` keeps the old single line (`/cast <spell>` or `/use <item>`) that only
starts targeting. `/cpsmart castmode soft|aim` persists the choice in `CPEQDB`;
re-stamping happens out of combat only.

## Why PAD4 replaces the old ALT-PAD4

Y alone is `EXTRAACTIONBUTTON1` in the default ConsolePort layout, so binding the
smart button to Y means the extra action must stay reachable from the same
press. The old build used `ALT-PAD4` (RB+Y), which left plain Y untouched and
required a chord. The rename moves the override to plain `PAD4`; install calls
`ClearOverrideBindings` on our own button so the previous `ALT-PAD4` override is
dropped, and `/cpeq bind off` releases our override so the game's native Y
binding returns.

## Binding reliability: re-apply, single click, diagnostics

ConsolePort owns the gamepad binding layer: `Controller/Layers.lua` re-creates
its action bindings with `SetOverrideBindingClick(proxy, false, chord..button,
proxy:GetName())`, and `Controller/Input.lua` watches the `SetOverrideBinding*`
family with `hooksecurefunc`. Either path can overwrite or reset our override
right after we set it, so a one-shot `SetOverrideBindingClick` at load is not
enough.

- Both setters are hooked. A hook hit schedules exactly one `C_Timer.After(0)`
  re-apply. A re-entry flag suppresses the hook while our own setter runs, so the
  hook and the re-apply cannot ping-pong.
- The same re-apply runs on `PLAYER_ENTERING_WORLD`, `PLAYER_REGEN_ENABLED`,
  `ZONE_CHANGED*` and `ADDON_LOADED(ConsolePort)`. In combat it only sets
  `pending`.
- The button registers `LeftButtonUp` only. `AnyUp` (or Down+Up) can produce a
  double click or none depending on the input path.
- The button stays shown and enabled. A hidden protected button is not a reliable
  override click target, so hiding it (e.g. `SetAlpha(0)` + `Hide()`) is not an
  option; there is no texture, so being shown has no visual cost.
- `/cpsmart bind` reads `GetBindingAction('PAD4')` and checks whether the result
  contains our button name (`match=yes|no|unknown`). `match=no` means another
  addon owns the key. `pad4|alt|off` lets the user cross-check with `ALT-PAD4`
  without editing any external binding, and `off` restores the native binding.

The in-game cause of the 0.5.0 "Y does nothing" report is not confirmed; these
changes deliberately cover both the overwritten and the never-registered cases
and make the next diagnosis data-driven.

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

Own frame `CPEQCrosshairFrame` with bundled BLPs in own mode. If
`ConsolePort_SoftTip` is installed the crosshair belongs to it and this addon
acquires the shared frame instead (`_G.CPSoftTip:AcquireCrosshair`), so only one
crosshair is drawn. `ConsolePort_CombatModeCrosshair` is disabled in the install
list to avoid further crosshairs. In own mode colors react to soft enemy and soft
interact events; in shared mode SoftTip owns the recoloring.

### Shared crosshair and load order

The child addon checks `_G.CPSoftTip` at load and on every `ADDON_LOADED`. If the
API is present, the local frame (if an earlier load order already built it) is
hidden and the shared crosshair is acquired under the
`ConsolePort_SmartExtraButton` owner key. If SoftTip is absent the local frame is
used exactly as before. The owner key set is reference counted on the SoftTip
side, so the crosshair stays visible while any addon claims it and hides when the
last claim is released. The child never inspects SoftTip's frames or Saved
Variables; only the documented `_G.CPSoftTip` methods are used.

## Tooltip

No tooltip frame is created. ConsolePort_SoftTip (or ConsolePort's targeting
module) shows the target tooltip. The only tooltip use is the crossbar icon's
hover on Blizzard's global `GameTooltip`.

## Rejected ideas

- GSE style sequences: the client blocks the state reads they need during combat.
- Detecting targeting state: unavailable in a secure context.
- Polling `ExtraActionButton1:IsShown()` to swap protected attributes: fails in
  combat; the secure `[extrabar]` conditional replaces it.
- Copying Forever UI wholesale: too much surface area for one button.
