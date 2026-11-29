# Agent notes: ConsolePort_SmartExtraButton

ConsolePort child addon. One gamepad button (Y = `PAD4`) runs a two step
sequence: quest item use, or a user chosen ground/AoE spell, and keeps the
native ExtraActionButton1 working through a secure `[extrabar]` macro branch.

## Naming rule

- Folder, files, toc `Title`: exactly `ConsolePort_SmartExtraButton`.
- Internal descriptors stay `CPEQ` on purpose: `CPEQ*` globals/frames,
  `CPEQDB` SavedVariables, `/cpeq`. Saved data and the command family are
  continuous across the rename; the folder/file name is the addon identity and
  `CPEQ` is only the internal prefix.
- The previous name was `ConsolePort_ExtraQuestButton`; the rename used `git mv`
  so history is kept. Do not reintroduce the old name in new files.

## What it does

- Owns a secure button `CPEQButton` and overrides `PAD4` to it (or `ALT-PAD4`
  in `alt` mode). Installation clears the old `ALT-PAD4` (RB+Y) override by
  calling `ClearOverrideBindings` on our own button before rebinding. `/cpsmart
  bind off` releases our override only; the game's / ConsolePort's /
  ExtraQuestButton's bindings are never edited.
- Binding re-apply: ConsolePort rewrites gamepad bindings and watches
  `SetOverrideBinding*` (Controller/Layers.lua, Input.lua). The addon hooks both
  setters and schedules ONE deferred re-apply with a re-entry guard, and also
  re-applies on `PLAYER_ENTERING_WORLD`, `PLAYER_REGEN_ENABLED`, `ZONE_CHANGED*`
  and `ADDON_LOADED(ConsolePort)`. In combat it only sets `pending`.
  `/cpsmart bind pad4|alt|off` selects the key mode; `/cpsmart bind` prints a
  read-only diagnostic (`GetBindingAction`, button shown/enabled/type/step/
  macrotext, re-apply count/time, crosshair mode, hint).
- The button registers `LeftButtonUp` only (no down/up double click) and stays
  `Enable()`d + `Show()`n; a hidden protected button is not a reliable override
  click target, so it is never hidden behind `SetAlpha(0)`.
- Press 1 cast mode (`db.castmode`, default `soft`): `soft` auto-casts at the
  manual hostile target, then the soft enemy target, then the soft interact
  target, then a bare `/cast` that enters the game's own targeting mode. The
  manual target line is first and skipped when the target is not harmful, so a
  manual (RT) target is never cleared or replaced. No `/target`/`/cleartarget`/
  `/targetenemy`/`/startattack`. `aim` keeps the old single-line targeting start.
  Press 2 is unchanged (`/stopspelltarget` + `[@cursor]`, or `[@target]`).
  Switch with `/cpsmart castmode soft|aim`; changing it re-stamps `macro1`, so
  it is out of combat only (in combat: persist + `pending`).
- Press 1 also carries the secure `[extrabar]` branch (`/click [extrabar]
  ExtraActionButton1` + `/stopmacro [extrabar]`) when `db.extra='auto'`, so the
  native extra action still fires in and out of combat.
- Item mode resolves: own quest log scan, then `ExtraQuestButton`'s `item`
  attribute only when that addon is loaded, then `/click ExtraQuestButton`
  (loaded only), then `/click ExtraActionButton1`. The third-party addon is
  optional and absent installs use the quest log or native fallback.
- Crosshair: **shares `ConsolePort_SoftTip`'s crosshair when that addon is
  present**; otherwise draws its own `CPEQCrosshairFrame` with reaction colors.
- Draws a Y-slot icon overlay `CPEQIconOverlay` on the ConsolePort gamepad bar,
  with a hover tooltip on the shared Blizzard `GameTooltip`.

## Shared crosshair contract

- Detection: `_G.CPSoftTip` is a table with `AcquireCrosshair` and
  `ReleaseCrosshair` functions.
- Present at load: do not create `CPEQCrosshairFrame`; call
  `CPSoftTip:AcquireCrosshair('ConsolePort_SmartExtraButton')`.
- Present later: the `ADDON_LOADED` handler re-checks `_G.CPSoftTip`; on first
  sight it hides the local frame/texture, then acquires the shared crosshair.
  This is the only load-order handling. Do not add polling.
- Present but `db.xhair == false`: stay in shared mode without acquiring.
- Shared mode `xhair on|off`: acquire/release our own key only. SoftTip keeps
  drawing while its own claim is active; `/cpsofttip off` is the full off.
- Shared mode soft events: do nothing locally, SoftTip recolors its own frame.
- `/cpsmart status` and `diag` print `crosshair=shared(SoftTip)` or
  `crosshair=own`.
- Do not touch any other `CPSoftTip` field; only the documented API methods.

## Layout

| Path | Purpose |
|---|---|
| `ConsolePort_SmartExtraButton.lua` | Everything: secure button, sequence, extra branch, item mode, icon overlay, crosshair sharing, slash command |
| `ConsolePort_SmartExtraButton.toc` | Metadata, SavedVariables `CPEQDB` |
| `assets/crosshairDefault.blp` | Crosshair texture (own mode only) |
| `assets/crosshairDefault-hit.blp` | Hostile texture (own mode only) |
| `tests/smart-extra-button.lua` | Stubbed test harness |

Addon list grouping is `RequiredDeps`, the list icon is `IconTexture`. This addon
uses `RequiredDeps: ConsolePort` + `OptionalDeps: ExtraQuestButton` and
`IconTexture: Interface\Icons\INV_Misc_QuestionMark`. Do not reintroduce
`X-Dependency` for grouping — WoW ignores it for the addon list.

## Dev loop

1. Edit the Lua file.
2. `luajit -b ConsolePort_SmartExtraButton.lua /dev/null`
   (`lua`/`luac` are not installed on this machine; LuaJIT is the only runner.)
3. `luajit tests/smart-extra-button.lua`.
   Expected baseline is `passed=527 failed=0 scenarios=97`, grow it, never shrink it.
4. Deploy the runtime files (`lua`, `toc`, `assets/`) with
   `scripts/deploy.sh` (or copy to
   `/home/Miriam/ShareDrive/Games/World of Warcraft/_retail_/Interface/AddOns/ConsolePort_SmartExtraButton/`).
5. `sha256sum` repo and install copies, they must match.
6. Commit with a clean tree.

## Diagnostics (read only)

The newest state is auto-written to `CPEQDB.diag` in
`WTF/Account/<id>/SavedVariables/ConsolePort_SmartExtraButton.lua`, so it can
be inspected without typing a chat command. It refreshes on
`PLAYER_ENTERING_WORLD`, `PLAYER_REGEN_ENABLED`, `PLAYER_TARGET_CHANGED`,
`PLAYER_SOFT_ENEMY_CHANGED`, `PLAYER_SOFT_INTERACT_CHANGED`, every macro
rewrite, and a 30 s poll. Keys: `version, at, castmode, anchor, anchorSource,
step, mode, macro1, macro2, item, spell, bindingAction, bindingMatch,
bindingKeyAlt, target, targetHostile, softenemy, softinteract, mouseover,
crosshairOwner, softTipFound, reapplies, lastReapply`. A separate 0.25 s poll
records the mouse-hover frame in `hoverFrame`, `hoverFoci`, `hoverParentChain`
and `hoverTooltip` (written only when the text changes). Failures of pcall-guarded
client reads go to `CPEQDB.diag.errors` (last 5 `{at, msg}`); the global error
handler is not replaced. `/cpsmart dump` prints a <=10 line summary. The
snapshot never changes the target, bindings, macros, CVars or ConsolePort
settings.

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
- Press-1 `soft` mode must never emit a target-changing command. `[@target,harm,
  exists,nodead]` is skipped (not the target cleared) when the manual target is
  friendly/non-harmful.
- Never write `CPSEBDB`; on first load it is inherited into `CPEQDB` and the old
  global is dropped.
- Icons: `[extrabar]` decides the extra branch; `IsShown()` is display-only.
  If the ConsolePort slot frame is not found, draw nothing and report
  `iconSlot=missing`. Never guess a slot.
- No new tooltip frame. The icon overlay may show Blizzard's existing global
  `GameTooltip` on hover; that is an intentional display exception to the
  SoftTip ownership rule. `ConsolePort_SoftTip` (or ConsolePort's targeting
  module) owns the target tooltip.
- Secret values in 12.x: read defensively, never compare secret strings.

## Known state

- Tests cover logic only; in-game verification is manual.
- Crossbar slot names/layout can differ between ConsolePort versions, so the
  icon overlay is unverified in game and silently absent when slot discovery
  fails.
- In-combat icon refresh is deferred to `PLAYER_REGEN_ENABLED`.
- In-game symptom on the 0.5.0 build: Y does nothing while the crossbar icon
  updates, i.e. the action resolves but the click never reaches the button. The
  binding re-apply hook, `LeftButtonUp` registration, shown/enabled button and
  `/cpsmart bind` diagnostic address both "overwritten" and "never registered"
  cases; the real cause is not confirmed. Ask the user for the `/cpsmart bind`
  four lines before changing the theory.
- The shared-crosshair handoff with `ConsolePort_SoftTip`, including the late
  load order path, is unverified in game.
- Whether a ground-targeted spell accepts `@softenemy` is unverified in game. The
  `soft` macro ends with a bare `/cast` so a rejection falls back to normal
  aiming, but confirm the actual behavior in game before claiming auto-cast.
- A leftover `AddOns/ConsolePort_ExtraQuestButton/` install folder loads a
  second copy. The deploy script reports it and never deletes it; removal needs
  explicit user approval.

## Language

Source comments are Korean with English identifiers. Commit messages are English.

## Deploy script

`scripts/deploy.sh` runs the syntax check, runs the luajit tests, rotates the
hidden backups, copies the runtime files plus `assets/`, verifies sha256, and
warns about the old install folder. `--force` skips the test gate. Override the
target with `WOW_ADDONS`.
