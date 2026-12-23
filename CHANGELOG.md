# Changelog

## 0.13.19 - 2026-12-23

- FishAssist 0.2.3: 주·보조 장비를 판별할 때 `GetItemInfoInstant`의 분류명 대신 6·7번째 반환값인 분류 ID(무기 2, 낚싯대 20)를 확인한다. 일반 무기나 방패를 낚싯대로 오인해 X 재투척 대기와 소리 자동 준비가 켜지거나 유지되던 문제를 수정했다.

## 0.13.18 - 2026-12-23

- FishAssist 0.2.2: 대양의 소용돌이(공허 구멍 낚시 `1224771`)가 끝나면 다음 X를 기본 상호작용으로 남긴다. 늦게 닫힌 전리품 창도 일반 낚시를 재투척하지 않게 했다. 일반 낚시의 60초 재투척 규칙은 유지한다.
- `UnitChannelInfo`에서 주문 ID를 8번째 반환값으로 읽고, 현재 채널과 일반 낚시용 주문 ID를 구분한다.
- 찌 포착 시 자동 확대, 종료·취소 시 거리 복원, `/cpfish zoom`을 제거했다. 수동 줌과 기존 수평 회전 설정은 유지한다.

## 0.13.17 - 2026-12-21

- 낚시 종료 처리 통합, 불필요한 대상 변경 이벤트 3종 및 인자 테이블 생성 축소, 자동 준비 시 장비 조회 조건 개선.

## 0.13.9 - 2026-12-13

- Hide LimitedLuaResources capacity-changed notice lines from chat display (global and per-addon variants): a one-time, pcall-guarded `ChatFrame_MessageEventHandler` secure hook installed at PLAYER_LOGIN drops only informational `capacity changed to …` lines (CHAT_MSG_SYSTEM); anything containing `exceed` and all other/non-string messages pass untouched. Display-only filter — no CVar writes and no log-file suppression claim.

## 0.13.8 - 2026-12-11

- Stale-payload revalidation: questlog/watch/bag items with a provable bag count of 0 are dropped at candidate refresh (`stale-clear reason=item-gone`, incl. when the previously pinned candidate vanishes from discovery entirely); an unlearned manual spell clears to the item path on SPELLS_CHANGED/LEARNED_SPELL_IN_TAB (`reason=spell-gone`; relearning does not resurrect spell mode); a manually picked candidate whose quest completed clears instead of stamping (`reason=quest-complete`). Soft-target changes (softenemy/softinteract, plus PLAYER_SOFT_TARGET_CHANGED where the client provides it — guarded registration, ticker-free) coalesce into one next-frame presentation refresh so Y payload/range/quest-area track the new soft target. UNIT_INVENTORY_CHANGED also invalidates the bag snapshot. Smart suite: passed=983.

## 0.13.7 - 2026-12-10

- Fix auto-candidate ranking: finite quest distance now outranks local-POI-only items (a far same-zone POI previously beat an actually-nearby item), and quest-blob membership (`C_Minimap.IsInsideQuestBlob`, LAB area-cue idiom, pcall/readable-guarded, re-sampled every candidate refresh) is the top tier with reason `in-quest-area`. Tier order: blob-inside (finite distance asc within tier) > finite distance asc > local POI > unknown/markerOnly. Eligibility and manual cycling semantics unchanged. Smart suite: passed=968 (new AV block: far-POI vs near, blob wins, two-blob nearer wins, blob-leaving demotion, manual override, only-candidate fallback, markerOnly never above linked).

## 0.13.6 - 2026-12-10

- Recast-window interaction priority: while the window is open, a generation-guarded 0.25s poll (plus the PLAYER_SOFT_TARGET_CHANGED fast path where the client provides it — registration is pcall-guarded and the ticker is the backstop) releases the window with `reason=interact-target` when a non-bobber softinteract, a softfriend NPC, or an interactable hard target appears, so X interacts instead of casting. Poll ticker is cancelled on every close path. Reel (channeling) state unchanged.

## 0.13.5 - 2026-12-10

- Extend the usable probe to both fishing spell IDs: 131474 (castable form) and 131476 (channel/main), each captured as `(usable, insufficientPower)` tri-state. Lock log is now `usable-at-lock id131474=<u>/<p> id131476=<u>/<p>`; the tick log flips only when either ID's usable changes (`autoarm-probe id131474=<u>/<p> id131476=<u>/<p> swimming=.. nearSpot=..`, power included on flip lines). Probe only — auto-arm triggers unchanged. Decisive live pattern: usable false inland → true at waterside independent of swimming.

## 0.13.4 - 2026-12-10

- Auto-arm gains a swimming signal: with FishAutoArm on, the sound lease also pre-arms while `IsSwimming("player")` is true (no remembered spot needed) and disarms with `reason=left-water` when leaving the water away from any spot. Remembered-spot arming/hysteresis unchanged.
- Usable probe logging (probe only, no behavior gate): `C_Spell.IsSpellUsable(learnedFishingID or 131476)` sampled in the auto-arm tick (change-only `autoarm-probe usable=.. swimming=.. nearSpot=..`) and once per bobber lock (`usable-at-lock=..`) to prove/disprove a water gate from live logs.

## 0.13.3 - 2026-12-10

- Fix recast-window resurrection: the window now stores an absolute deadline; combat lockdown suspends (not closes) the window, expiry during combat records a pending arm clear retried first on regen (logged `cast-bind-clear reason=regen-retry`), and regen only rebinds while still before the deadline — past it the window closes instead of resurrecting indefinitely.
- FishAssist auto-arm (default OFF): successful bobber locks record the spot to own SV (cap 24, 5yd dedupe); with `FishAutoArm` on (registered in the 스마트 group next to FishReelVolume, slash `/cpfish autoarm on|off`), a 1s ticker pre-arms the sound lease within 15yd of a remembered spot and disarms past 20yd / in combat / pole gone. Lease ownership is now source-refcounted (session/autoarm share one backup; channel-start adopts, stop-at-spot keeps the lease). No camera pre-zoom on auto-arm.
- Tests: FishAssist suite gained window-deadline (combat expiry/regen/deadline-1 press/dup-open) and auto-arm lifecycle coverage — `passed=381 failed=0 scenarios=83`.


## 0.13.2 - 2026-12-10

- CP settings panel cleanup: only the 스마트 (Smart) and 버그픽스 (BugFix) groups remain. SoftTip and FishAssist CP registrations/callbacks removed (both keep working from own-SV settings; slash persists there). Smart labels Korean (head 스마트; selects use Data.Map Korean option labels, same stored values). FishAssist keeps exactly one panel var, `FishReelVolume`, registered inside the 스마트 group with explicit head/main fields. Reel-in boost: replay sound kit 3407 via PlaySound volumeOverride (default 2.0) on LOOT_READY with LOOT_CLOSED-late fallback, once per loot cycle. Camera zoom is now a session kept through bite/loot/recast/next lock, restored only on interrupt/window-expiry/toggle. BugFix 0.1.18: Korean panel labels (진단 기록 / 버그픽스 head), no behavior change.

## 0.13.1 - 2026-12-09

- Behavior-preserving optimization pass over the merged modules. Removed provably dead FishAssist `isCurrentFishing` (zero callers incl. tests, −15 lines) and stale late-adopt comments; hot paths tightened without semantic change: Presentation soft-macro body cached per verb+subject (no per-refresh concat rebuild), Crosshair Layout skips ClearAllPoints/SetPoint when the anchor is unchanged (ApplyVisibility still runs first). Verified already-bounded paths left alone: Candidates bag snapshot cache, FishAssist bobber poll (session-only startPoll/stopPoll) and generation-guarded camera ticker, SoftTip tooltip GUID attempt gate. Kept with reasons: Crosshair standalone-load bootstrap fallbacks (soft-tip/arbitration suites load it without Core) and the dual Secret helpers (Core's issecretvalue-only vs SoftTip's +canaccessvalue — semantics differ). FishAssist has no CastSpellByID/watchdog/fallbackArmed remnants (grep 0). Line deltas vs 0.13.0: Core 1665→1665, Candidates 570→570, Actions 698→698, Presentation 767→779 (+12 cache), Crosshair 1187→1191 (+4 guard), FishAssist 2033→2018 (−15 dead). Total 6920→6921.

## 0.13.0 - 2026-12-09

- Structural refactor (no intended behavior change): the Smart module is split by feature seam into Core/Candidates/Actions/Presentation/Crosshair.lua sharing one namespace (`ConsolePortExtraSmartNS`, state on `ns.S`); SoftTip merges into Crosshair as the single crosshair owner (frame names and the 'ConsolePort_SoftTip' claim key kept; effective crosshair = SmartXhair AND SoftTipVisible). Settings keys, SavedVariables, frame names (CPEQButton etc.), slash commands and CP payloads are unchanged, plus one new toggle: `SmartQuestItems` Bool (default on) gates quest-item candidate selection only. `ConsolePort_SmartExtraButton.lua` and `SoftTip.lua` no longer exist in this repo (superseded by the split files).

## 0.12.1 - 2026-12-09

- Add per-module master toggles in the CP panel: Smart gets a new `SmartEnabled` Bool (Smart group, default on; `/cpsmart on|off` writes through). Off clears the crossbar payload and hides CPEQButton through the existing stamp paths (combat defers via `pending`); `SmartExtra` is never rewritten by the toggle, so re-enabling restores the prior behavior. SoftTip's `SoftTipVisible` is relabelled "Enabled" (key/default/behavior unchanged); FishAssist's `FishEnabled` already read as a module master toggle and is unchanged.
- Panel cleanup (0.13.2): SoftTip and FishAssist CP variable registrations/callbacks removed so only the 스마트 (Smart) and BugFix groups remain in the CP panel; both modules keep working from their own SV settings (SoftTip `visible/x/y/yUser` in CPSoftTipDB; FishAssist settings seeded from legacy SV keys present, slash toggles persist back to SV). Smart labels are Korean (head 스마트; selects use Data.Map for Korean option labels, same stored values). Test counts: Smart passed=959, SoftTip passed=140 (CP section replaced by own-db persistence checks), FishAssist passed=335.
- Reel-in boost: replay the native reel sound (kit 3407) via `C_Sound.PlaySound` volumeOverride at `reelVolume` (default 2.0 ≈ 200%, range 0–3), triggered on LOOT_READY for confirmed fishing loot with a LOOT_CLOSED late fallback once per loot cycle; `/cpfish reelvol <0-3>` and the single panel var `FishReelVolume` (registered inside the 스마트 group) share one clamped apply path persisted to FishAssist SV. The CVar sound lease is unchanged.
- Camera session lifecycle: zoom is now maintained from first bobber-lock (baseline recorded once, absolute target) through bite stop, loot and the recast window into the next lock (same target, no re-baseline); restore to baseline only on interrupted stop, recast-window expiry, or toggle off (combat pauses the ticker). FishAssist suite: passed=344.

## 0.12.0 - 2026-12-09

- Merge SoftTip (0.6.9) and FishAssist (0.2.0) into the Smart addon as modules of one addon (folder stays `ConsolePort_SmartExtraButton` so enable state carries over; toc Title becomes "ConsolePort Extra"). Load order: Smart, SoftTip, FishAssist. All frame names, slash commands, settings keys and SavedVariables globals are unchanged (`CPEQDB`, `CPSoftTipDB`, `ConsolePort_FishAssistDB`); each module keeps registering its own CP group (Smart/SoftTip/FishAssist) and its own module version in its status print (Smart reports the addon version 0.12.0). SoftTip/FishAssist ADDON_LOADED identity checks now use the merged addon name; SoftTip textures now load from the merged `assets/`. The old standalone `ConsolePort_SoftTip` / `ConsolePort_FishAssist` folders must be disabled (parent handles); `ConsolePort_BugFix` remains a separate companion. Smart base is the seam-merged build (settings + Crossbar seam + quest-area client).

## 0.11.22 - 2026-12-09

- Register Smart settings natively in ConsolePort (Smart group: cast mode, anchor, extra action, borrowed key, crosshair, icon, assigned spell, mode) following the FishAssist pilot pattern. Legacy CPEQDB values seed the registry once (only keys actually present in the save); afterwards the ConsolePort registry (account-wide unless CP character settings are enabled) is the source of truth and the CPEQDB fields are the in-addon cache. Slash commands write through to the registry; CP callbacks apply through the existing set*/stamp paths, including combat pending deferral. Excluded: bindMode/bind/prevPad4 (forced off by design), candidates (dynamic), anchorMigrated (internal) and the crosshair Y CVar (slash only). Without ConsolePort/AddVariables everything keeps working from CPEQDB as before.

## 0.11.21 - 2026-12-04

- Queue carried, quest-marked items with a confirmed use spell even if the bag supplies no quest ID. They rank after verified quest items.
- Request cold item data for these markers and refresh on load without pressing Y; secure changes still wait until combat ends.

## 0.11.20 - 2026-12-03

- Request missing item data for verified active bag quest items. A successful load for a carried item refreshes the normal AUTO payload without a button press; no quest association or use spell is inferred.
- The existing native-extra handoff and post-combat application are unchanged.

## 0.11.19 - 2026-12-03

- AUTO keeps native quest special items and confirmed active bag quest items with a use spell eligible even when they cannot be used right now. Nearby items still rank first; a far item can own Y if it is the best available candidate.
- Missing bag use evidence does not qualify. Quest starters, passive collection items and completed hidden items still do not claim Y. Native extra action, manual selection and combat deferral are unchanged.

## 0.11.18 - 2026-12-03

- AUTO ranks usable active quest items by current-map objective, confirmed nearby distance, then other valid distances. Items with no usable distance remain eligible in discovery order, including native item `36738` for quest `12053`. Candidate diagnostics distinguish distant, off-continent and unknown locality.
- Newly looted carried items can claim Y without a quest-log special link once the bag APIs identify an active quest and confirm a usable item-use spell. Missing quest IDs, quest starters and collection-only items do not qualify. Native extra action, manual selection and combat deferral are unchanged.

## 0.11.17 - 2026-12-03

- 성공한 `ITEM_DATA_LOAD_RESULT`가 가방에서 확인한 아이템 ID와 일치하면 가방 후보를 다시 읽는다. 퀘스트 ID와 활성 상태가 확인되면 별도 가방 표식은 요구하지 않는다.
- 가방에서만 찾은 아이템은 사용 가능 여부, 아이템 사용 주문, 지역 근거가 모두 확인될 때만 AUTO로 배정한다. `/cpsmart candidates`와 읽기 전용 아이콘 스냅샷에 AUTO 판정 근거를 표시한다.

## 0.11.16 - 2026-12-03

- Rescan carried bags on `/cpsmart candidates` and `/cpsmart next` (`cycle`) to pick up late quest metadata without waiting for another event. Proximity checks still reuse the bag snapshot.

## 0.11.15 - 2026-12-02

- Discover carried quest items when Retail provides an unambiguous active quest association. Keep native log/watch discovery and the `34772` fallback.
- AUTO uses quest items only for exact current-map non-start POIs or confirmed distances of at most 1,000 yards. Far or unknown candidates remain selectable via `/cpsmart next`. ExtraQuestButton cannot bypass this check.
- Refresh bag associations on bag/quest events and recheck proximity every two seconds outside combat, without rescanning bags. Native extra-action handoff is unchanged.

## 0.11.14 - 2026-12-02

- Offer item `34772` for active, incomplete quest `11617` when the player has it, even without a native quest-item link or a valid target yet.

## 0.11.13 - 2026-12-02

- If the applied spell has no texture, hide the overlay instead of showing an unrelated item icon, tooltip, or cooldown.
- Keep the tooltip on the applied extra-action slot during combat. If PAD4 has returned to the native bar, do not show a stale overlay tooltip.

## 0.11.12 - 2026-12-02

- AUTO borrows PAD4 only when there is a payload; an empty extra slot is not a candidate.
- Clear the old macro when the button loses its last payload.
- Hide completed quest items only when the native item flag explicitly says not to show them.

## 0.11.11 - 2026-12-02

- Show the current Y item, spell, or extra action cooldown on its icon. Clear it when the payload changes or timing is unavailable.
- Route the visible SmartExtraButton through ConsolePort 3.3.20 Layers at `OVERRIDE`, above Crossbar refreshes and below navigation and modal claims.
- Release the claim for the PAD4 extra-bar handoff, pet battles, and binding selection changes. No saved bindings are changed.

## 0.11.10 - 2026-12-02

- Added `CPEQ.GetIconSnapshot()` for live icon/anchor/frame and applied secure-state diagnostics. Rendering, selection and binding behavior are unchanged.

## 0.11.9 - 2026-12-02

- Keep the active Y payload synchronized when opening the candidate list changes the automatic recommendation.

## 0.11.8 - 2026-12-02

- AUTO Y ranks eligible quest items by confirmed exact-map POI, then valid same-continent distance. Missing data keeps discovery order.
- Refresh on quest and zone events. Explicit candidate selection follows `kind:id` across reordering and returns to AUTO if that candidate disappears.
- Keep native extra-action handoff and both targeting steps unchanged.

## 0.11.7 - 2026-12-02

- Anchor the Y icon and tooltip to the visible ConsolePort Crossbar or Cluster slot, including slots created late.

## 0.11.6 - 2026-12-02

- Show the active item, spell, or extra-action tooltip on Y slot hover without stealing mouse clicks where supported.
- Keep all discovered quest candidates and preserve the selection across list reorder.
- Add an unassigned Next Candidate binding. Y still uses only the selected candidate.

## 0.11.5 - 2026-11-30 (보안 스니펫에서 function 키워드 제거)

- 블리자드 `RestrictedExecution.lua:120–131`은 스니펫 본문에 `function`이 있으면 컴파일을 거부한다. `local function active()` 정의를 인라인 조건으로 바꾼다. 실기 `Logs/General.log`에서 `The function keyword is not permitted` 오류가 반복되어 Y 핸들러가 실행되지 않던 문제다.
- 회귀: 포맷된 스니펫 본문에 `function` 키워드와 중괄호가 없음을 검사한다.
- Miriam·Steam Deck 인게임 확인은 별도다.

## 0.11.4 - 2026-11-30 (선택한 키만 대여 + 실제 기타행동 상태 확인)

- `PAD4` 또는 `ALT-PAD4` 중 설정한 키만 대여한다. 같은 명령에 매핑된 다른 키는 건드리지 않는다. `EXTRAACTIONBUTTON1` 대체 경로도 선택한 키가 역조회될 때만 쓴다.
- `/cpsmart bind off` 등으로 대여가 끝나면 보안 핸들러를 제거하기 전에 프레임 소유 바인딩을 해제한다. 상태 드라이버 해제 후 수동 클릭을 복구한다. 저장 바인딩은 변경하지 않는다.
- `extra=auto`는 빈 버튼의 표시 여부 대신 `C_ActionBar.HasExtraActionBar` (또는 전역 `HasExtraActionBar`)로 실제 기타행동 유무를 확인한다. 활성 후보가 없으면 `UPDATE_EXTRA_ACTIONBAR`에서 기본 동작을 갱신하고, 전투 중에는 갱신을 미룬다. PAD4 양도는 기존 보안 `[extrabar]` 상태 드라이버가 맡는다.
- `CPEQButton`은 `ActionButtonUseKeyDown` 값과 무관하게 키를 뗄 때만 실행한다.
- 오프라인 회귀 시나리오: 대여 해제, 같은 명령의 다른 키 보존, 비어 있지만 표시된 기타행동 바, 상태 API가 없는 경우. Miriam·Steam Deck 인게임 확인은 별도다.

## 0.11.3 - 2026-11-30 (P7 중앙 커서 CVar 충돌 재기록 + cvarDrift 보고)

- **문제(설치본 실측):** `ConsolePort/Controller/Mouse.lua:396-400` 의
  `Mouse:SetEnabled(true)` 가 `db:SetCVar('GamePadCursorCenteredEmulation', 0)`
  을 호출한다. 즉 ConsolePort 마우스 핸들링이 켜지면 **0으로 강제**되고, 우리
  애드온은 매 로드/로그인에 `GamePadCursorCenteredEmulation='1'` +
  `CursorCenteredYPos='0.675'` 을 강제해 마지막 작성자가 이기는 상황이었다.
  `View/Cursors/Crosshair.lua:28`·`SwingTimer.lua:133` 은 같은 CVar 로 자기
  크로스헤어를 배치하므로, 중앙 고정이 꺼지면 **커서는 자유롭게 움직이고
  크로스헤어는 0.675 고정** → `ConsolePort_SoftTip` 의 `TooltipToken()` 이
  `mouseover` 를 최우선으로 쓰므로 **툴팁·LT/RT 타게팅이 크로스헤어와 다른
  유닛**을 잡는다.
- **수정:** `CVAR_UPDATE` 를 기존 이벤트 프레임에 등록하고, 승인된 **2개 CVar
  외부 변경만** 감시한다.
  - 값이 다르면 `cvarDrift=<이름>:<현재>-><목표>` 를 기록하고 우리 목표값으로
    되쓴다. 전투 중이면 쓰지 않고 `pending` 에 남겨 `PLAYER_REGEN_ENABLED`
    (기존 플러시 경로)에서 적용한다.
  - 같은 값이면 스킵(자기 `SetCVar` 의 echo 포함 — 따라서 drift 는 즉시
    지워지지 않고, 값이 다시 맞는 전체 `applyTargetingCVars()` 패스에서만
    해제된다).
  - 관리 대상이 아닌 CVar 는 **읽지도 쓰지도 않는다**(승인 범위 2개 유지).
  - `/cpsmart status` 와 `/cpsmart cvars` 에 `cvarDrift=none` 또는
    `cvarDrift=<name>:<cur>-><want>` 한 줄을 남겨 로그로 충돌을 관찰한다.
- **주석·문서에 기록:** `mouseover` 최우선은 **중앙 고정이 켜져 있을 때만
  성립**한다. 중앙 고정이 꺼져 있는 동안의 동작은 soft token 폴백으로 강등되는
  것이며, 그 판단은 SoftTip 소유다(이 세션은 그 파일을 수정하지 않는다).
  `docs/design.md` 의 "External writers (0.11.3, P7)" 절과 `AGENTS.md` 의 CVar
  규칙에 같은 내용을 적었다.
- Tests: AK1(외부 0 → 재기록 + drift 한 줄), AK2(같은 값 스킵),
  AK3(승인 2개 외 CVar 무시·미읽기), AK4(전투 중 pending → REGEN 플러시),
  AK5(값이 다시 맞으면 drift 해제) 추가, 이벤트 수 20 등록(AI1/AI2 갱신) —
  `passed=725 failed=0 scenarios=147` (0.11.2의 714/145).


## 0.11.2 - 2026-11-30 (P6 Retail 아이콘 슬롯 소스 + P4 UPDATE_BINDINGS 1프레임 지연)

- **P6 (High): 크로스바 아이콘 슬롯 폴백이 Retail에 없었다.**
  `ICON_SLOT_FALLBACKS`의 `ConsolePortGamepadBar1Slot4` / `...2Slot4`는
  `ConsolePort/Controller/GamepadActions.lua:1`의
  `if not CPAPI.IsCamelotVersion then return end` 때문에 **Camelot(Forever)
  전용**이고, `Model/Game/Actionbar.lua`의 `Gamepad = { Format, Widget }`도
  Camelot에서만 채워진다. Retail 12.1.x엔 위젯이 미생성이라 아이콘 오버레이가
  영구 `iconSlot=missing`이었다.
  - **하드코딩 폴백 목록을 제거했다.** 대신 실제 존재하는 소스를 순서대로 시도한다:
    1. `consoleport` — 기존 경로 그대로(`ConsolePort:GetCurrentBindings()['PAD4']`
       의 `CLICK ConsolePortGamepadBar%dSlot%d` 정규식 매칭, 읽기 전용).
    2. `pad4` — `GetBindingKey(bindParent/PAD4)` → `GetBindingAction(key)` →
       `CLICK <frame>:` 정규식, 또는 `Actionbar.lua:39-53`의 Action→Widget
       이름 매핑(`ACTIONBUTTON%d`→`ActionButton%d`, `EXTRAACTIONBUTTON1`→
       `ExtraActionButton1`, `MULTIACTIONBAR*`→`MultiBar*Button%d`).
    3. `extra` — `ExtraActionButton1`(`Actionbar.lua:39`이
       `CPAPI.ExtraActionButtonID`에 매핑하는 네이티브 추가 행동 단추).
    4. `scan` — `GetActionInfo` 슬롯 스캔으로 추가 행동 id(217)를 찾아,
       블리자드 고정 슬롯 레이아웃(1-12 `ActionButton`, 그 뒤 8슬롯씩 바)에서
       **이름을 확실히 말할 수 있는 범위만** 위젯명으로 바꾼다. 말할 수 없으면
       포기한다.
  - 어느 소스에서도 못 찾으면 이전과 같이 `iconSlot=missing`(추정 없음).
  - `/cpsmart status`와 `iconSlot=` 출력에 **어떤 소스로 찾았는지**
    `slotSource=consoleport|pad4|extra|scan|none` 한 토큰을 추가했다.
    `M.GetIconState()`는 4번째 반환값으로 이 태그를 돌려준다.
- **P4 (Medium): `UPDATE_BINDINGS` 재주장 타이밍.**
  `updateBinding()`이 같은 프레임에 실행돼 ConsolePort와 같은 키를 경쟁하면
  ConsolePort 쪽이 이겼다(ConsolePort는 `Controller/Bindings.lua:141-151`의
  `CPAPI Next(...)`로 **다음 프레임**에 재주장하고,
  `Controller/Input.lua:329-351`이 `SetOverrideBinding` 계열 후크로 자기
  오버라이드를 되잡는다).
  - `UPDATE_BINDINGS`만 `deferUpdateBinding()`으로 **1프레ーム 지연**
    (`RunNextFrame` → 없으면 `C_Timer.After(0)` → 둘 다 없으면 기존 방식).
  - 재진입 가드 `bindDeferred`: 같은 프레임의 여러 이벤트는 스탬프 1회로
    합쳐진다. 전투 중에는 스케줄 없이 기존대로 `pendingBind`만 올리고
    `PLAYER_REGEN_ENABLED`가 적용한다(기존 재적용 경로 unchanged).
  - `UPDATE_EXTRA_ACTIONBAR` / `PLAYER_ENTERING_WORLD` / `PLAYER_LOGIN` /
    `PLAYER_REGEN_ENABLED`의 재주장 경로는 그대로다.
  - `M.IsPendingBind()`로 `pendingBind`를 관찰할 수 있게 했다.
- Tests: Z3을 Retail 경로로 교체(`ActionButton3`, `slotSource=pad4`),
  Z9(`CLICK <frame>`), Z10(`ExtraActionButton1`→`extra`),
  Z11(`GetActionInfo` 스캔→`scan`), Z12(무소스→`missing`/`none`),
  AJ1-AJ3(1프레임 지연·재진입 가드·전투 `pendingBind`·`C_Timer` 폴백) 추가 —
  `passed=714 failed=0 scenarios=145` (0.11.1의 690/139).


## 0.11.1 - 2026-11-29 (이벤트 등록 가드 + TOC Interface 통일)

- 모든 `RegisterEvent` 호출(20건)을 `RegisterEventSafe`로 교체했다. 헬퍼
  (`Secret` / `EventValid` / `RegisterEventSafe`)는 **로컬 함수**로,
  ConsolePort_SoftTip의 `C_EventUtils.IsEventValid` +
  `pcall(frame.RegisterEvent, ...)` 패턴을 그대로 복사했다(공용 모듈화 없음).
  등록 중 `IsEventValid`가 false를 반환하거나 `RegisterEvent`가 pcall로
  실패하면 **그 이벤트만 조용히 건너뛴다**.
- 왜 필요한가: 등록 루프는 **파일 스코프**에서 돈다(자기 `ADDON_LOADED`
  핸들러 안이 아니다 — 그 핸들러는 파일 스코프 이후에만 실행되므로 그 안에서는
  등록할 수 없다, 기존 상태 유지 + 주석 명시). 따라서 여기서 throw 가 나면
  파일 스코프가 끊겨 `initOnce()`(버튼/아이콘/후보 스캔) 전체가 건너뛴다.
  가드가 이 위험을 없앴다.
- 건너뛴 개수는 `/cpsmart status`의 `eventsSkipped=<n>` 한 줄로 노출된다.
- TOC `## Interface`는 세 애드온 공통 `120105, 120107, 16001`로 통일.
- Tests: 이벤트 가드 회귀 2 시나리오(AI1: `IsEventValid` false, AI2:
  `RegisterEvent` throw) 추가 — `passed=677 failed=0 scenarios=136`
  (0.11.0의 666/134).

## 0.11.0 - 2026-11-29 (Y(PAD4) 보안 스니펫 + state driver — ExtraQuestButton 패턴 차용)

p3lim의 **ExtraQuestButton**이 검증한 3가지 패턴을 그대로 가져와 Y(PAD4) 문제를
해결했다. **저장된 바인딩은 여전히 하나도 쓰지 않는다**(0.9.0 규칙 유지).

1. **보안 스니펫 안에서의 프레임 메소드 `SetBindingClick`**
   (`ExtraQuestButton/addon.lua:23-58` ATTRIBUTE_HANDLER와 동일 구조)
   - `ATTRIBUTE_HANDLER`를 버튼의 `'_onattributechanged'` 속성에 찍는다.
     스니펫은 `SecureHandlerAttributeTemplate`이 있을 때만 실행되므로 템플릿을
     `SecureActionButtonTemplate,SecureHandlerBaseTemplate,SecureHandlerStateTemplate,SecureHandlerAttributeTemplate`
     로 확장했다.
   - 표시 중: `GetBindingKey(bindingParent)`로 키를 조회한 뒤 **프레임 메소드**
     `self:SetBindingClick(1, key1, self, 'LeftButton')` / `(2, key2, ...)` 등록.
   - 숨김: **프레임 메소드** `self:ClearBindings()` → 키가 원래 바인딩으로 복귀.
   - 글로벌 `SetBinding` / `SaveBindings` / `SetOverrideBindingClick` /
     `ClearOverrideBindings`는 **호출 0건**(테스트로 검증). 프레임 로컬 바인딩만
     오가므로 0.9.0 사고 같은 저장 바인딩 소실은 불가능하다.
   - `db.bindParent`: `'PAD4'`(기본) | `'ALT-PAD4'` | `'off'`. `/cpsmart bind
     pad4|alt|off`로 바꾼다(인자 유지만이 아니라 실제로 스니펫 대상 키를 바꾼다).
     `db.bindMode`는 그대로 항상 `off` — "저장 바인딩을 쓰지 않는다"는 의미를
     유지하고, 키 대여는 스니펫이 담당한다.

2. **기타행동 바와 경쟁하지 않는 state driver** (`ExtraQuestButton/addon.lua:120`)
   - `RegisterStateDriver(button, 'visible', '[extrabar][petbattle] hide; show')`
     (키가 `PAD4`면) 또는 `'[petbattle] hide; show'`(그 외 키).
   - 기타행동 바가 뜨거나 펫배틀이면 우리 버튼이 숨고 `ClearBindings()` →
     PAD4는 원래 `EXTRAACTIONBUTTON1`로 복귀해 **네이티브 기타행동**이 처리.
   - 전투 중 갱신은 `pendingBind`로 미루고 `PLAYER_REGEN_ENABLED`에 적용한다
     (ExtraQuestButton `addon:DeferMethod(self, 'UpdateBinding')`과 같은 패턴).
   - `UPDATE_BINDINGS` / `UPDATE_EXTRA_ACTIONBAR` / `PLAYER_ENTERING_WORLD` /
     `PLAYER_LOGIN` / 리젠 시 `updateBinding()`을 다시 돌린다.

3. **`type='item'` 계열 속성 직접 설정 — 매크로 체이닝 없음**
   (`ExtraQuestButton/addon.lua:234-246` UpdateAttributes 패턴)
   - 퀘스트 아이템: `SetAttribute('item', 'item:' .. itemID)` 직접 설정.
   - 아이템이 없고 지정 주문이 있으면 `spell=<spellID>` 직접 설정.
   - 둘 다 없으면 둘 다 nil → 스니펫이 숨김. 기타행동은 이제 state driver가
     처리하므로 `/click ExtraActionButton1` 대체는 하지 않는다(체이닝 차단 회피).
   - 두 번 누르기 시퀀스는 그대로다: 실제 실행은 여전히 `type='macro'` +
     `macroItem1/2`·`macroSpell1/2`가 담당하고, PRE가 1→2→1로 진행한다.
     `item`/`spell` 속성은 스니펫의 표시/숨김 신호이자 직접 액션 값이다.

- Tests: **666 checks, 134 scenarios** (0.10.2의 626/129 유지 + 0.11.0 전용
  5개 시나리오 추가: 스니펫 실행 검증, state driver, 템플릿, item/spell 속성,
  `/cpsmart bind pad4|alt|off`).
- **인게임 미검증**: PAD4가 실제로 우리 버튼을 누르는지, 기타행동 바가 떴을 때
  PAD4가 `EXTRAACTIONBUTTON1`로 복귀하는지, 펫배틀 중 동작, `bind alt`/`bind off`
  실측, 프레임 메소드 `SetBindingClick`의 첫 인자 의미(인덱스 vs 우선순위).

## 0.10.2 - 2026-11-29 (12.1.x 퀘스트 아이템 API 분리)

- 퀘스트 아이템 해석을 12.1.x 실측 API로 통일했다: 개수는 `C_QuestLog.GetNumQuestLogEntries()`, 아이템은 글로벌 `GetQuestLogSpecialItemInfo(로그 인덱스)`만 쓰며, 항상 거짓이던 `C_QuestLog.GetQuestLogSpecialItemInfo`·전역 `GetNumQuestLogEntries` 조건을 `itemFromQuestLog()`·`collectCandidates()`·`itemIdFromQuestInfo()`에서 제거했다.

## 0.10.1 - 2026-11-29 (버전 필드 노출)

- `_G.CPEQ.Version`(=`M.Version`)를 코드 버전으로 노출하고 `/cpsmart status` 첫 줄에 `version=` 을 출력한다. toc `## Version`과 코드 버전의 일치를 테스트로 검증.
- SavedVariables를 파일 스코프에서 읽지 않는다(고아 테이블 버그): 파일 스코프는 빈 테이블을 `_G.CPEQDB`로만 만들고, 값 채택·마이그레이션·정규화는 `ADDON_LOADED`에서 병합 후에 수행해 저장 대상을 되돌린다.

## 0.10.0 - 2026-11-29 (자동 후보 감지 + 명령 전용 순환)

ConsolePort처럼 Y가 쓸 수 있는 항목을 **읽기 전용**으로 자동 감지해 후보를 만들고, 명령으로만 순환한다.

- `collectCandidates()`: 퀘스트 로그 전체 + watch 목록
  (`GetNumQuestWatches` → `GetQuestIDForQuestWatchIndex` →
  `GetLogIndexForQuestID` → `GetQuestLogSpecialItemInfo(인덱스)`, 메타 `questID`),
  존 능력(`C_ZoneAbility.GetActiveAbilities()`, 단
  `C_ActionBar.FindSpellActionButtons`로 액션바에 이미 있으면 제외), 기타행동
  (`ExtraActionButton1.action` → `CPAPI.ExtraActionButtonID`, `db.extra` 정책
  따름). `kind:id` 중복 제거, 최대 8개. `C_Item.IsUsableItem`은 pcall로 검증.
- 저장은 **이 애드온의 `CPEQDB`**에만: `candidates` 배열 + `candidateIndex` 정수.
  ConsolePort DB/바인딩/CVar 쓰기는 그대로 금지(기존 승인된 두 CVar 외 없음).
- `/cpsmart next`(별칭 `cycle`): `db.mode`는 건드리지 않고
  `db.candidateIndex`만 바꾸고 즉시 스탬프. 전투 중에는 인덱스만 저장하고
  `pending`을 세워 `PLAYER_REGEN_ENABLED`에 반영. **Y 입력은 인덱스를 진행하지
  않는다.** 주문/아이템은 체이닝 없는 `/cast`/`/use`, 기타행동은 기존
  `type='action'` 경로 + `debugClicks` 유지. 수동 `spell`/`item`/`extra` 명령이
  후보 선택을 해제한다.
- `/cpsmart candidates` 목록 출력, `/cpsmart status`에 `candidates=<n>`,
  `candidate=<key>`, `candidateActive=yes|no` 추가.
- 갱신 이벤트 추가: `QUEST_WATCH_LIST_CHANGED`, `QUEST_WATCH_UPDATE`,
  `QUEST_DATA_LOAD_RESULT`, `UNIT_QUEST_LOG_CHANGED`, `SPELLS_CHANGED`,
  `ACTIONBAR_SLOT_CHANGED`, `BAG_UPDATE_DELAYED`, `UPDATE_BINDINGS`,
  `UPDATE_EXTRA_ACTIONBAR`, `PLAYER_ENTERING_WORLD`(`QUEST_LOG_UPDATE` 유지).
- PRE의 `cycleN` 속성 전환은 보호 속성 쓰기 금지로 전투 중 실익이 없어 보류
  패턴으로 대체했다. toc / README / AGENTS / design.md 0.10.0.
  Tests: 605 checks, 125 scenarios. 인게임 미검증(실제 API 반환값·순환 후 입력).

## 0.9.4 - 2026-11-29 (기타행동: /click 체이닝 제거 → action 직접 실행)

 WoW 11.0.2부터 매크로text가 다른 버튼을 `/click`할 수 없다
 (https://warcraft.wiki.gg/wiki/MACRO_click). 기존 `CPEQButton`의
 `/click ExtraActionButton1` 폴백은 Y가 버튼까지 도달해도 눈 아이콘을 실행하지
 못했다. 이제 `CPEQButton`이 스스로 `type='action'`, `action=<id>`를 실행한다.
 id는 읽기 전용으로 `ExtraActionButton1.action` → `CPAPI.ExtraActionButtonID`
 → 217 순으로 해석하며, 보호 속성은 전투 밖에서만 쓰고 전투 중에는 `pending`으로
 미뤄 전투 종료 시 반영한다.

- PRE는 action 폴백 상태에서 `type`/`action`/`macrotext`/`step`을 건드리지 않는다.
  item/spell 매크로가 있을 때만 `type='macro'`로 전환한다.
- `extra` 의미 정리: `auto`(기본, 기타행동이 떠 있거나 실행할 item/spell이 없으면
  action, 아니면 매크로), `on`(항상 action), `off`(action 분기 없음).
- 읽기 전용 `debugClicks` PRE 카운터 추가:
  `/script print(CPEQButton:GetAttribute("debugClicks"))`로 Y 입력 도달 여부를
  인게임에서 판별한다. 동작에는 영향 없음.
- `/cpsmart status`와 Diag에 `fallback=extra-action(<id>)|item|spell|none`,
  `actionId`, `debugClicks` 추가.
- toc / README / AGENTS / design.md 0.9.4. Tests: 547 checks, 111 scenarios.

## 0.9.3 - 2026-11-29 (매크로 본문 #showtooltip 자동 마이그레이션)

기존 `CPEQ_Y`/`CPEQ_Clear` 매크로의 본문이 이전 버전(`/click CPEQButton`, `/cleartarget`)이면 전투 밖에서 `#showtooltip`가 붙은 본문으로 자동 갱신한다. 사용자가 수정한 다른 본문은 절대 덮어쓰지 않는다. Tests: 527 checks, 103 scenarios.

## 0.9.2 - 2026-11-29 (quest item: ExtraQuestButton의 questID→logIndex 변환 채택)

버그: `itemFromQuestLog()`가 `C_QuestLog.GetQuestLogSpecialItemInfo(questID)`를
호출했지만 이 API는 quest log **index**를 받는다. 퀘스트 아이템 해석이 실패해
매크로가 `/click ExtraActionButton1`만 남고 Y가 무반응이었다.

- **ExtraQuestButton의 `getValidQuestItem` 방식 채택:** questID를 먼저 구한 뒤
  `C_QuestLog.GetLogIndexForQuestID(questID)`(폴백
  `GetQuestLogIndexForQuestID`)로 **로그 인덱스**를 얻고, 그 인덱스로
  `C_QuestLog.GetQuestLogSpecialItemInfo(index)`를 호출한다.
  `C_QuestLog.GetInfo(i)`가 `questID`와 `questLogIndex`를 주면 그 인덱스를
  우선 사용한다. 전역 `GetQuestLogSpecialItemInfo(i)` 폴백은 인덱스 호출을
  유지한다.
- EQB의 `data.noCompleteItems` / `completeItems` 완료 보정은 복사하지 않는다.
  완료 퀘스트라도 API가 itemLink를 반환하면 그대로 사용한다.
- 테스트 스텁에 `GetLogIndexForQuestID`를 추가하고 questID→index→itemLink
  흐름, `GetInfo.questLogIndex` 우선, 레거시 인덱스 함수 폴백, 완료 퀘스트,
  기존 인덱스 기반 경로를 검증(P2 시나리오).
- toc version / README / AGENTS 0.9.2. Tests: 513 checks, 98 scenarios.

## 0.9.1 - 2026-11-29 (auto-created macros, still NO key bindings)

Macros are auto-created; the player assigns them to slots in the game's own UI
(매크로는 자동 생성, 바인딩은 사용자가 게임 UI에서 슬롯에 지정). This keeps the
0.8.0 binding incident from recurring: the addon still writes **zero** key
bindings.

- At load (`PLAYER_LOGIN` and our own `ADDON_LOADED` are idempotent extra
  chances) two GLOBAL macros are created ONLY when they are absent:
  - `CPEQ_Y` — icon `INV_Misc_QuestionMark`, body `/click CPEQButton`
  - `CPEQ_Clear` — icon `Spell_Shadow_MindBlink`, body `/cleartarget`
- `CreateMacro(name, icon, body, false)` is pcall-guarded. On failure one chat
  warning line is printed; there is no retry loop/timer. An existing macro is
  never edited, so user icon/body edits survive every reload.
- `/cpsmart status` adds `CPEQ_Y=created|exists|failed` and
  `CPEQ_Clear=created|exists|failed`. New `/cpsmart macros` prints a read-only
  name/icon/first-body-line summary.
- toc version/README/AGENTS updated to 0.9.1. The macro code calls no binding
  API (`SetBinding*`, `SaveBindings`, `SetOverrideBindingClick`,
  `ClearOverrideBindings`) and no `SetCVar`; the two pre-existing approved
  targeting CVar writes are unchanged.
- Tests: 504 checks, 93 scenarios (new AE1-AE8 cover fresh creation, exact
  body strings, existing-macro preservation, failure + single warning + no
  retry, status lines, read-only `/cpsmart macros`, missing-API degradation and
  zero forbidden API calls in the macro block).

## 0.9.0 - 2026-11-29 (STOP writing bindings; 0.8.0 clobbered them)

In-game incident: with 0.8.0 the game's key bindings were reset when the client
was force-closed; the on-disk WTF copy stayed intact. Cause: 0.8.0 called
`SetBindingClick` / `SetBinding` / `SaveBindings` / `ClearOverrideBindings` and
(for `alt`) `SetOverrideBindingClick` on `PAD4`/`ALT-PAD4`. That fought
ConsolePort's own gamepad binding rewrite, so the live binding set was lost.

Since 0.9.0 the addon writes **no** key bindings at all. The button still
exists (`CPEQButton`); the player binds it in game.

- Removed every binding-write path: `SetBindingClick`, `SetBinding`,
  `SaveBindings`, `GetCurrentBindingSet`, `ClearOverrideBindings`, the
  `SetOverrideBindingClick` gamepad override, the deferred re-apply hook and
  the `db.prevPad4` save/restore logic.
- `db.bindMode` is always `off`, forced on load. A stale `bind`/`alt` value is
  normalized and `db.prevPad4` is deleted, so an old save cannot resurrect
  writes.
- `/cpsmart bind` is **read-only**: it prints `GetBindingAction('PAD4')`,
  `GetBindingAction('ALT-PAD4')`, `bindMode` and the button name. No argument
  (`bind`, `alt`, `off`, `on`, `pad4`, anything) changes a binding.
- `/cpsmart status` prints `binding=off`, `button=CPEQButton` and the in-game
  instruction: set Y (PAD4) in Keybindings to `/click CPEQButton`.
- Removed the `GetBindingKey`/re-apply bookkeeping and the now-unused
  `M.GetBindingKey` / `M.ReapplyBinding` handles. Read-only diagnostics
  (`M.BindingDiag`, `M.BindingMatch`) remain.
- Tests: 465 checks, 82 scenarios. Binding scenarios were replaced by checks
  that the source contains no binding-write call (0 hits for
  `SetBinding*`/`SaveBindings`/`SetOverrideBindingClick`) and that `/cpsmart
  bind` makes no change.

## 0.8.0 - 2026-11-29 (real PAD4 binding instead of an override)

In-game report: with 0.7.2 the crossbar icon updates but Y (PAD4) does nothing,
and `GetBindingAction('PAD4')` still reports `EXTRAACTIONBUTTON1`. The
`SetOverrideBindingClick(button, true, 'PAD4', ...)` override did not reach the
gamepad key. Default mode now writes a real binding.

- `db.bindMode`: `bind` (new default, real `PAD4` binding), `alt` (the old
  `ALT-PAD4` override), `off` (restore the previous binding). Legacy `pad4` and
  `on` map to `bind`; `off` stays `off`.
- `bind`: `SetBindingClick('PAD4', BUTTON_NAME, 'LeftButton')`, falling back to
  `SetBinding('PAD4', 'CLICK '..BUTTON_NAME..':LeftButton')`. The value PAD4 had
  before the first apply is stored once in `CPEQDB.prevPad4`; `SaveBindings(
  GetCurrentBindingSet())` persists it.
- `off`: restore `prevPad4` with `SetBinding` (or `EXTRAACTIONBUTTON1` when no
  usable value was saved) and save the binding set.
- `alt`: unchanged `SetOverrideBindingClick` path; the real PAD4 binding is put
  back first so Y and RB+Y cannot both fire.
- `bind` mode calls `ClearOverrideBindings` so earlier overrides are removed.
- `bindingMatch` accepts `CLICK <BUTTON_NAME>:LeftButton` or a bare
  `<BUTTON_NAME>` action. `/cpsmart bind` reports mode, `GetBindingAction(
  'PAD4')`, `prevPad4`, match and (in alt) the `ALT-PAD4` action.
- Tests: 494 checks, 91 scenarios. Whether the saved binding survives a relog is
  not verified in game.

## 0.7.0 - 2026-11-29 (diagnostic recording moved to ConsolePort_BugFix)

- Removed the automatic `CPEQDB.diag` snapshot, the mouse-hover recording,
  the 30 s / 0.25 s polling and the `/cpsmart dump` command. Diagnostic
  recording now lives in the separate `ConsolePort_BugFix` addon
  (`CPBugFixDB.diag`); disable that addon to stop recording.
- `CPEQDB.diag` is no longer written. `/cpsmart status`, `/cpsmart diag`,
  `/cpsmart cursor` and `/cpsmart bind` are chat-only reports.
- Event dispatch is still pcall-guarded; a failure is printed to chat.
- No game behaviour change beyond removing the recording.
- Tests: 470 checks, 86 scenarios.

## 0.6.4 - 2026-11-29 (forced load snapshot + loaded-version stamps)

- `CPEQDB.diag` is now force-written (no value comparison) at the addon's own
  `ADDON_LOADED`, at `PLAYER_LOGIN`, and at the first `PLAYER_ENTERING_WORLD`
  of the session (i.e. the one after login or `/reload`).
- New read-only keys: `loadedVersion` (`M.Version` that actually ran),
  `loadedAt` (captured once when the file loads) and `savedAt` (time of the
  last snapshot write). A SavedVariables file still showing an older
  `loadedVersion` therefore proves the new build was never loaded/reloaded.
- The four hover keys are force-written once at load and on every forced
  snapshot; the 0.25 s poll still writes only on change. A missing frame or
  tooltip is stored as `false` so all four keys always exist in the file.
- `diag.errors` (last 5) is never cleared by a forced write.
- Tests: 541 checks, 98 scenarios.

## 0.6.3 - 2026-11-29 (mouse-hover snapshot for unnamed buttons)

- New read-only `CPEQDB.diag` keys, refreshed by the 0.25 s OnUpdate poll and
  written only when the text changes: `hoverFrame` (`GetMouseFocus()` name, or
  `unnamed:<type>`), `hoverFoci` (`GetMouseFoci()` top 5 names), `hoverParentChain`
  (the hovered frame plus three parent steps) and `hoverTooltip`
  (`GameTooltipTextLeft1` text while `GameTooltip` is shown).
- Every hover read is pcall guarded and drops secret values; nothing creates or
  modifies a frame, and the existing diag fields are unchanged.
- `/cpsmart dump` gains one `hover=` line.
- Tests: 527 checks, 97 scenarios.

## 0.6.2 - 2026-11-29 (toc grouping + addon icon)

- toc: removed the advisory `## X-Dependency: ConsolePort, ExtraQuestButton`.
- toc: added `## RequiredDeps: ConsolePort` so the addon list groups this addon
  under ConsolePort, matching `ConsolePort_SoftTip`.
- toc: added `## OptionalDeps: ExtraQuestButton` — it is still optional and the
  addon works without it.
- toc: added `## IconTexture: Interface\Icons\INV_Misc_QuestionMark` (Blizzard
  built-in quest icon, no new texture file).
- No Lua behavior change. Tests: 509 checks (version strings updated to 0.6.2).

## 0.6.1 - 2026-11-29 (automatic read-only diagnostic snapshot)

- New `CPEQDB.diag` snapshot, refreshed on `PLAYER_ENTERING_WORLD`,
  `PLAYER_REGEN_ENABLED`, `PLAYER_TARGET_CHANGED`,
  `PLAYER_SOFT_ENEMY_CHANGED`, `PLAYER_SOFT_INTERACT_CHANGED`, on every macro
  rewrite, and by a 30 s poll. It stores only the latest values (no history).
- Fields: `version, at, castmode, anchor, anchorSource, step, mode, macro1,
  macro2, item, spell, bindingAction, bindingMatch, bindingKeyAlt, target,
  targetHostile, softenemy, softinteract, mouseover, crosshairOwner,
  softTipFound, reapplies, lastReapply`.
- `CPEQDB.diag.errors` keeps the last 5 `{at, msg}` entries from pcall-guarded
  client reads and event dispatch; the global error handler is not replaced.
- New read-only `/cpsmart dump` prints a <=10 line summary of the snapshot.
- The snapshot is written to
  `WTF/Account/<id>/SavedVariables/ConsolePort_SmartExtraButton.lua` and never
  changes the target, bindings, macros, CVars or ConsolePort settings.

## 0.6.0 - 2026-11-29 (press-1 cast mode: soft / aim)

- New `/cpsmart castmode soft|aim`, persisted as `CPEQDB.castmode`, default
  `soft`.
- `soft` (default): the first Y press now auto-casts at the current manual
  target when it is hostile/alive, otherwise at the game's soft target, then at
  the soft interact target, and finally falls through to a bare `/cast <spell>`.
  The bare line makes the game enter its own targeting mode, so a ground-targeted
  spell that rejects `@softenemy` keeps working; press 2 still confirms at the
  crosshair.
  - Order: `[@target,harm,exists,nodead]`, `[@softenemy,exists,harm,nodead]`,
    `[@softinteract,exists]`, bare cast.
  - The manual target line is first and is skipped when the target is friendly
    or not harmful, so an existing manual target is never cleared or replaced.
  - No `/target`, `/cleartarget`, `/targetenemy` or `/startattack` is emitted.
  - Item mode uses the same four-line order with `/use`; the `/click`
    fallbacks for `ExtraQuestButton` / `ExtraActionButton1` are unchanged.
- `aim`: previous behavior; press 1 only starts targeting.
- Press 2 is unchanged in both modes: `/stopspelltarget` + `[@cursor]` (or
  `[@target]` when the anchor is set to target).
- `/cpsmart status` adds `castmode=`, `target exists=`, `target hostile=`,
  `softenemy exists=` and a first-line `macro1=` summary.
- Tooltip / crosshair release logic is untouched.
- Tests: `passed=470 failed=0 scenarios=86`, including soft/aim macro text,
  `@target`-first order, absence of target-changing verbs, item-mode parity,
  status fields and cast-mode persistence.
- In-game verification pending: whether a ground-targeted spell actually accepts
  `@softenemy` is unverified; if it does not, the bare `/cast` fallback runs the
  normal aiming flow.

## 2026-11-29 (rename + shared crosshair)

- Rename the addon to `ConsolePort_SmartExtraButton`: folder, files
  (`ConsolePort_SmartExtraButton.lua`, `ConsolePort_SmartExtraButton.toc`), toc
  `Title`, deploy file list and test name (`tests/smart-extra-button.lua`).
  Internal descriptors stay `CPEQ`: `CPEQ*` globals/frames, `CPEQDB`, `/cpeq`.
  The `CPSEBDB` -> `CPEQDB` inheritance is unchanged. `git mv` renames keep
  history.
- Slash commands are unchanged and all work: `/cpsmart` (primary), `/cpsb`,
  `/cpeq`.
- Share the crosshair with `ConsolePort_SoftTip`: when `_G.CPSoftTip` exists the
  addon does not create `CPEQCrosshairFrame` and instead calls
  `CPSoftTip:AcquireCrosshair('ConsolePort_SmartExtraButton')`. A SoftTip that
  loads later is detected on `ADDON_LOADED`, the local frame is hidden and the
  shared crosshair acquired. Without SoftTip the previous local crosshair is
  kept.
- `/cpsmart status` and `/cpsmart diag` report
  `crosshair=shared(SoftTip)|own`.
- No tooltip is created here. The crossbar icon hover keeps using Blizzard's
  global `GameTooltip`, so the two addons never draw two tooltips.
- Tests: `passed=354 failed=0 scenarios=67` -> `passed=430 failed=0
  scenarios=82`, including shared/own crosshair, Acquire/Release, late SoftTip
  detection, binding re-apply hooks, the recursion guard, `LeftButtonUp` click
  registration, the `/cpsmart bind` diagnostic fields and all three bind modes.
- Deploy script warns (does not delete) when the old
  `AddOns/ConsolePort_ExtraQuestButton/` folder is still installed.

## 2026-11-29 (binding reliability)

In-game report on 0.5.0: Y does nothing while the crossbar icon keeps updating,
so action resolution works but the click does not reach the button. No single
cause is claimed; both "override overwritten" and "override not registered /
button not clickable" are covered.

- Hook `SetOverrideBindingClick` / `SetOverrideBinding` with `hooksecurefunc` and
  schedule one deferred re-apply (`C_Timer.After(0, ...)`), with a re-entry guard
  so our own setter call cannot loop.
- Re-apply on `PLAYER_ENTERING_WORLD`, `PLAYER_REGEN_ENABLED`, `ZONE_CHANGED*`
  and `ADDON_LOADED(ConsolePort)`; defer with `pending` in combat.
- `RegisterForClicks('LeftButtonUp')` only (was `AnyUp`), so one press is one
  click.
- Button stays `Enable()`d and `Show()`n; a hidden protected button is not a
  reliable override target, so `SetAlpha(0)`+`Hide()` is not used.
- New `/cpsmart bind pad4|alt|off` (default `pad4`, `on`/`off` kept as aliases)
  and read-only `/cpsmart bind` diagnostic: `GetBindingAction('PAD4')`,
  `GetBindingKey('EXTRAACTIONBUTTON1')`, button name/shown/enabled/type/step/
  macrotext head, re-apply count and last time, crosshair mode, and a hint.
- Tests: 383/73 -> 430/82.

## 2026-11-29

- Rename the addon to `ConsolePort_ExtraQuestButton` (`CPEQ*` globals/frames,
  `CPEQDB` SavedVariables, `/cpeq` command with `/cpsmart` and `/cpsb` aliases).
  `CPSEBDB` is inherited once and then dropped.
- Bind Y (`PAD4`) instead of `ALT-PAD4` (RB+Y). Install clears the old override
  on our own button; `/cpeq bind on|off` controls our override only.
- Keep the native extra action on the same press with the secure `[extrabar]`
  macro conditional. `db.extra` = `auto` (default), `on`, `off`.
- Default second-press anchor is now `cursor`; stored `target` is migrated once
  (`anchor=cursor (migrated)` in status). `target` stays a manual option.
- ExtraQuestButton is optional: quest log scan first, its `item` attribute only
  when loaded, `/click ExtraQuestButton` only when loaded, then the native
  `/click ExtraActionButton1`.
- Add a crossbar Y-slot icon overlay (`iconSlot`, `iconSource`, `iconTexture`,
  `/cpeq icon on|off`) with a hover tooltip on Blizzard's shared `GameTooltip`.
- Tests: `passed=354 failed=0 scenarios=67` under `luajit`.

## 2026-11-23

- `15dc311` Default the second press anchor to `target`.
- `0da1197` Restore the original crosshair height (`CursorCenteredYPos` 0.675).
- `9af0e96` Merge the crosshair and the smart button into one addon.
- `ead581d` Persist the two approved targeting CVars.
- `7c92399` Selectable cast anchor (`target` / `cursor`).
- `a42b5e6` Self contained quest item resolution plus cursor diagnostics.
- `747fff7` Initial ConsolePort_SmartExtraButton.

## State

- Tests: `passed=494 failed=0 scenarios=91` under `luajit`.
- Not verified in game: whether the 0.8.0 real PAD4 binding is actually saved and
  survives a relog, `[extrabar]` behavior, the
  `anchor=cursor` migration after reload, real ConsolePort slot names/layout for
  the icon overlay, tooltip placement, and the shared-crosshair handoff with
  `ConsolePort_SoftTip` (both load orders). Slot discovery failure safely draws
  nothing (`iconSlot=missing`).
- A leftover `AddOns/ConsolePort_ExtraQuestButton/` folder from the previous
  name loads a second copy; remove it manually after approval.

## 0.13.10

- FishAssist: combat start fully closes the recast window (no post-combat resurrection); window refuses to open in combat.
- FishAssist: SavedVariables global is assigned at load so the diagnostic log persists on fresh profiles (Deck).

## 0.13.11

- 낚시가 끝나면 10초 안에 X로 한 번만 재투척할 수 있습니다. 시도가 실패해도 일반 상호작용으로 돌아갑니다.
- 전투나 다른 대상 때문에 닫힌 재투척 창은 전리품을 닫아도 다시 열리지 않습니다. 보호된 대상 정보는 문자열로 처리하지 않습니다.
- 덱의 쿨타임 이벤트 중복 등록 방지 수정을 통합했습니다.

## 0.13.12

- 숨겨진 Y 버튼과 만료된 매크로 실행을 막고 애완동물 대전 종료 시 퀘스트 후보를 갱신합니다. 지도·추적 여부로 후보를 제한하지 않습니다.
- 포기한 퀘스트와 잊은 주문을 해제하고, 비활성 상태에서 수동 선택이 다시 적용되지 않도록 했습니다.
- 낚시 중단·대상 변경·타이머 실패 시 X를 일반 상호작용에 돌려줍니다. 직접 선택한 줌 2단계를 보존합니다.
- 보호된 툴팁 정보를 건너뛰고 채팅 시스템 메시지 필터를 실제 필터 API로 변경했습니다. 게임 로그에는 영향을 주지 않습니다.

## 0.13.13

- 야생 전투 애완동물에 기본 툴팁이 없으면 이름·레벨과 확인 가능한 종류·보유 정보를 표시합니다. 이 기능은 ConsolePort 본체 패치 없이도 작동합니다.

## 0.13.14

- `SlashCmdList` 전역 재대입(`_G.SlashCmdList = _G.SlashCmdList or {}`)을 제거하고 이미 존재하는 테이블에 자기 항목만 씁니다. 전역 테이블 재대입은 애드온 taint를 남겨, 보안 슬래시 명령 `/tm`(SetRaidTarget)을 매크로에서 실행할 때 "차단된 기능" 창이 ConsolePort_SmartExtraButton 이름으로 뜨던 문제를 고칩니다. FishAssist의 같은 폴백 대입도 함께 제거했습니다. Smart 테스트에 SlashCmdList 동일성(재대입 없음) 검사를 추가했습니다.

## 0.13.15

- CP_Dundun 매크로용 `CPEQ.DundunReport()` 추가: `/run CPEQ.DundunReport()`를 매크로 끝에 두면 둔둔을 찾았는지(대상 존재)와, 못 찾았을 때 던전 안인지(`C_PartyInfo.IsDelveInProgress()`, 없으면 난이도 208)·오늘 풍요 던전인지(지도 핀 `atlasName == delves-bountiful`; 전용 API 없음)를 채팅으로 알립니다. "둔둔이 이 던전에 있다"를 직접 알려 주는 API는 없어, 실제 확인은 기존처럼 `/targetexact` 시도 결과로만 합니다.

## 0.13.16

- 낚시 재투척 창 규칙 단순화(사용자 요청): 창은 **낚시대를 장착 중일 때만** 열리고 작동합니다. 해제 조건은 **전투 진입**, **마지막 낚시 종료 후 1분 경과**(10초→60초), **낚시대 해제**(`pole-gone`)뿐입니다. 0.13.6의 대상 우선 해제(softinteract·softfriend·하드 타깃·secret GUID)와 0.25초 poll의 `interact-target` 해제를 제거했고, 중단된 채널 종료 후에도 재투척 창을 엽니다. `poleEquipped()`는 전용 슬롯(28) 외에 양손 아이템의 무기 분류(2/20 낚싯대)로도 판별합니다.
- FishAssist 모듈 버전 0.2.1. FishAssist 테스트 423 passed / 0 failed / 98 scenarios.
