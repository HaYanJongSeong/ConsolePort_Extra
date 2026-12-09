# Agent notes: ConsolePort Extra (merged Smart + SoftTip + FishAssist)

One addon, folder `ConsolePort_SmartExtraButton` (unchanged so the installed
enable state carries over), toc Title **ConsolePort Extra**, version **0.12.1**.
Since 0.12.0 the former standalone addons are modules in one folder, loaded in
toc order: `ConsolePort_SmartExtraButton.lua` (Smart), `SoftTip.lua`,
`FishAssist.lua`. All three files receive the same `...` addon name
(`ConsolePort_SmartExtraButton`) and the same env table. BugFix
(`ConsolePort_BugFix`) stays a separate companion addon — do not merge it.

## Identity rules (0.12.0 merge)

- Folder/toc-file name stays exactly `ConsolePort_SmartExtraButton`; toc
  `Title` is `ConsolePort Extra`.
- Internal descriptors stay as they were per module — saved data and command
  families are continuous: Smart `CPEQ*` globals/frames, `/cpeq`+`/cpsmart`;
  SoftTip `CPSoftTip*`, `CPSoftTipFrame`/`CPSoftTipTooltip`, `/cpsofttip`;
  FishAssist `ConsolePortFishAssist*` frames, `/cpfish`.
- SavedVariables are unchanged: `CPEQDB` (per-character), `CPSoftTipDB`,
  `ConsolePort_FishAssistDB`. Never rename a frame/SV/slash/settings key in a
  merge — CP overlays reference `CPEQButton` by name and FishAssist's own
  secure snippet references `ConsolePortFishAssistCast` by name.
- Identity checks use the `...` addon name in every module (SoftTip and
  FishAssist previously hardcoded their old folder names; both now derive
  `ADDON_NAME` from `ADDON_NAME_ARG` with the merged folder as fallback).
  LinkEnv receives that same name in all three modules; each module still
  calls `define('<Head>', ...)` immediately before its own vars, so the
  shared CP Define head/main/sort state cannot cross-contaminate groups.
- Versions: Smart `_G.CPEQ.Version` = addon version (0.12.0, matched by the
  toc). SoftTip `VERSION` (0.6.9) and FishAssist `VERSION` (0.2.0) stay as
  per-module versions for their own status prints and public fields
  (`_G.CPSoftTip.Version`, FishAssist module return).
- SoftTip textures load from `assets/crosshairDefault.blp` /
  `assets/crosshairDefault-hit.blp` in this folder (byte-identical to the old
  SoftTip folder copies). Do not point them at the old folder.

## Modules

### Smart (`ConsolePort_SmartExtraButton.lua`)

- Owns secure button `CPEQButton`: quest item / assigned spell / native extra
  action two-press sequence (type='action' fallback, no macro `/click`
  chaining since 11.0.2), auto candidates (`/cpsmart next`, command-only),
  secure-snippet borrowed key (`db.bindParent`, PAD4 default), shared
  crosshair via `CPSoftTip` API, crossbar Y icon overlay (ConsolePort bar
  seam presentation included in the merged base).
- The addon writes NO SAVED key bindings (`db.bindMode` forced `off`); only
  the ATTRIBUTE_HANDLER snippet may claim/release the borrowed key
  (Layers OVERRIDE or frame-local priority).
- Only two CVars may be written (`GamePadCursorCenteredEmulation='1'`,
  `CursorCenteredYPos='0.675'`), re-asserted on drift; crosshair Y adjustment
  is slash-only (`/cpeq y`), never a setting.
- Global macros `CPEQ_Y`/`CPEQ_Clear` auto-created only when absent.
- Native CP settings (Smart group, keys `Smart*`): legacy CPEQDB keys seed
  once, registry is source of truth afterwards, CPEQDB fields are the cache.
  Callbacks apply through the existing `set*` functions only; slash writes
  through. Excluded: bindMode/bind/prevPad4, candidates, anchorMigrated.
- Master toggle (0.12.1): `SmartEnabled` Bool (CP + `/cpsmart on|off`).
  Off = cleared payload + hidden button via the stampCurrent/
  applyFallbackState gates (pending in combat); it never rewrites
  `SmartExtra`, so re-enable restores prior behavior. SoftTip's module
  toggle is `SoftTipVisible` (panel label "Enabled"); FishAssist's is
  `FishEnabled`.

### SoftTip (`SoftTip.lua`)

- Owns the shared crosshair frame (`CPSoftTipFrame`, reference-counted claims
  by owner key; Smart claims with key `ConsolePort_SmartExtraButton`, SoftTip
  itself with `ConsolePort_SoftTip`) and the soft-target tooltip
  (`CPSoftTipTooltip`). Public API on `_G.CPSoftTip` (the env table):
  `Crosshair`/`Art`/`Tooltip` frames, `AcquireCrosshair`/`ReleaseCrosshair`,
  `SetCrosshairState`, `GetCrosshairAnchor`, `TooltipToken`, `AimToken`.
  Do not touch other `CPSoftTip` fields from Smart.
- Native CP settings (SoftTip group, keys `SoftTip*`): `CPSoftTipDB` remains
  the store without CP; with CP the registry seeds once from legacy keys
  actually present and is kept in sync by slash/callbacks.
- No bindings or action-bar changes. Soft-target CVar diagnostics are
  read-only except the documented restore path (`/cpsofttip cvars off`).

### FishAssist (`FishAssist.lua`)

- Dormant except during a manual fishing channel (+ short recast window):
  sound lease, bobber camera framing/zoom, PAD3 secure-snippet routing to
  the native interact or the cast button (`ConsolePortFishAssistCast`,
  type='macro' "/cast Fishing"). No synthetic keystrokes, no saved bindings.
- Native CP settings (FishAssist group, keys `Fish*`): own-SV legacy values
  seed the registry once; settings live in a cache (SV holds log/learned IDs
  only); slash writes through. Without CP the addon works from defaults
  (merged toc still requires ConsolePort).
- Fishing spell 131476 plus dynamically learned IDs persisted in its SV.

## Hard constraints (all modules)

- Secure templates/handlers are load-bearing (Smart:
  SecureAction+HandlerBase+HandlerState+HandlerAttribute; FishAssist owner
  SecureHandlerState-based snippet). Do not drop handler templates.
- State advancement is unconditional per press (no SpellIsTargeting reads).
- Protected attribute writes are out-of-combat only; in combat use each
  module's existing pending mechanism (Smart `pending`/`pendingBind`, etc.).
- Never reintroduce global binding-write APIs (`SetBinding*`, `SaveBindings`,
  `SetOverrideBindingClick`, `ClearOverrideBindings`, hooks on them).
- CP settings writes: only each module's own registered keys, via
  AddVariables + the db callable + RegisterSafeCallback/ RegisterCallback.
  No other `ConsolePortSettings` key is touched by any module.
- Each file is its own Lua chunk (own 200-local budget). Smart's chunk is at
  the limit: bundle new module state into the existing `cp`/`anchorDiag`
  tables or a `do…end` block instead of adding top-level locals.
- Old standalone folders `ConsolePort_SoftTip` / `ConsolePort_FishAssist`
  must be disabled before/with deployment (parent handles); running both
  copies collides on frame names and SV globals.

## Layout

| Path | Purpose |
|---|---|
| `ConsolePort_SmartExtraButton.lua` | Smart module |
| `SoftTip.lua` | SoftTip module |
| `FishAssist.lua` | FishAssist module |
| `ConsolePort_SmartExtraButton.toc` | Title "ConsolePort Extra", SVs, deps, load order |
| `Bindings.xml` | Smart "next candidate" keybinding label |
| `assets/crosshairDefault*.blp` | Shared crosshair art (Smart own mode + SoftTip) |
| `tests/smart-extra-button.lua` | Smart suite (seam-aware expectations) |
| `tests/soft-tip.lua` | SoftTip suite |
| `tests/fish-assist.lua` | FishAssist suite |
| `tests/test-merged-load.lua` | All-three-modules-in-one-env load test |
| `tests/test-next-binding.py` | Bindings.xml body check |

## Dev loop

1. Edit the module file(s).
2. `luajit -b <each lua> /dev/null` (LuaJIT is the runner on Miriam).
3. `luajit tests/smart-extra-button.lua` — merged-build floor:
   `passed=967 failed=0 scenarios=212` (canonical-only was 957; seam-guarded
   blocks skip by design when the seam is present).
4. `luajit tests/soft-tip.lua` — floor `167 passed, 0 failed`.
5. `luajit tests/fish-assist.lua` — floor `passed=335 failed=0 scenarios=74`.
6. `luajit tests/test-merged-load.lua` — floor `passed=55 failed=0`.
7. `python3 tests/test-next-binding.py`.

### Release checklist

1. Match toc/Lua versions per module policy above; changelog entry; suites
   green with `failed=0`; review the diff; keep hidden backups out of Git.
2. Deploy only runtime files: toc, the three luas, `assets/`, `Bindings.xml`.
   Disable old `ConsolePort_SoftTip` and `ConsolePort_FishAssist` folders
   (parent-approved step) — do not delete them without explicit approval.
3. In game: `/cpsmart status`, `/cpsofttip status`, `/cpfish status`; smoke
   Y press, PAD4 handoff, crosshair share, fishing cast→splash→loot→recast.

## Deploy script

`scripts/deploy.sh` (Smart-era script) checks/tests/copies runtime files and
warns about leftover old folders. Update it to include SoftTip.lua,
FishAssist.lua and the old-folder disable warnings when deploying 0.12.0.

## Language

Source comments are Korean with English identifiers (per module file).
Commit messages are English.
