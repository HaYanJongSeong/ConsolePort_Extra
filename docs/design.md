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
| 1 | press-1 cast (item/spell macro) OR the direct action fallback (below) |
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

## Bindings: the addon writes none (0.9.0, refined by 0.11.0)

0.8.0 wrote `PAD4` bindings (`SetBindingClick`/`SetBinding`/`SaveBindings`) and
used `ClearOverrideBindings`/`SetOverrideBindingClick`. ConsolePort also
rewrites gamepad bindings, and the in-game binding set was reset on a
force-close. 0.9.0 removes every binding WRITE:

- `db.bindMode` is always `off`; a stale `bind`/`alt` is normalized and
  `db.prevPad4` is deleted on load.
- The button `CPEQButton` remains. The player may still set Y (PAD4) — or any
  key — in the game's Keybindings to `/click CPEQButton`.
- No binding-write API, no re-apply hook, no `C_Timer` re-apply and no binding
  WRITE path exists.
- `match=yes|no|unknown` is a text check of the PAD4 action. `match=no` means
  the key does something else; the player can rebind it in game.

### Secure snippet key borrow (0.11.0)

The 0.5.0/0.7.2 symptom ("Y does nothing") is answered with the pattern
ExtraQuestButton (p3lim) already ships:

- `ATTRIBUTE_HANDLER` (ExtraQuestButton/addon.lua:23-58) is stamped into
  `CPEQButton`'s `_onattributechanged`. It runs only because the button now
  carries `SecureHandlerStateTemplate, SecureHandlerAttributeTemplate`
  (full template list:
  `SecureActionButtonTemplate,SecureHandlerBaseTemplate,SecureHandlerStateTemplate,SecureHandlerAttributeTemplate`).
- `item` / `spell` / `useAction` / `state-visible` changes decide show/hide:
  - shown -> if `GetBindingKey(bindingParent)` lists the configured key, use
    ConsolePort Layers' secure `Claim` at `OVERRIDE` (above Crossbar's `BASE`,
    below `NAV` and `MODAL`). Without Layers use the Retail restricted method
    `self:SetBindingClick(true, configured, self, 'LeftButton')`; the first
    argument is the engine priority, not a slot index;
  - hidden or before replacing the handler -> release only our claim (or clear
    our frame-local override). Removing the state driver restores visibility
    for manual clicking.
- The GLOBAL writers stay absent: `SetBinding`, `SaveBindings`,
  `SetOverrideBindingClick`, `ClearOverrideBindings`, `GetCurrentBindingSet`
  are never called, so the saved binding set is unreachable and the 0.9.0
  incident cannot recur. Only the offline suite's AB1/AB7 checks enforce this.
- `db.bindParent` (`'PAD4'` default, `'ALT-PAD4'`, `'off'`) is OUR SavedVariables
  key. It is translated to a binding COMMAND with the read-only
  `GetBindingAction` before it is handed to `GetBindingKey`;
  `EXTRAACTIONBUTTON1` is the fallback only if the configured key is actually
  bound to that command.
  `/cpsmart bind pad4|alt|off` changes only this value.
- State driver (ExtraQuestButton/addon.lua:120):
  `RegisterStateDriver(button, 'visible', '[extrabar][petbattle] hide; show')`
  for the default `PAD4` key, `'[petbattle] hide; show'` otherwise. The extra
  action bar coming up hides us, `ClearBindings()` restores PAD4 to the native
  `EXTRAACTIONBUTTON1`, and the game handles the press. Pet battles hide too.
- `updateBinding()` re-stamps the snippet and driver on `UPDATE_BINDINGS`,
  `UPDATE_EXTRA_ACTIONBAR`, `PLAYER_ENTERING_WORLD`, `PLAYER_LOGIN` and
  `PLAYER_REGEN_ENABLED`; in combat it sets `pendingBind` instead
  (ExtraQuestButton's `addon:DeferMethod(self, 'UpdateBinding')` pattern).
- **0.11.2 (P4): `UPDATE_BINDINGS` re-stamps ONE FRAME LATER.** ConsolePort
  re-claims its overrides on the next frame (`Controller/Bindings.lua:141-151`
  `CPAPI Next(...)` -- "Deferred a frame so override owners have reclaimed")
  and `Controller/Input.lua:329-351` hooks the `SetOverrideBinding` family to
  pull them back when somebody writes first, so a same-frame stamp of ours
  loses the key contest. `deferUpdateBinding()` schedules the stamp with
  `RunNextFrame`, falls back to `C_Timer.After(0)`, and finally to the old
  same-frame call; `bindDeferred` is the re-entry guard, so a burst of events
  collapses into one stamp. In combat it only sets `pendingBind` (no
  scheduling) and `PLAYER_REGEN_ENABLED` applies it, unchanged.
- Direct target attributes (ExtraQuestButton:234-246 `UpdateAttributes`):
  `SetAttribute('item', 'item:' .. itemID)` when a quest item is resolved,
  `spell = <spellID>` when a spell is chosen, both nil otherwise. There is no
  `/click ExtraActionButton1` substitution. The two-step press still executes
  through `type='macro'` + `macroItem1/2` / `macroSpell1/2`, and the extra
  action fallback is still the protected `type='action'` -- the new attributes
  are the snippet's signal, not a replacement for the pipeline.

The in-game cause of the 0.5.0 "Y does nothing" report is not confirmed; these
changes deliberately cover both the overwritten and the never-registered cases
and make the next diagnosis data-driven.

## Extra action: direct `action`, not macro `/click` (0.9.4)

WoW 11.0.2 blocks a macro from `/click`ing another button via macrotext
(https://warcraft.wiki.gg/wiki/MACRO_click). The old `[extrabar]` prefix
`/click ExtraActionButton1` therefore stopped firing the eye-icon action even
when Y reached `CPEQButton`. 0.9.4 removed every `/click` line from macrotext:

- In the fallback state `CPEQButton` itself becomes
  `type='action'`, `action=<id>`. The id is resolved READ-ONLY:
  `ExtraActionButton1.action` (pcall) -> `CPAPI.ExtraActionButtonID` -> `217`.
- These are protected attributes, so they are written ONLY out of combat. In
  combat the addon sets `pending` and applies on `PLAYER_REGEN_ENABLED`.
- The PRE body increments a read-only `debugClicks` counter on every click, then
  returns immediately while `useAction` is set: it never overwrites
  `type`/`action`/`macrotext`/`step`. Only a present item/spell step macro
  switches the button back to `type='macro'`.
- `db.extra`: `auto` (default -- extra bar up, or no item/spell cast -> action;
  otherwise the item/spell macro), `on` (always action), `off` (no action branch).
- `/cpsmart status` and Diag report `fallback=extra-action(<id>)|item|spell|none`,
  `actionId` and `debugClicks`.

For `auto`, native extra-action presence is read from
`C_ActionBar.HasExtraActionBar` or global `HasExtraActionBar`, not from frame
visibility. When no candidate is active, `UPDATE_EXTRA_ACTIONBAR` refreshes
this fallback out of combat or schedules it for after combat. The secure
`[extrabar]` state driver controls PAD4 handoff independently.

## Auto candidates and command-only cycling (0.10.0)

AUTO and explicit cycling share quest discovery, but locality only ranks
eligible items. Exact current-map non-start POIs rank first, then confirmed
distances of at most `1000 * 1000` with `onContinent == true`, then other
valid same-continent distances. Without a valid distance or local POI, ties
preserve discovery order. Explicit `onContinent == false` suppresses locality
evidence and is diagnosed separately from unknown; neither prohibits use.
Duplicates retain the best association. An explicit `kind:id` survives
reordering; losing it returns to AUTO. A two-second out-of-combat timer
rechecks proximity while associated AUTO candidates exist, reusing the bag
snapshot. No per-frame discovery runs.

Bag discovery follows [Retail 12.1.5 (70961) ContainerDocumentation](https://github.com/Gethe/wow-ui-source/blob/ab5cb850a3f65e742959e379c4689353a2f4549f/Interface/AddOns/Blizzard_APIDocumentationGenerated/ContainerDocumentation.lua).
`GetContainerItemID(bag, slot)` identifies the owned item.
`GetContainerItemQuestInfo(bag, slot)` returns `isQuestItem`, nullable
`questID`, and `isActive`; it does not promise an association for every item.
Pinned Blizzard `ContainerFrameItemButtonMixin:UpdateQuestItem` uses a
quest ID with `isActive == false` to display the quest-start marker.
Require `isActive == true` and a quest ID confirmed by `C_QuestLog.IsOnQuest`, omit
completed bag-only quests, and reject conflicting bag-only IDs for a single
item. `isQuestItem` alone cannot identify the quest, and the item-use spell
does not provide a quest ID. Do not infer it from a different quest or from
EQB's item attribute. Bag/quest events and a successful `ITEM_DATA_LOAD_RESULT`
for a carried item invalidate the snapshot. Explicit `candidates` and `next`
(`cycle`) also invalidate it,
so late metadata can be retried without waiting for an event.
Only carried bags, including the reagent bag, are scanned.

ConsolePort's `Rings/Controller/Auto.lua` discovers usable things from the quest
log/watch list, zone abilities and the extra action. Y should reach any of them
without the player editing a macro, but a Y press must keep doing exactly what
it does today. The two needs are separated:

- **Discovery is read-only** and happens at load and on the precise refresh
  events (`QUEST_WATCH_LIST_CHANGED`, `QUEST_WATCH_UPDATE`,
  `QUEST_DATA_LOAD_RESULT`, `UNIT_QUEST_LOG_CHANGED`, `SPELLS_CHANGED`,
  `ACTIONBAR_SLOT_CHANGED`, `BAG_UPDATE_DELAYED`, `UPDATE_BINDINGS`,
  `UPDATE_EXTRA_ACTIONBAR`, `PLAYER_ENTERING_WORLD`, plus the existing
  `QUEST_LOG_UPDATE` and `ZONE_CHANGED*`). Quest items come from the full log **and** the watch list
  (watch index → `GetQuestIDForQuestWatchIndex` → `GetLogIndexForQuestID` →
  `GetQuestLogSpecialItemInfo(log index)`); the meta `questID` is kept. Zone
  abilities are dropped when `C_ActionBar.FindSpellActionButtons` shows they
  are already on the bar. The extra action follows `db.extra`. Dedupe is by
  `kind:id`; only non-quest candidates are capped at 8. `C_Item.IsUsableItem` is pcall-guarded: missing API or
  an error means unknown (manual-only); an explicit `false` drops native candidates
  and keeps bag candidates manual-only. Bag-only AUTO also requires
  `GetItemSpell` to return a valid use spell ID. The target-dependent exception
  is owned item `34772` for incomplete quest `11617` in the full log:
  it shares quest ranking and dedupe even without a native link or a valid target.
- **Storage is ours only:** `CPEQDB.candidates` (array) and
  `CPEQDB.candidateIndex` (1-based integer). No ConsolePort DB, binding or CVar
  write is added.
- **Cycling is command-only:** `/cpsmart next` (`/cpsmart cycle`) advances the
  saved index and stamps the candidate immediately. It never changes `db.mode`
  or `db.spell`; only the button's protected `mode` attribute is set to the
  candidate's kind, which is how PRE selects `macroSpellN` vs `macroItemN`.
  Item/spell candidates get plain `/cast` and `/use` bodies (11.0.2 blocks
  `/click` chaining); action candidates reuse the 0.9.4 `type='action'` path and
  keep `debugClicks`. Manual `spell`/`item`/`extra` commands clear the
  candidate selection and restore the configured mode.
- **In combat** the command only changes the saved index and sets `pending`;
  `PLAYER_REGEN_ENABLED` applies the stamp. A Y press never changes the index.

## Anchor default: cursor

SoftTip draws the crosshair at `CursorCenteredYPos`, so the game cursor and the
crosshair coincide; `[@cursor]` now matches what the player sees. Older saves
with `target` are migrated to `cursor` exactly once (`db.anchorMigrated`), then
`/cpeq anchor target` remains available as the manual offset workaround.

## Item mode resolution

1. Use the best eligible discovered quest item, unless the player explicitly
   selected a candidate. EQB load state is diagnostic only.
2. With no cast, follow the existing extra-action policy (`extra=auto` with
   no native extra action, or `extra=off`, leaves the key unclaimed).

No `/click ExtraQuestButton` or `/click ExtraActionButton1` line is stamped.

## Crossbar icon overlay

Slot discovery walks sources that actually exist on the client and records
which one answered (`slotSource=...`):

1. `consoleport` -- `ConsolePort:GetCurrentBindings()` read-only, parsing the
   `CLICK ConsolePortGamepadBar%dSlot%d:LeftButton` target for `PAD4`. This is
   **Camelot (Forever) only**: `Controller/GamepadActions.lua:1` returns on
   `if not CPAPI.IsCamelotVersion`, and `Model/Game/Actionbar.lua` fills its
   `Gamepad = { Format, Widget }` block only there, so Retail 12.1.x never
   creates those widgets.
2. `pad4` -- `GetBindingKey(bindParent/PAD4)` -> `GetBindingAction(key)` ->
   the frame the command targets: the `CLICK <frame>:` form, or the
   `Actionbar.lua:39-53` Action -> Widget name mapping (`ACTIONBUTTON%d` ->
   `ActionButton%d`, `EXTRAACTIONBUTTON1` -> `ExtraActionButton1`,
   `MULTIACTIONBAR%dBUTTON%d` -> the matching `MultiBar*Button%d`). The
   addon's own button and overlay are excluded as anchors.
3. `extra` -- `ExtraActionButton1`, the native extra action
   (`Actionbar.lua:39` maps `CPAPI.ExtraActionButtonID` to it).
4. `scan` -- `GetActionInfo` over the action slots looking for the extra
   action id, mapped to a widget name only for the bar ranges whose layout can
   be named positively (1-12 `ActionButton`, then eight slots per extra bar).

If no source resolves, it draws nothing and reports `iconSlot=missing
slotSource=none` rather than guessing -- the pre-0.11.2 hardcoded
`ConsolePortGamepadBar1Slot4` / `...2Slot4` fallback is gone with this, because
those frames do not exist on Retail. The overlay is an insecure frame anchored
to the discovered slot, so icon refreshes are deferred in combat.

Icon priority is `extra` (extra bar applies) then `spell` then `item`, matching
what the next Y press will do. The hover tooltip uses the shared Blizzard
`GameTooltip` (`SetItemByID` / `SetSpellByID`); no tooltip frame is created.
This is a display-only exception to the SoftTip ownership rule.

## CVars

Only two writes exist, both approved for targeting:
`GamePadCursorCenteredEmulation='1'` and `CursorCenteredYPos='0.675'`.
`/cpeq y <range>` can change the Y value while testing, which is a diagnostic
escape hatch, not the default path.

### External writers (0.11.3, P7)

ConsolePort writes the same pair from underneath us:
`Controller/Mouse.lua:396-400` `Mouse:SetEnabled(true)` forces
`GamePadCursorCenteredEmulation` to `0`, while `View/Cursors/Crosshair.lua:28`
and `SwingTimer.lua:133` place ConsolePort's own crosshair/reticle from
`CursorCenteredYPos`. With centered emulation off the cursor moves freely while
the crosshair stays at `0.675`, so the two point at **different units**.

That matters because `ConsolePort_SoftTip`'s `TooltipToken()` resolves the
tooltip (and therefore LT/RT soft targeting) with **mouseover first**.
mouseover-first is only sound while centered emulation is ON: the pinned cursor
then *is* the crosshair. While it is OFF, mouseover is not the unit under the
crosshair and the soft token has to be treated as the fallback -- a SoftTip-side
decision, recorded here but not implemented here (that file is out of scope).

So this addon registers `CVAR_UPDATE` on its existing event frame and, for
**its two approved keys only**, re-asserts the target value: different value ->
record `cvarDrift=<name>:<cur>-><want>` and write (in combat: `pending`,
flushed by `PLAYER_REGEN_ENABLED`), same value -> skip, any other CVar -> not
even read. A later `applyTargetingCVars()` pass that finds both values
agreeing clears the record. `/cpsmart status` and `/cpsmart cvars` print the
`cvarDrift=` line so a conflict is visible in the log.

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
The icon, tooltip and cooldown use the same applied payload; a missing texture
hides the overlay. In combat, extra-action hover uses the displayed applied
slot, not the live native slot. If PAD4 has already returned to the native bar
and the display is stale, the overlay leaves the native tooltip alone.

## Rejected ideas

- GSE style sequences: the client blocks the state reads they need during combat.
- Detecting targeting state: unavailable in a secure context.
- Polling `ExtraActionButton1:IsShown()` to swap protected attributes in combat:
  fails in combat; out-of-combat state selection + direct `type='action'` replaces it.
- Macro `/click` chaining to ExtraActionButton1 / ExtraQuestButton: blocked in
  11.0.2+ (https://warcraft.wiki.gg/wiki/MACRO_click); replaced by the secure
  `action` attribute on `CPEQButton`.
- Pre-stamping `cycleN` secure attributes and switching them from PRE: all
  attribute writes on a secure frame are blocked in combat, so a PRE-side
  switch cannot happen there either. The `pending` + `PLAYER_REGEN_ENABLED`
  deferral keeps the same safety without duplicated macro state.
- Advancing the candidate on each Y press: rejected because it would change
  what the existing single-key gesture does. Cycling stays command-only.
- Copying Forever UI wholesale: too much surface area for one button.

### Icon diagnostic API

`CPEQ.GetIconSnapshot()` returns a fresh live table of readable scalars. `slot` and `slotSource` identify the last slot resolution (retained when disabled); `anchor` and `anchorPoint` read the overlay’s actual first point even when hidden. A missing value means unavailable, not `false`. Shown, visible, strata, level and effective alpha are reported separately for the slot and overlay. `texture` reads the texture region, which can retain a texture while hidden. `hideReason` identifies the last refresh branch or the observed overlay visibility; it does not infer occlusion or prove that pixels are visible.

`candidate` is the indexed candidate; `candidateActive` is the selection flag; `appliedCandidate` is the last candidate stamped. `appliedItem`, `appliedSpell` and `appliedAction` read the secure attributes. `driver` is the last configured condition; `driverState` is the observed attribute. `bindingBase` and `bindingEffective` are client lookups without/with overrides, not proof of override ownership. The call neither refreshes nor saves anything.
