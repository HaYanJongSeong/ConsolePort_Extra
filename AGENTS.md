# Agent notes: ConsolePort_ExtraQuestButton

ConsolePort child addon. One gamepad button (Y = `PAD4`) runs a two step
sequence: quest item use, or a user chosen ground/AoE spell, and keeps the
native ExtraActionButton1 working through a secure `[extrabar]` macro branch.

## What it does

- Owns a secure button `CPEQButton` and overrides `PAD4` to it. Installation
  clears the old `ALT-PAD4` (RB+Y) override by calling `ClearOverrideBindings`
  on our own button before rebinding PAD4. `/cpeq bind off` releases our
  override only; the game's / ConsolePort's / ExtraQuestButton's bindings are
  never edited.
- Press 1: `/cast` (or `/use`) with no target, so targeting starts. Press 2:
  `/stopspelltarget` then `/cast [@cursor] <spell>` (default) or `[@target]`.
- Press 1 also carries the secure `[extrabar]` branch (`/click [extrabar]
  ExtraActionButton1` + `/stopmacro [extrabar]`) when `db.extra='auto'`, so the
  native extra action still fires in and out of combat.
- Item mode resolves: own quest log scan, then `ExtraQuestButton`'s `item`
  attribute only when that addon is loaded, then `/click ExtraQuestButton`
  (loaded only), then `/click ExtraActionButton1`. The third-party addon is
  optional and absent installs use the quest log or native fallback.
- Draws its own crosshair `CPEQCrosshairFrame` with reaction colors.
- Draws a Y-slot icon overlay `CPEQIconOverlay` on the ConsolePort gamepad bar,
  with a hover tooltip on the shared Blizzard `GameTooltip`.

## Layout

| Path | Purpose |
|---|---|
| `ConsolePort_ExtraQuestButton.lua` | Everything: secure button, sequence, extra branch, item mode, icon overlay, crosshair, slash command |
| `ConsolePort_ExtraQuestButton.toc` | Metadata, SavedVariables `CPEQDB` |
| `assets/crosshairDefault.blp` | Crosshair texture |
| `assets/crosshairDefault-hit.blp` | Hostile texture |
| `tests/extra-quest-button.lua` | Stubbed test harness |

## Dev loop

1. Edit the Lua file.
2. `luajit -b ConsolePort_ExtraQuestButton.lua /dev/null`
3. `luajit tests/extra-quest-button.lua`.
   Expected baseline is `passed=354 failed=0 scenarios=67`, grow it, never shrink it.
4. Deploy the runtime files (`lua`, `toc`, `assets/`) with
   `scripts/deploy.sh` (or copy to
   `/home/Miriam/ShareDrive/Games/World of Warcraft/_retail_/Interface/AddOns/ConsolePort_ExtraQuestButton/`).
5. `sha256sum` repo and install copies, they must match.
6. Commit with a clean tree.

## Hard constraints

- The button is secure: `SecureActionButtonTemplate,SecureHandlerBaseTemplate`
  plus `SecureHandlerWrapScript(button, 'OnClick', header, PRE)`. A plain
  `_onclick` attribute is never called on this template.
- State must advance unconditionally 1 to 2 to 1. `SpellIsTargeting()` is not
  readable in a secure context, so cooldown, resource and buff branching is
  impossible.
- Extra action is handled with the SECURE macro conditional `[extrabar]`, not
  by polling `IsShown` or swapping protected attributes in combat. `auto` is the
  default; `on` always clicks ExtraActionButton1 then stops; `off` has no branch.
- Default anchor is `cursor` because SoftTip draws the crosshair at
  `CursorCenteredYPos`. A stored `target` is migrated to `cursor` once
  (`db.anchorMigrated`); `target` remains a manual option.
- Only two CVars may be written, both targeting related:
  `GamePadCursorCenteredEmulation='1'` and `CursorCenteredYPos='0.675'`.
  Everything else is read only. `ConsolePortSettings` and the CPAPI are not used.
  The only ConsolePort call is the read-only `ConsolePort:GetCurrentBindings()`
  used to find the icon slot.
- Never write `CPSEBDB`; on first load it is inherited into `CPEQDB` and the old
  global is dropped.
- Icons: `[extrabar]` decides the extra branch; `IsShown()` is display-only.
  If the ConsolePort slot frame is not found, draw nothing and report
  `iconSlot=missing`. Never guess a slot.
- No new tooltip frame. The icon overlay may show Blizzard's existing global
  `GameTooltip` on hover; that is an intentional display exception to the
  SoftTip ownership rule. ConsolePort's `Controller/Targeting.lua` still owns
  the soft-target tooltip.
- Secret values in 12.x: read defensively, never compare secret strings.

## Known state

- Tests cover logic only; in-game verification is manual.
- Crossbar slot names/layout can differ between ConsolePort versions, so the
  icon overlay is unverified in game and silently absent when slot discovery
  fails.
- In-combat icon refresh is deferred to `PLAYER_REGEN_ENABLED`.

## Language

Source comments are Korean with English identifiers. Commit messages are English.

## Deploy script

`scripts/deploy.sh` runs the syntax check, runs the luajit tests, rotates the
hidden backups, copies the runtime files plus `assets/`, and verifies sha256.
`--force` skips the test gate. Override the target with `WOW_ADDONS`.
