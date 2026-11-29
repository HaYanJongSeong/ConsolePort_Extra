# ConsolePort_SmartExtraButton

ConsolePort 자식 애드온. **Y(PAD4)** 한 버튼으로 퀘스트 아이템과 사용자가 지정한 광역(AoE) 주문을 처리하고, 기타행동(ExtraActionButton1)이 떠 있을 때는 그 행동도 함께 처리한다. 두 번 누르면 십자선(crosshair) 위치에 즉시 시전한다.

**이름 규칙:** 폴더·파일·toc `Title`은 정확히 `ConsolePort_SmartExtraButton`이다. 내부 설명자는 데이터 연속성을 위해 `CPEQ`를 그대로 쓴다(`CPEQButton`, `CPEQEvents`, `CPEQDB`, `/cpeq`). 폴더/파일명이 애드온 정체성이고, `CPEQ`는 내부 접두사일 뿐이다. 이전 이름 `ConsolePort_ExtraQuestButton`은 `git mv`로 이름만 바꿨다(이력 유지).

`ConsolePort_CombatModeCrosshair`의 십자선 기능을 이 애드온 하나로 합병했다. **단, `ConsolePort_SoftTip`이 설치돼 있으면 십자선은 SoftTip이 소유**하고 이 애드온은 그 십자선을 공유한다(아래 "두 애드온 동시 사용" 참고). SoftTip이 없으면 예전처럼 자체 십자선 프레임(`CPEQCrosshairFrame`)과 전용 블프 파일(`assets/crosshairDefault*.blp`)을 사용한다. 이 애드온은 어떤 경우에도 자체 툴팁 프레임을 만들지 않는다. 단, 크로스바 Y 슬롯 아이콘의 호버 툴팁은 Blizzard 전역 `GameTooltip`을 **표시용으로만** 사용한다.

## 설치 / 바인딩

- `Interface/AddOns/ConsolePort_SmartExtraButton/`에 넣고 활성화한다.
- 이 애드온이 로드되면 `PAD4`(Y) 오버라이드 바인딩을 **자기 버튼**(`CPEQButton`)으로 건다. 기존 `ALT-PAD4`(RB+Y) 오버라이드는 설치 시 제거된다.
- 별도로 게임 내 바인딩을 손댈 필요 없다. `/cpsmart bind off`는 이 애드온의 오버라이드만 해제하며, 게임·ConsolePort·ExtraQuestButton의 원래 바인딩은 건드리지 않으므로 원래 동작이 복원된다.
- 이전 폴더 `AddOns/ConsolePort_ExtraQuestButton/`이 남아 있으면 두 벌이 동시에 로드된다. 배포 스크립트는 이 폴더를 **삭제하지 않고 경고만** 출력한다. 정리는 사용자 승인 후 수동으로 한다.

## 바인딩 재적용과 폴백 모드

ConsolePort는 게임패드 바인딩을 스스로 다시 쓴다(`Controller/Layers.lua`의 `SetOverrideBindingClick(proxy, false, chord..button, proxy:GetName())`). 또 `Controller/Input.lua`에서 `SetOverrideBinding*` 계열을 `hooksecurefunc`로 감시한다. 그래서 이 애드온이 건 오버라이드가 로드 직후나 지역 이동 때 덮이거나 초기화될 수 있다.

대응:

- `SetOverrideBindingClick` / `SetOverrideBinding`을 `hooksecurefunc`로 감시하고, PAD4 관련 변경이 감지되면 **다음 프레임에 한 번** 재적용한다(`C_Timer.After(0, ...)`).
- 재적용은 `PLAYER_ENTERING_WORLD`, `PLAYER_REGEN_ENABLED`, `ZONE_CHANGED*`, `ADDON_LOADED(ConsolePort)` 에서도 수행한다.
- 재진입 가드 플래그로 우리 자신의 `SetOverrideBindingClick` 호출이 훅을 다시 타 무한 루프가 되지 않게 한다. 전투 중에는 재적용하지 않고 `pending`으로 미룬다.
- 버튼은 `RegisterForClicks('LeftButtonUp')`만 등록한다(다운/업 중복 클릭 방지). 오버라이드 대상이므로 `Enable()` + `Show()` 상태를 유지한다. 화면에 텍스처가 없어 "표시" 비용은 없으며, 숨김 상태의 보호 버튼은 오버라이드 클릭 대상으로 신뢰할 수 없기 때문에 `SetAlpha(0)`+`Hide()`로 대체하지 않는다.

키 모드(`/cpsmart bind`):

| 값 | 동작 |
|---|---|
| `pad4` (기본) | `PAD4`(Y) → `CPEQButton` 오버라이드 |
| `alt` | `ALT-PAD4`(RB+Y) → `CPEQButton` 오버라이드 (pad4가 계속 무반응일 때 교차 확인용) |
| `off` | 이 애드온의 오버라이드 해제 |

`/cpsmart bind on|off`는 예전 별칭으로 계속 동작한다(`on`=`pad4`, `off`=`off`).

`/cpsmart bind`(인자 없음)는 **읽기 전용** 진단을 출력한다.

```
CPEQ bind: mode=pad4 key=PAD4 action=<GetBindingAction('PAD4')> match=yes|no|unknown extraKey=<GetBindingKey('EXTRAACTIONBUTTON1')>
CPEQ bind: button=CPEQButton shown=true enabled=true type=macro step=1 macrotext=<앞부분>
CPEQ bind: reapplies=<n> lastReapply=<n.ns> crosshair=shared(SoftTip)|own
CPEQ bind: hint=<판정 힌트>
```

`match=no`면 `action` 값이 우리 버튼이 아니라는 뜻이므로 다른 애드온이 PAD4를 덮은 것이다. `alt` 모드로 교차 확인하거나 이 4줄을 그대로 보고하면 된다.

## 사용법

```
/cpsmart spell <이름|ID>  사용할 AoE 주문 지정 (예: /cpsmart spell 12345)
/cpsmart item             퀘스트 아이템 모드로 전환
/cpsmart reset            두 단계 시퀀스를 1단계로 되돌림
/cpsmart status           모드/캐스트모드/주문/아이템/바인딩/앵커/타겟 상태 출력
/cpsmart diag             커서/십자선 진단 전체 출력 (읽기 전용)
/cpsmart dump             CPEQDB.diag 저장 스냅샷 요약 출력 (읽기 전용, 10줄 이내)
/cpsmart cursor           /cpsmart diag 와 동일 (진단 전용, 앵커를 바꾸지 않음)
/cpsmart cvars            두 타게팅 CVar 의 현재값/목표값/기록 여부 출력 (읽기 전용)
/cpsmart anchor cursor    두 번째 누름을 [@cursor] 에 시전 (기본값)
/cpsmart anchor target    두 번째 누름을 [@target] 에 시전 (수동 폴백)
/cpsmart target           /cpsmart anchor target 의 짧은 별칭
/cpsmart castmode soft|aim  1번 누름 방식 (기본 soft, 아래 참고)
/cpsmart extra auto|on|off  기타행동 분기 (기본 auto, 아래 참고)
/cpsmart bind pad4|alt|off 키 오버라이드 모드 (기본 pad4, 아래 참고)
/cpsmart bind            바인딩 진단 출력 (읽기 전용)
/cpsmart icon on|off      크로스바 Y 슬롯 아이콘 표시 (기본 on)
/cpsmart xhair on|off     십자선 점유/표시 제어 (기본 on, CPEQDB 저장)
/cpsmart y <0.01..0.99>   CursorCenteredYPos CVar 를 즉시 변경하고 십자선 재배치
```

`/cpsb`, `/cpeq` 도 같은 명령의 대표 별칭이다(대표 명령은 `/cpsmart`). 설정은 `CPEQDB`(캐릭터별 SavedVariables)에 저장된다. 이전 이름 `CPSEBDB` 는 최초 로드 시 한 번 승계되고 이후 사용하지 않는다.

## 두 애드온 동시 사용 권장 구성

| 애드온 | 역할 |
|---|---|
| `ConsolePort_SoftTip` | **십자선 소유자** + mouseover 툴팁 |
| `ConsolePort_SmartExtraButton` | Y(PAD4) 두 단계 시전 + 크로스바 Y 아이콘 |

- `ConsolePort_SmartExtraButton`은 로드 시 `_G.CPSoftTip`이 있으면 자체
  `CPEQCrosshairFrame`을 **만들지 않고**
  `CPSoftTip:AcquireCrosshair('ConsolePort_SmartExtraButton')`로 같은 십자선을
  점유한다.
- SoftTip이 나중에 로드되면 `ADDON_LOADED`에서 감지해 자체 프레임을 **숨기고**
  공유로 전환한다. SoftTip이 없으면 기존처럼 자체 십자선을 유지한다.
- 툴팁은 한 곳만 그린다. SoftTip은 mouseover 대상 툴팁만, 이 애드온은 크로스바
  아이콘 호버에 Blizzard 전역 `GameTooltip`만 쓴다.
- 공유 모드에서 `xhair=on/off`는 SoftTip 십자선에 대한 **이 애드온의 점유**만
  바꾼다. SoftTip 자신의 점유가 남아 있으면 십자선은 계속 보인다. 완전히 끄려면
  `/cpsofttip off`.
- `status` 의 `crosshair=` 값은 `shared(SoftTip)` 또는 `own` 이다.
- `ConsolePort_CombatModeCrosshair`는 두 애드온이 모두 대체하므로 비활성화한다.

## 두 번 누르기 동작

보호된(secure) 환경에서 `SpellIsTargeting()`은 읽을 수 없으므로, 상태 판별 대신 단계를 **무조건 1 → 2 → 1**로 진행한다. 1번 누름 방식은 `/cpsmart castmode`(기본 `soft`)로 정한다.

### `castmode=soft` (기본)

1번 누름 매크로는 아래 순서를 그대로 담는다. 위 조건이 false면 다음 줄로 넘어가고, 어느 조건도 맞지 않으면 마지막 줄 때문에 게임이 자체 조준 모드로 들어간다. 그래서 지상 지정 스킬이 `@softenemy`를 거부해도 2번 누름 조준 흐름은 그대로 유지된다.

```
/click [extrabar] ExtraActionButton1
/stopmacro [extrabar]
/cast [@target,harm,exists,nodead] <이름>
/cast [@softenemy,exists,harm,nodead] <이름>
/cast [@softinteract,exists] <이름>
/cast <이름>
```

- **수동 타겟 우선.** RT로 잡아 둔 대상이 해로운 대상이면 그 대상을 쓴다. 아군이거나 해롭지 않으면 `[@target,harm,...]` 조건이 false가 되어 건너뛰며, **타겟은 해제·변경되지 않는다.**
- `/target`, `/cleartarget`, `/targetenemy`, `/startattack` 같은 타겟 변경 명령은 매크로에 넣지 않는다.
- 아이템 모드는 같은 순서를 `/use`로 쓴다. 아이템을 못 찾아 `/click ExtraQuestButton`/`ExtraActionButton1`로 폴백할 때는 조건 없이 그대로 클릭한다.
- 2번 누름은 두 모드 모두 `/stopspelltarget` + `[@cursor]`(앵커가 `target`이면 `[@target]`)로 즉시 시전한다.

### `castmode=aim`

1번 누름은 기존처럼 대상 지정만 시작한다(`/cast <이름>`, `/use item:ID`). 2번 누름은 `soft`와 동일하다.

| 모드 | 1번 누름 (`soft`, 기본) | 1번 누름 (`aim`) | 2번 누름 (`anchor=cursor`) |
|---|---|---|---|
| 주문 | `[@target]` → `[@softenemy]` → `[@softinteract]` → bare `/cast` | `/cast <이름>` — 대상 지정 시작 | `/stopspelltarget` + `/cast [@cursor] <이름>` |
| 아이템 | `[@target]` → `[@softenemy]` → `[@softinteract]` → bare `/use` | `/use item:ID` — 대상 지정 시작 | `/stopspelltarget` + `/use [@cursor] item:ID` |

SoftTip이 `CursorCenteredYPos` 높이에 십자선을 그리므로 커서와 십자선이 일치한다. 그래서 기본 앵커는 `@cursor` 다. 커서가 어긋나는 환경에서는 `/cpsmart anchor target` 으로 현재 대상 시전으로 바꿀 수 있다. 이전 버전이 저장한 `target` 값은 **1회** `cursor` 로 마이그레이션되며 `status` 에 `anchor=cursor (migrated)` 로 표시된다. 마이그레이션 후 사용자가 직접 고른 `target` 은 다시 바뀌지 않는다.

앵커·castmode 변경은 보호 속성 재기록이므로 **전투 밖에서만** 적용된다. 전투 중에 바꾸면 값은 저장되고 `pending` 으로 표시된 뒤 전투 종료(`PLAYER_REGEN_ENABLED`) 때 다시 찍힌다.

## 기타행동(ExtraActionButton1) 통합

Y 단독은 원래 `EXTRAACTIONBUTTON1` 이므로, 기타행동이 떠 있을 때 그 동작이 계속 동작해야 한다. 이 애드온은 `IsShown()` 폴링이나 전투 중 보호 속성 교체를 하지 않고, **보안 매크로 조건 `[extrabar]`** 를 1번 누름 매크로에 넣는다. 조건은 클라이언트가 실행 시점에 판정하므로 전투 중에도 확실히 동작한다.

`/cpsmart extra` 값:

| 값 | 1번 누름 매크로 앞부분 | 의미 |
|---|---|---|
| `auto` (기본) | `/click [extrabar] ExtraActionButton1`<br>`/stopmacro [extrabar]` | 기타행동이 떠 있으면 그것만 실행하고 시퀀스를 시작하지 않음. 아니면 기존 1단계 실행 |
| `on` | `/click ExtraActionButton1`<br>`/stopmacro` | 조건 없이 항상 기타행동 클릭 후 중단 |
| `off` | (없음) | 기존 1단계만 실행 |

2번 누름은 어느 모드에서도 기존 시전 단계(`/stopspelltarget` + `[@cursor]`)다. `auto`/`on`/`off` 변경은 매크로 텍스트 재기록이므로 전투 중에는 보류되고 전투 종료 때 적용된다. 반면 이미 찍힌 `[extrabar]` 조건의 판정은 전투 중에도 그대로 동작한다.

## 아이템 해석 우선순위 (전투 밖에서만)

1. 퀘스트 로그를 **읽기 전용**으로 직접 훑는다(`C_QuestLog.GetQuestLogSpecialItemInfo` 등). ExtraQuestButton이 없어도 이 경로만으로 동작한다.
2. `ExtraQuestButton`이 **로드된 경우에만** 그 `item` 속성을 읽는다(`C_AddOns.IsAddOnLoaded` 확인).
3. 그래도 없고 `ExtraQuestButton`이 로드돼 있으면 `/click ExtraQuestButton` 을 매크로에 넣는다.
4. `ExtraQuestButton`이 없으면 `/click ExtraActionButton1` 만 사용한다. 로드되지 않은 애드온의 `/click ExtraQuestButton` 은 매크로에 넣지 않는다.

`/cpsmart status` 는 `extraQuestButton=loaded|absent`, `itemSource=questlog|eqb|fallback`, `item=` 을 표시한다. 어떤 경우에도 설정을 바꿔 아이템을 만들어내지 않는다.

## 크로스바 Y 슬롯 아이콘

ConsolePort 게임패드 바의 Y(PAD4) 슬롯 위에 현재 Y가 실행할 대상의 아이콘과 `Y` 키 힌트를 그린다.

- 슬롯 탐색 근거: ConsolePort `Model/Game/Actionbar.lua` 의 `Widget = 'ConsolePortGamepadBar%dSlot%d'`, `Controller/GamepadActions.lua` 의 `CreateActionSlotHandler(bar,index)`, 그리고 `OnNewBindings` 가 받는 바인딩 테이블. 이 애드온은 공개 API `ConsolePort:GetCurrentBindings()` 를 **읽기 전용**으로 조회해 PAD4 세트의 `ConsolePortGamepadBar%dSlot%d` 이름을 조립한다.
- 바인딩을 읽을 수 없으면 `ConsolePortGamepadBar1Slot4`, `ConsolePortGamepadBar2Slot4` 후보를 순차 확인한다. 그래도 프레임이 없으면 **아무것도 그리지 않고** `status` 에 `iconSlot=missing` 만 표시한다(추정 배치 금지).
- 아이콘 소스: `extra`(기타행동 활성) → `spell`(`C_Spell.GetSpellTexture`/`GetSpellTexture`) → `item`(`GetItemIcon`) → `none`. `extra=auto` 는 `ExtraActionButton1:IsShown()` 을 표시용으로만 pcall 확인한다(보호 속성 교체에는 사용하지 않음).
- 갱신: 아이템/주문 변경, 퀘스트 로그 갱신, `ACTIONBAR_UPDATE_STATE`, `SPELLS_CHANGED`, `PLAYER_ENTERING_WORLD`, 전투 종료. 아이콘 프레임은 보호 슬롯에 앵커되므로 **전투 중 갱신은 보류**되고 전투 종료 후 반영된다.
- 툴팁: 오버레이 `OnEnter` → 전역 `GameTooltip:SetOwner(overlay,'ANCHOR_RIGHT')` 후 아이템은 `SetItemByID`, 주문은 `SetSpellByID`. `OnLeave` → `GameTooltip:Hide()`. 실패는 pcall 로 무시한다. **전역 GameTooltip 금지 규칙은 SoftTip 소유 툴팁에 대한 것이며, 여기서는 Blizzard 기본 툴팁을 표시용으로 쓰는 것이 의도된 예외다.** 새 툴팁 프레임은 만들지 않는다.
- `/cpsmart icon off` 는 오버레이를 숨기고 `CPEQDB.icon=false` 로 저장한다. `status` 는 `iconSlot`, `iconSource`, `iconTexture`, `icon=on|off` 를 출력한다.

## 십자선 (공유 우선, 없으면 자체)

- `_G.CPSoftTip`(ConsolePort_SoftTip)이 있으면 **자체 프레임을 만들지 않고** SoftTip 십자선을 점유한다. 점유 키는 `ConsolePort_SmartExtraButton`.
- SoftTip이 없으면 자체 십자선 프레임(`CPEQCrosshairFrame`)을 만든다. 텍스처는 이 애드온 폴더의 `assets/crosshairDefault.blp` / `assets/crosshairDefault-hit.blp`(크기 64, 알파 0.8, 배율 1 → 0.9 애니메이션).
- 자체 모드의 Y 위치는 `CursorCenteredYPos` CVar 에서 읽는다. 값이 없거나 `0` 이하 / `1` 초과면 `0.6` 으로 폴백한다.
- 자체 모드의 색은 소프트 타깃 이벤트(`PLAYER_SOFT_ENEMY_CHANGED`, `PLAYER_SOFT_INTERACT_CHANGED`)로 결정한다. 적은 빨강, 아군은 초록, 오브젝트는 노랑, 대상 없음은 흰색. 이 이벤트는 **기존 이벤트 프레임**(`CPEQEvents`)에 등록하며 별도 이벤트 프레임을 만들지 않는다.
- `/cpsmart xhair off` 는 자체 모드에서 십자선을 숨기고 `CPEQDB.xhair=false` 로 저장한다. 공유 모드에서는 이 애드온의 점유만 해제한다(SoftTip 자체 점유는 유지).
- `/cpsmart y 0.4` 는 `CursorCenteredYPos` CVar 만 `0.4` 로 바꾼다. `0.01..0.99` 밖의 값은 거부한다. **다른 CVar 나 ConsolePort 설정은 건드리지 않는다.** 공유 모드에서 SoftTip의 재배치는 SoftTip의 다음 Layout(이벤트/슬래시)에서 반영된다.

### 툴팁 소유권

이 애드온은 툴팁 프레임을 만들지 않는다. SoftTip이 mouseover 대상 툴팁을 그리고, 이 애드온은 크로스바 아이콘 호버에 Blizzard 전역 `GameTooltip` 만 표시용으로 쓴다.

## 두 개의 타게팅 CVar 영구 적용 (게임 재시작에도 유지)

이 애드온은 **오직 두 개의 게임 CVar** 만 로드 시 기록한다.

| CVar | 기록값 | 이유 |
|---|---|---|
| `GamePadCursorCenteredEmulation` | `1` | 게임 커서를 숨겨 십자선이 가리키는 지점만 남긴다. |
| `CursorCenteredYPos` | `0.675` | 십자선을 원래 높이에 둔다. |

이미 값이 맞으면 아무것도 쓰지 않는다. 전투 중에는 기록하지 않고 전투 종료 때까지 보류한다. 기록 내역은 `/cpsmart cvars` 로 확인할 수 있다(읽기 전용).

**그 밖의 설정은 절대 건드리지 않는다.** `GamePadCursorCentering`, `mouseAlwaysCentered`, 그 어떤 `ConsolePortSettings` / ConsolePort SavedVariables 값도 쓰지 않는다. ConsolePort 읽기는 아이콘 슬롯 조회(`GetCurrentBindings`)뿐이다. 이 애드온이 만드는 것은 **자기 프레임 / 자기 `CPEQDB` / 자기 키 오버라이드 바인딩 / 위 두 CVar** 뿐이다.

## 제한

- 보호 환경 제약으로 대상 지정 중 여부를 알 수 없다. 두 번 연속 누르는 것이 자동 시전 제스처다.
- `castmode=soft`의 마지막 줄은 조건 불충족 시 게임 조준 모드로 들어간다. **지상 지정 스킬이 `@softenemy`를 실제로 받아들이는지는 인게임 미검증**이며, 거부하면 bare `/cast` 폴백으로 기존 조준 흐름이 된다.
- `[extrabar]` 조건은 클라이언트가 판정하므로 전투 중에도 동작하지만, `extra` / `castmode` 모드 자체를 바꾸는 것은 매크로 재기록이라 전투 밖에서만 적용된다.
- 커서가 십자선 중앙에 없으면 `[@cursor]`가 엉뚱한 곳에 시전된다. 로드 시 두 타게팅 CVar를 맞추지만 환경에 따라 어긋날 수 있다. `/cpsmart diag` 로 확인하고 `/cpsmart anchor target` 폴백을 쓴다.
- 크로스바 슬롯 이름·레이아웃은 ConsolePort 버전/설정에 따라 다를 수 있다. **인게임 검증 불가**이며, 탐색 실패 시 아이콘을 그리지 않는다. 실제 슬롯 이름이 다르면 `iconSlot=missing` 이 표시된다.
- 아이콘 오버레이는 보호 슬롯에 앵커되므로 전투 중 갱신되지 않는다.
- 퀘스트 아이템 재읽기, 주문 지정, 초기화는 전투 밖에서만 일어난다.
- toc 메타데이터: `## RequiredDeps: ConsolePort`로 애드온 목록에서 ConsolePort 하위에 묶인다.
  `## OptionalDeps: ExtraQuestButton` — **ExtraQuestButton은 선택 사항이며 없어도 동작한다.**
  아이콘은 `## IconTexture: Interface\Icons\INV_Misc_QuestionMark`(Blizzard 기본 퀘스트 아이콘, 새 파일 없음).
- 공유 십자선의 로드 순서 전환(`ADDON_LOADED`에서 SoftTip 감지)과 `crosshairOwners` 표시는 인게임 검증 전이다.

### 알려진 인게임 증상 (0.5.0 배포본)

- 증상: Y를 눌러도 반응이 없고 크로스바 아이콘만 정상 갱신됨 → 매크로/아이콘 해석은 되지만 클릭이 버튼에 전달되지 않는 상태.
- 이 버전은 원인을 단정하지 않고 **덮인 경우와 미등록 경우를 모두** 다룬다: 재적용 훅 + 이벤트 재적용 + 재진입 가드, `LeftButtonUp` 단일 클릭 등록, 버튼 표시/활성 유지, `/cpsmart bind` 읽기 전용 진단, `pad4|alt|off` 폴백.
- 인게임 검증 불가. `/cpsmart bind` 4줄 출력이 다음 판단 근거다. `match=no`면 `PAD4`가 다른 애드온에 덮인 것이고, `match=yes`인데도 무반응이면 입력 경로/전투 상태 쪽을 본다.

## 개발 / 검증

오프라인 테스트(게임·ConsolePort 설치 불필요):

```
luajit -b ConsolePort_SmartExtraButton.lua /dev/null
luajit tests/smart-extra-button.lua
```

현재 기준: `passed=541 failed=0 scenarios=98`.

## 진단 스냅샷 (자동 저장, 읽기 전용)

채팅 명령을 입력하지 않아도 상태를 확인할 수 있도록 최신 진단값을 자동으로 기록한다. 저장 위치는 **`WTF/Account/<계정ID>/SavedVariables/ConsolePort_SmartExtraButton.lua`** 의 **`CPEQDB.diag`** 이다(캐릭터별 SavedVariables, 해당 캐릭터로 로그인/로그아웃할 때 디스크에 기록).

- 갱신 시점: **강제 기록(값 비교 없음)** — 애드온 자신의 `ADDON_LOADED`, `PLAYER_LOGIN`, 세션 첫 `PLAYER_ENTERING_WORLD`(로그인·`/reload` 직후). 이후 `PLAYER_ENTERING_WORLD`, `PLAYER_REGEN_ENABLED`, `PLAYER_TARGET_CHANGED`, `PLAYER_SOFT_ENEMY_CHANGED`, `PLAYER_SOFT_INTERACT_CHANGED`, 매크로 재작성 시, 30초 간격 폴링. 마우스가 올라간 프레임은 별도로 0.25초마다 변경 시에만 갱신하되 최초 1회는 무조건 기록한다. 최근 값만 유지하며 히스토리 배열은 만들지 않는다.
- 기록 키: `version`, `loadedVersion`(실제 로드된 `M.Version`), `loadedAt`(파일 로드 시각), `savedAt`(마지막 기록 시각), `at`, `castmode`, `anchor`, `anchorSource`, `step`, `mode`, `macro1`, `macro2`, `item`, `spell`, `bindingAction`(PAD4), `bindingMatch`, `bindingKeyAlt`(ALT-PAD4), `target`, `targetHostile`, `softenemy`, `softinteract`, `mouseover`, `crosshairOwner`, `softTipFound`, `reapplies`, `lastReapply`, `hoverFrame`(마우스 프레임 이름 또는 `unnamed:<타입>`), `hoverFoci`(`GetMouseFoci()` 상위 5개), `hoverParentChain`(프레임 + 부모 3단계), `hoverTooltip`(표시 중인 `GameTooltipTextLeft1`). hover 4키는 값이 없을 때도 `false` 로 남겨 항상 파일에 존재한다. `errors`(최근 5개)는 강제 기록에서도 유지된다. SV의 `loadedVersion` 이 설치 버전과 다르면 새 빌드가 아직 로드/리로드되지 않은 것이다.
- 오류는 **`CPEQDB.diag.errors`** 에 최근 5개까지 `{at, msg}` 로 남는다. pcall 실패만 기록하며 전역 error 핸들러는 교체하지 않는다.
- 스냅샷은 타겟·바인딩·매크로·CVar·ConsolePort 설정을 바꾸지 않는다(읽기만). `/cpsmart dump` 는 이 스냅샷을 10줄 이내로 요약 출력한다(선택).

## 저장소 안내

- `AGENTS.md` — 개발 루프, 배포 경로, 금지 규칙
- `docs/design.md` — 시퀀스·앵커·기타행동·아이콘·공유 십자선 결정과 폐기한 대안
- `CHANGELOG.md` — 커밋 이력과 미검증 항목
- `tests/smart-extra-button.lua` — 게임 없이 검증하는 스텁 하네스

배포 스크립트 기본 대상:
`/home/Miriam/ShareDrive/Games/World of Warcraft/_retail_/Interface/AddOns/ConsolePort_SmartExtraButton/`
런타임 파일은 `lua`, `toc`, `assets/`만 복사한다.
