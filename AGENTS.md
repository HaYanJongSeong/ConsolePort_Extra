# Agent notes: ConsolePort_SmartExtraButton

ConsolePort child addon. One gamepad button (Y = `PAD4`) runs a two step
sequence: quest item use, or a user chosen ground/AoE spell. Since 0.9.4 it
runs the native extra action DIRECTLY as a protected `type='action'` on
`CPEQButton` -- macro `/click` chaining is blocked in WoW 11.0.2+
   (https://warcraft.wiki.gg/wiki/MACRO_click). 0.10.0 adds read-only auto candidate discovery with command-only cycling (`/cpsmart next` / `cycle`). 0.11.0 borrows ExtraQuestButton's verified secure-snippet pattern to fix Y (PAD4) (see below). Current version: **0.11.22**. 0.11.22 registers the Smart settings natively in ConsolePort (Smart group; FishAssist pilot pattern): legacy CPEQDB keys actually present seed the registry once (raw `ConsolePortSettings` presence check, `db.cpSettingsSeeded`), after which the CP registry (account-wide `ConsolePortSettings` unless the user enabled CP character settings) is the source of truth and the CPEQDB fields are the cache. CP callbacks and slash write-through both go through the existing `set*` apply functions (combat `pending`/`pendingBind` semantics unchanged); callbacks never stamp secure attributes directly. Excluded: `bindMode`/`bind`/`prevPad4` (forced off), candidates (dynamic), `anchorMigrated` (internal), crosshair Y CVar (slash `/cpeq y` only). The `SmartSpell` String datapoint is a core Field with a plain EditBox Config widget (verified in the installed CP/Config sources: no `ConsolePortKeyboard` dependency), so it is registered visible; empty is a no-op and `/cpeq spell` remains the authoritative command. Without ConsolePort/`AddVariables` everything still runs from CPEQDB unchanged.
Macros are auto-created; the player assigns them to
slots in the game's own UI (매크로는 자동 생성, 바인딩은 사용자가 게임 UI에서
슬롯에 지정). No SAVED key binding is ever written by the addon.

## Naming rule

- Folder, files, toc `Title`: exactly `ConsolePort_SmartExtraButton`.
- Internal descriptors stay `CPEQ` on purpose: `CPEQ*` globals/frames,
  `CPEQDB` SavedVariables, `/cpeq`. Saved data and the command family are
  continuous across the rename; the folder/file name is the addon identity and
  `CPEQ` is only the internal prefix.
- The previous name was `ConsolePort_ExtraQuestButton`; the rename used `git mv`
  so history is kept. Do not reintroduce the old name in new files.

## What it does

- Owns a secure button `CPEQButton`. **The addon writes NO SAVED key bindings.**
  0.8.0 used the binding-write APIs and a gamepad override; that fought
  ConsolePort's gamepad binding rewrite and the in-game binding set was reset
  on a force-close. Since 0.9.0:
  - `db.bindMode` is always `off`, forced on load; a stale `bind`/`alt` is
    normalized and `db.prevPad4` is deleted, so an old save cannot resurrect
    writes. Since 0.11.0 `off` means "no SAVED binding is written"; the key is
    borrowed at runtime by the secure snippet instead.
  - **0.11.0 secure snippet (pattern borrowed from ExtraQuestButton,
    `ExtraQuestButton/addon.lua:23-58` / `:97-130` / `:234-246`):**
    - `ATTRIBUTE_HANDLER` is stamped into the button's `_onattributechanged`.
      It only executes because the button template now carries
      `SecureHandlerStateTemplate, SecureHandlerAttributeTemplate` as well:
      `SecureActionButtonTemplate,SecureHandlerBaseTemplate,SecureHandlerStateTemplate,SecureHandlerAttributeTemplate`.
    - While SHOWN it borrows only the configured key, and only if
      `GetBindingKey(bindingParent)` lists that key. ConsolePort 3.3.20 uses
      its secure Layers `Claim` at `OVERRIDE` (below `NAV`/`MODAL`); older
      versions use `self:SetBindingClick(true, configured, self, 'LeftButton')`.
    - While HIDDEN, or before replacing the handler, release the claim (or
      clear the frame-local override) in secure context.
    - `db.bindParent` picks the borrowed key: `'PAD4'` (default) |
      `'ALT-PAD4'` | `'off'` (snippet disabled). `bindingParent` is that key
      translated to the binding COMMAND it currently runs via the read-only
      `GetBindingAction`. The `EXTRAACTIONBUTTON1` fallback also requires a
      reverse lookup containing the configured key.
    - State driver `RegisterStateDriver(button, 'visible', ...)`:
      `'[extrabar][petbattle] hide; show'` when `db.bindParent == 'PAD4'`,
      otherwise `'[petbattle] hide; show'`. So while the extra action bar (or
      a pet battle) is up the button hides and PAD4 goes back to the native
      extra action, which then handles the press itself.
    - In combat `updateBinding()` sets `pendingBind` and
      `PLAYER_REGEN_ENABLED` applies it (the ExtraQuestButton
      `addon:DeferMethod(self, 'UpdateBinding')` defer pattern).
    - The quest item / assigned spell is mirrored as DIRECT secure attributes
      `item = 'item:<id>'` and `spell = <spellID>` (ExtraQuestButton
      `UpdateAttributes`). With neither, both are nil and the snippet hides the
      button. No `/click ExtraActionButton1` chain is ever emitted.
    - `type='macro'` + `macroItem1/2` / `macroSpell1/2` still own the actual
      execution (the two-step press) and `type='action'` still owns the extra
      action fallback; the attributes above are the snippet's show/hide signal
      and the direct action values, not a replacement for the macro pipeline.
  - The player may still bind Y (PAD4) (or any key) in-game to
    `/click CPEQButton`.
  - `/cpsmart bind` prints `GetBindingAction('PAD4')`,
    `GetBindingAction('ALT-PAD4')`, `bindMode`, `bindParent`, the resolved
    `bindingCommand`, the active `driver` and the button name. With an argument
    (`pad4|alt|off`) it only changes `db.bindParent`; no saved binding is ever
    touched.
  - Never reintroduce the GLOBAL `SetBinding*`, `SaveBindings`, `GetCurrentBindingSet`,
    `ClearOverrideBindings` or `SetOverrideBindingClick`, and never install a
    binding re-apply hook. Only the secure snippet may call ConsolePort
    Layers `Claim`/`Release` or the restricted frame binding methods. AB1
    rejects global calls; AB8 exercises the snippet and, with
    `CONSOLEPORT_LAYERS` set, the installed ConsolePort routing code.
- **Global macros (0.9.1):** instead of binding keys, the addon creates two
  global macros at load ONLY when `GetMacroIndexByName(name) == 0`:
  `CPEQ_Y` (`INV_Misc_QuestionMark`, `/click CPEQButton`) and `CPEQ_Clear`
  (`Spell_Shadow_MindBlink`, `/cleartarget`). `CreateMacro(name, icon, body,
  false)` is pcall-guarded; one chat warning on failure, no retry loop/timer.
  An existing macro is NEVER edited (user icon/body preserved). Macros are
  auto-created; the player assigns them to Y (PAD4), B (PAD2) or any slot in
  the game UI (매크로는 자동 생성, 바인딩은 사용자가 게임 UI에서 슬롯에 지정).
  `/cpsmart status` prints `CPEQ_Y=created|exists|failed` and
  `CPEQ_Clear=...`; `/cpsmart macros` is a read-only name/icon/body summary.
  The macro code calls no binding API and no `SetCVar`.
- The button registers `LeftButtonUp` only (no down/up double click). It stays
  `Enable()`d. Since 0.11.0 the ATTRIBUTE_HANDLER snippet owns show/hide: a
  visible button holds the borrowed key, a hidden one releases it, so hiding is
  now a deliberate state. When the snippet is off (`/cpsmart bind off`) the
  button is kept `Show()`n as before. `SetAlpha(0)` is never used.
- Press 1 cast mode (`db.castmode`, default `soft`): `soft` auto-casts at the
  manual hostile target, then the soft enemy target, then the soft interact
  target, then a bare `/cast` that enters the game's own targeting mode. The
  manual target line is first and skipped when the target is not harmful, so a
  manual (RT) target is never cleared or replaced. No `/target`/`/cleartarget`/
  `/targetenemy`/`/startattack`. `aim` keeps the old single-line targeting start.
  Press 2 is unchanged (`/stopspelltarget` + `[@cursor]`, or `[@target]`).
  Switch with `/cpsmart castmode soft|aim`; changing it re-stamps `macro1`, so
  it is out of combat only (in combat: persist + `pending`).
- **0.9.4 extra action:** NO `/click` in macrotext (11.0.2 blocks macro-to-button
  chaining: https://warcraft.wiki.gg/wiki/MACRO_click). In the fallback state
  `CPEQButton` sets protected `type='action'` and `action=<id>` (read read-only
  from `ExtraActionButton1.action` -> `CPAPI.ExtraActionButtonID` -> 217), out
  of combat only; in combat set `pending`, apply on regen. PRE skips
  type/macrotext/step while `useAction` is set. `db.extra`: `auto` (default,
  extra bar up or no cast -> action; else item/spell macro), `on` (always
  action), `off` (no action branch).
- **0.10.0 auto candidates:** `collectCandidates()` reads the full quest log
  and watch list (`GetNumQuestWatches` / `GetQuestIDForQuestWatchIndex` →
  `GetLogIndexForQuestID` → `GetQuestLogSpecialItemInfo(index)`), the world
  quest watch list (`GetNumWorldQuestWatches` /
  `GetQuestIDForWorldQuestWatchIndex`, same item path; both APIs checked with
  `type(...) == 'function'` so a client without them is skipped silently),
  `C_ZoneAbility.GetActiveAbilities()` minus spells already found by
  `C_ActionBar.FindSpellActionButtons`, and the extra action (respecting
  `db.extra`). Dedupe on `kind:id`, cap non-quest candidates at 8. Store
  ONLY in our `CPEQDB.candidates` / `CPEQDB.candidateIndex`. `/cpsmart next`
  (alias `cycle`) advances the index and stamps immediately out of combat;
  in combat persist the index + `pending`, apply on `PLAYER_REGEN_ENABLED`.
  **Never advance on a Y press.** `db.mode` is never written by cycling; only
  the button's protected `mode` attribute changes so PRE picks `/cast` or
  `/use` for spell/item candidates. Action candidates reuse `type='action'`
  and keep `debugClicks`. Manual `spell`/`item`/`extra` commands take over.
  New refresh events: `QUEST_WATCH_LIST_CHANGED`, `QUEST_WATCH_UPDATE`,
  `QUEST_DATA_LOAD_RESULT`, `UNIT_QUEST_LOG_CHANGED`, `SPELLS_CHANGED`,
  `ACTIONBAR_SLOT_CHANGED`, `BAG_UPDATE_DELAYED`, `UPDATE_BINDINGS`,
  `CVAR_UPDATE` (0.11.3, the two approved CVars only),
  `UPDATE_EXTRA_ACTIONBAR`, `PLAYER_ENTERING_WORLD` (plus existing
  `QUEST_LOG_UPDATE`). `/cpsmart candidates` prints the list; `status` prints
  `candidates=<n>` / `candidate=<key>` / `candidateActive=yes|no`.
- PRE increments read-only `debugClicks` on every click; report via
  `/script print(CPEQButton:GetAttribute("debugClicks"))` and in
  status/Diag. It must never affect behaviour.
- **0.11.21:** Carried quest-marked items without a quest ID can become a
  fallback after verified quest items once a use spell is confirmed. Never
  infer a quest ID from the marker or request data for known exclusions.
- **0.11.20:** Request cold data for verified active carried quest items,
  at most once while each request is pending. Successful loads follow the
  existing `ITEM_DATA_LOAD_RESULT` path; apply after combat if locked down.
- **0.11.19:** Do not gate candidates or AUTO on `C_Item.IsUsableItem`.
  Native special items are evidence of a use action; bag-only items need a
  verified active quest association and a positive use spell ID. Do not infer
  absent quest IDs or use spells.
- **0.11.18:** Locality only ranks eligible AUTO quest items: exact current-map
  objective, confirmed nearby, valid distance, then stable discovery order.
  A confirmed off-continent result is not unknown and has no distance rank.
  Carried items require a verified active quest association and positive
  usability and use spell; absent quest IDs are not inferred.
- **0.11.17:** Successful `ITEM_DATA_LOAD_RESULT` for a carried item invalidates
  the bag cache. A positive active quest ID does not require `isQuestItem`;
  bag-only discovery still requires an incomplete quest and bag-only AUTO
  requires positive usability and an item-use spell in addition to locality.
- **0.11.16:** Explicit `candidates` and `next`/`cycle` commands rescan
  carried bags even without a new inventory or quest event. The proximity
  timer still reuses the cached snapshot.
- **0.11.15:** Scan carried bags on bag/quest events. Require a reliable
  active quest ID from container metadata; never infer missing IDs or use an
  EQB item attribute as a fallback. Preserve the known `34772` → `11617`
  mapping. AUTO requires an exact current-map non-start POI or same-continent
  distance ≤1,000 yards. A 2-second out-of-combat timer reuses cached bags.
  Far/unknown candidates are manual-only. With no eligible item, spell or
  active extra action, AUTO leaves Y unclaimed. No `/click` chain is stamped.
- **0.9.3:** global macros whose body is EXACTLY a pre-`#showtooltip` legacy
  body (`/click CPEQButton` or `/cleartarget`) are upgraded in place with
  `EditMacro(index, name, icon, body, 1, 1)` out of combat only. Any other
  body is a player edit and is never overwritten; a failed edit posts one
  warning and is not retried.
- **0.9.2:** the quest-log scan adopts ExtraQuestButton's questID→logIndex
  conversion. `GetQuestLogSpecialItemInfo` receives a LOG INDEX, never a
  questID: prefer `C_QuestLog.GetInfo(i).questLogIndex`, otherwise
  `C_QuestLog.GetLogIndexForQuestID(questID)` with the
  `GetQuestLogIndexForQuestID` fallback, then the iteration index. The global
  `GetQuestLogSpecialItemInfo(i)` fallback stays index-based. Use the native
  `showWhenComplete` flag; do not copy EQB's completion correction tables.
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
   Previous release floor (0.11.22): `passed=957 failed=0 scenarios=209`.
   Record the new total; keep `failed=0` and never shrink coverage.

### Per-release checklist

1. Match the Lua and TOC version, add the changelog entry, and pass the checks
   above. Review the release diff; keep hidden backups out of Git and packages.
2. With release approval, commit the reviewed changes and use only the private
   GitHub repo `HaYanJongSeong/ConsolePort_SmartExtraButton`. Verify its visibility
   is private and `origin` points to it before pushing. Tag the release commit
   `vX.Y.Z` and create the matching GitHub release there with the changelog notes.
3. With deployment approval, install the same release on **Miriam and Steam
   Deck**. On Miriam use `scripts/deploy.sh` for the default install at
   `/home/Miriam/ShareDrive/Games/World of Warcraft/_retail_/Interface/AddOns/ConsolePort_SmartExtraButton/`.
   On Deck confirm the active Retail `Interface/AddOns` path before installing.
   Deploy only the runtime Lua, TOC and `assets/`; compare installed SHA-256s
   against the release files on both devices.
4. On both devices, reload WoW and check `/cpsmart status`, then smoke-test Y on
   release, PAD4 handoff when a real extra action appears, pet battle handoff,
   and `bind alt|off` (including manual click with `off`). Record the tag/commit,
   hash checks, and in-game result for each device; mark untested checks pending.
   An offline pass or a matching hash alone is not an in-game pass.

## Diagnostics (chat only)

Diagnostic recording moved to the separate `ConsolePort_BugFix` addon
(`CPBugFixDB.diag`); this addon no longer writes `CPEQDB.diag`. `/cpsmart
status`, `/cpsmart diag` and `/cpsmart bind` print to chat only and never
write a file. The snapshot never changes the target, bindings, macros, CVars
or ConsolePort settings.

## Hard constraints

- The button is secure:
  `SecureActionButtonTemplate,SecureHandlerBaseTemplate,SecureHandlerStateTemplate,SecureHandlerAttributeTemplate`
  plus `SecureHandlerWrapScript(button, 'OnClick', header, PRE)`. A plain
  `_onclick` attribute is never called on this template. The two handler
  templates are what make `RegisterStateDriver(... 'visible' ...)` and the
  `_onattributechanged` ATTRIBUTE_HANDLER snippet execute; do not drop them.
- State must advance unconditionally 1 to 2 to 1. `SpellIsTargeting()` is not
  readable in a secure context, so cooldown, resource and buff branching is
  impossible.
- Extra action is a protected `type='action'` on `CPEQButton` (0.9.4+); never a
  `/click` macro chain (blocked in 11.0.2+, https://warcraft.wiki.gg/wiki/MACRO_click).
  Protected writes happen out of combat only (`pending` in combat). `auto` is
  the default; `on` always uses the action; `off` has no action branch.
  `debugClicks` is a read-only PRE counter, never a behaviour input.
- Bindings (0.11.0): the ONLY binding calls allowed anywhere in this source are
  the frame methods inside the ATTRIBUTE_HANDLER snippet --
  `self:SetBindingClick(index, key, self, 'LeftButton')` and
  `self:ClearBindings()`. The GLOBAL `SetBinding`, `SetBindingClick`,
  `SaveBindings`, `GetCurrentBindingSet`, `SetOverrideBindingClick`,
  `SetOverrideBinding` and `ClearOverrideBindings` must stay absent, and no
  `hooksecurefunc` on any of them. `db.bindMode` stays `off`; `db.bindParent`
  is our own SavedVariables key and nothing else. Never edit
  `bindings-cache.wtf` or any ConsolePort/CVar setting.
- Default anchor is `cursor` because SoftTip draws the crosshair at
  `CursorCenteredYPos`. A stored `target` is migrated to `cursor` once
  (`db.anchorMigrated`); `target` remains a manual option.
- Only two CVars may be written, both targeting related:
  `GamePadCursorCenteredEmulation='1'` and `CursorCenteredYPos='0.675'`.
  Everything else is read only.
  - **0.11.3 (P7) CVar conflict:** ConsolePort's `Mouse:SetEnabled(true)`
    (`Controller/Mouse.lua:396-400`) forces `GamePadCursorCenteredEmulation`
    back to `0`, while its crosshair/reticle and SoftTip's reticle are placed
    from `CursorCenteredYPos`. With centered emulation OFF the cursor moves
    freely while the crosshair stays at `0.675`, so the two point at different
    units -- and SoftTip's `TooltipToken()` (mouseover first) then resolves
    LT/RT targeting against a unit the crosshair is not on. **mouseover-first
    is only sound while centered emulation is ON**; while it is off the soft
    token is the fallback (SoftTip owns that decision; its file is off limits).
  - `CVAR_UPDATE` is registered on the existing event frame and re-asserts
    ONLY the two approved keys: different value -> record
    `cvarDrift=<name>:<cur>-><want>` and write our value (combat: `pending`,
    flushed on `PLAYER_REGEN_ENABLED`); same value -> skip; any other CVar ->
    not even read. A full agreeing `applyTargetingCVars` pass clears the
    record. Never widen the approved pair. Since 0.11.22 the ONLY other
  ConsolePort writes are our own registered `Smart*` settings through the
  public registry (`AddVariables` + `db('Settings/<var>', value)` +
  `RegisterSafeCallback`); no other `ConsolePortSettings` key is touched.
  CPAPI *methods* used: `LinkEnv` only (plus the read-only
  `ExtraActionButtonID` constant and the `GetData` fallback when LinkEnv is
  unavailable). The other ConsolePort call is the read-only
  `ConsolePort:GetCurrentBindings()` used to find the icon slot.
- Press-1 `soft` mode must never emit a target-changing command. `[@target,harm,
  exists,nodead]` is skipped (not the target cleared) when the manual target is
  friendly/non-harmful.
- Never write `CPSEBDB`; on first load it is inherited into `CPEQDB` and the old
  global is dropped.
- Icons follow the applied secure payload, never a texture-based fallback to
  another payload. Extra tooltips keep the displayed action slot unless PAD4
  has returned to the native bar and that display is stale. In `auto`, extra-action presence
  comes from `C_ActionBar.HasExtraActionBar` or global `HasExtraActionBar`, not
  frame visibility. `UPDATE_EXTRA_ACTIONBAR` restamps the fallback when no
  candidate is active, deferred in combat. Secure `[extrabar]` controls PAD4
  handoff independently.
  Slot discovery (0.11.2, P6) walks sources that actually exist, in order:
  ConsolePort gamepad-bar bindings (Camelot only -- `GamepadActions.lua`
  returns on the `IsCamelotVersion` guard, so Retail has no
  `ConsolePortGamepadBar*Slot*` frames; the old hardcoded fallback list is
  removed) -> the `GetBindingKey`/`GetBindingAction` command behind PAD4
  (`CLICK <frame>:` or the `Actionbar.lua` Action->Widget name) ->
  `ExtraActionButton1` -> a `GetActionInfo` slot scan for the extra action id.
  `status`/`GetIconState()` report the source as
  `slotSource=consoleport|pad4|extra|scan|none`. If no source resolves, draw
  nothing and report `iconSlot=missing`. Never guess a slot.
- No new tooltip frame. The icon overlay may show Blizzard's existing global
  `GameTooltip` on hover; that is an intentional display exception to the
  SoftTip ownership rule. `ConsolePort_SoftTip` (or ConsolePort's targeting
  module) owns the target tooltip.
- Secret values in 12.x: read defensively, never compare secret strings.

## Known state

- Tests cover logic only; in-game verification is manual. Auto candidate
  discovery (watch/zone/action sources) and post-cycle Y behavior are
  unverified in game.
- A PRE `cycleN` switch was intentionally NOT added: secure attribute writes
  are blocked in combat, so pre-stamping cycle slots brings no in-combat
  benefit; the `pending` + regen pattern gives the same safety.
- Crossbar slot names/layout can differ between ConsolePort versions, so the
  icon overlay is unverified in game and silently absent when slot discovery
  fails.
- In-combat icon refresh is deferred to `PLAYER_REGEN_ENABLED`.
- In-game symptom on 0.7.2: Y does nothing while the crossbar icon updates, and
  `GetBindingAction('PAD4')` still returned `EXTRAACTIONBUTTON1`. 0.8.0 tried a
  real `PAD4` binding, but that write conflicted with ConsolePort and reset the
  live binding set on force-close. 0.9.0 therefore removes all binding writes.
  0.11.0 answers the same symptom with the ExtraQuestButton pattern: the secure
  snippet borrows the key while the button is shown and releases it while it is
  hidden, so nothing is ever written to the saved binding set. Whether
  `GetBindingAction('PAD4')` is `EXTRAACTIONBUTTON1` or a ConsolePort crossbar
  `CLICK ...` command is what decides which command `bindingParent` resolves to;
  `/cpsmart bind` reports the live answer (`bindingCommand=`).
- **0.11.0 unverified in game:** (a) whether PAD4 really clicks `CPEQButton`
  through `self:SetBindingClick`, (b) whether PAD4 really returns to
  `EXTRAACTIONBUTTON1` while the extra action bar is up, (c) pet-battle hiding,
  (d) `db.bindParent` `alt` / `off`, (e) the exact meaning of the first
  `SetBindingClick` argument -- ExtraQuestButton passes an index (`1`, `2`)
  while AzerPad passes `true`; both forms are in shipped addons, this one uses
  the ExtraQuestButton form as specified.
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
