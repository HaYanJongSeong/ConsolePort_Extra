# Agent notes: ConsolePort Extra (merged Smart + SoftTip + FishAssist)

One addon, folder `ConsolePort_SmartExtraButton` (unchanged so the installed
enable state carries over), toc Title **ConsolePort Extra**, version **0.13.18**.
Since 0.12.0 the former standalone addons are modules in one folder; since
0.13.0 the Smart module is split by feature seam and SoftTip is merged into
the Crosshair module. Toc load order: `Core.lua`, `Candidates.lua`,
`Actions.lua`, `Presentation.lua`, `Crosshair.lua`, `FishAssist.lua`.
Cross-module calls go through `ns.<Module>.<fn>` resolved at call time
(global `ConsolePortExtraSmartNS` created by Core; shared mutable state on
`ns.S`, the CPEQDB table at `ns.S.db`). All three files receive the same `...` addon name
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
- Versions: Smart `_G.CPEQ.Version` = addon version (0.13.18, matched by the
  toc). SoftTip `VERSION` (0.6.10) and FishAssist `VERSION` (0.2.2) stay as
  per-module versions for their own status prints and public fields
  (`_G.CPSoftTip.Version`, FishAssist module return).
- SoftTip textures load from `assets/crosshairDefault.blp` /
  `assets/crosshairDefault-hit.blp` in this folder (byte-identical to the old
  SoftTip folder copies). Do not point them at the old folder.

## Modules

### Smart (Core/Candidates/Actions/Presentation.lua)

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
- Quest-item toggle (0.13.0): `SmartQuestItems` Bool (default on) gates
  candidate selection entry points only (bestAutoItem/stampCandidate);
  stored candidates and.db spell/extra paths untouched.
  Off = cleared payload + hidden button via the stampCurrent/
  applyFallbackState gates (pending in combat); it never rewrites
  `SmartExtra`, so re-enable restores prior behavior. SoftTip's module
  toggle is `SoftTipVisible` (panel label "Enabled"); FishAssist's is
  `FishEnabled`.

### Crosshair — merged SoftTip + Smart xhair (`Crosshair.lua`)

- Owns the shared crosshair frame (`CPSoftTipFrame`, reference-counted claims
  by owner key; Smart claims with key `ConsolePort_SmartExtraButton`, the
  SoftTip side itself with `ConsolePort_SoftTip`) and the soft-target tooltip
  (`CPSoftTipTooltip`). Public API on `_G.CPSoftTip` (the shared env/ns table):
  `Crosshair`/`Art`/`Tooltip` frames, `AcquireCrosshair`/`ReleaseCrosshair`,
  `SetCrosshairState`, `GetCrosshairAnchor`, `TooltipToken`, `AimToken`.
  Smart no longer late-adopts an external SoftTip: Core's init mounts this
  same-module crosshair directly. Effective visibility also requires
  SmartXhair (enforced in ApplyVisibility).
- Settings (0.13.2: no CP registration for SoftTip): `CPSoftTipDB` is the only
  store; slash writes go through applySettingValue into the SV-backed db.
- No bindings or action-bar changes. Soft-target CVar diagnostics are
  read-only except the documented restore path (`/cpsofttip cvars off`).

### FishAssist (`FishAssist.lua`)

- X(PAD3)는 기본 상호작용(`INTERACTTARGET`)이다. 일반 낚시(`131476` 등)가
  끝나면 낚싯대를 장착한 상태에서 60초 동안 다음 X 한 번만 보안 버튼
  `ConsolePortFishAssistCast`로 보낸다. `PostClick`이 실패한 시전도 소비한다.
- 대양의 소용돌이의 공허 구멍 낚시(`1224771`)는 회수와 다음 던지기 모두
  상호작용이다. 시작 또는 종료에서 주문이 확인되면 재투척 창을 열지 않는다.
  늦은 `LOOT_CLOSED`로도 재무장하지 않는다. 지역이나 찌 GUID로 판별하지 않는다.
  `UnitChannelInfo`의 주문 ID는 8번째 반환값이다. 저장된 바인딩 변경·입력 합성 금지.
- `camera`는 찌 방향 수평 회전만 담당한다. 거리 조회·자동 확대·자동 복원은 하지
  않는다. 좌표가 없으면 회전도 생략한다. 낚시 중 수동으로 바꾼 거리를 유지한다.
- 설정과 학습 ID는 `ConsolePort_FishAssistDB`에 저장한다. `FishReelVolume`과
  `FishAutoArm`만 스마트 그룹과 동기화한다. 음량 보정과 릴 소리(3407)는 별개다.
  `LOOT_READY` 또는 지연된 `LOOT_CLOSED`에서 릴 소리를 한 번만 재생한다.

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
- Each file is its own Lua chunk (own 200-local budget). Keep shared mutable
  state on `ns.S` (not new top-level locals in Core) and cross-module calls
  through `ns.<Module>.<fn>` at call time.
- Old standalone folders `ConsolePort_SoftTip` / `ConsolePort_FishAssist`
  must be disabled before/with deployment (parent handles); running both
  copies collides on frame names and SV globals.

## Layout

| Path | Purpose |
|---|---|
| `Core.lua` | Smart core: bootstrap/shared state, db cache, macros, CVar guard, diagnostics, CP glue, slash root, events |
| `Candidates.lua` | Smart candidate discovery/ranking/cycling |
| `Actions.lua` | Smart macro stamping, castmode/anchor, bindParent, extra handoff, SmartEnabled/SmartQuestItems gates |
| `Presentation.lua` | CPEQButton frames, payload provider/readers, refreshIcon, seam client, mount queue, icon overlay |
| `Crosshair.lua` | Merged SoftTip crosshair/tooltip module + Smart xhair claim (effective = SmartXhair AND SoftTipVisible) |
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
   `passed=959 failed=0 scenarios=212` (pre-refactor single-file parity run: 967;
   seam-guarded blocks skip by design when the seam is present).
4. `luajit tests/soft-tip.lua` — floor `167 passed, 0 failed`.
5. `luajit tests/fish-assist.lua` — floor `passed=335 failed=0 scenarios=74`.
6. `luajit tests/test-merged-load.lua` — floor `passed=72 failed=0`.
7. `python3 tests/test-next-binding.py`.

### Release checklist

1. Match toc/Lua versions per module policy above; changelog entry; suites
   green with `failed=0`; review the diff; do not create backup copies (git history is the record; user rule 2026-12-19).
2. Deploy only runtime files: toc, the three luas, `assets/`, `Bindings.xml`.
   Disable old `ConsolePort_SoftTip` and `ConsolePort_FishAssist` folders
   (parent-approved step) — do not delete them without explicit approval.
3. In game: `/cpsmart status`, `/cpsofttip status`, `/cpfish status`; smoke
   Y press, PAD4 handoff, crosshair share, fishing cast→splash→loot→recast.

## Deploy script

`scripts/deploy.sh` checks syntax/tests all six module files, copies the
runtime file list (toc + six luas + assets + Bindings.xml), verifies sha256,
and warns (never deletes) about old standalone folders.

## Language

Source comments are Korean with English identifiers (per module file).
Commit messages are English.
