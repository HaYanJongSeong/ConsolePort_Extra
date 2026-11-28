# ConsolePort Extra Quest Button

ConsolePort 자식 애드온. **Y(PAD4)** 한 버튼으로 퀘스트 아이템과 사용자가 지정한 광역(AoE) 주문을 처리하고, 기타행동(ExtraActionButton1)이 떠 있을 때는 그 행동도 함께 처리한다. 두 번 누르면 십자선(crosshair) 위치에 즉시 시전한다.

`ConsolePort_CombatModeCrosshair`의 십자선 기능을 이 애드온 하나로 합병했다. 자체 십자선 프레임(`CPEQCrosshairFrame`)과 전용 블프 파일(`assets/crosshairDefault*.blp`)을 포함하며, 소프트 타깃 반응에 따라 색이 바뀐다. SoftTip 툴팁은 만들지 않는다. 단, 크로스바 Y 슬롯 아이콘의 호버 툴팁은 Blizzard 전역 `GameTooltip`을 **표시용으로만** 사용한다(아래 참고).

## 설치 / 바인딩

- `Interface/AddOns/ConsolePort_ExtraQuestButton/`에 넣고 활성화한다.
- 이 애드온이 로드되면 `PAD4`(Y) 오버라이드 바인딩을 **자기 버튼**(`CPEQButton`)으로 건다. 기존 `ALT-PAD4`(RB+Y) 오버라이드는 설치 시 제거된다.
- 별도로 게임 내 바인딩을 손댈 필요 없다. `/cpeq bind off`는 이 애드온의 오버라이드만 해제하며, 게임·ConsolePort·ExtraQuestButton의 원래 바인딩은 건드리지 않으므로 원래 동작이 복원된다.

## 사용법

```
/cpeq spell <이름|ID>     사용할 AoE 주문 지정 (예: /cpeq spell 12345)
/cpeq item                퀘스트 아이템 모드로 전환
/cpeq reset               두 단계 시퀀스를 1단계로 되돌림
/cpeq status              모드/주문/아이템/바인딩/앵커/기타행동/아이콘 상태 출력
/cpeq diag                커서/십자선 진단 전체 출력 (읽기 전용)
/cpeq cursor              /cpeq diag 와 동일 (진단 전용, 앵커를 바꾸지 않음)
/cpeq cvars               두 타게팅 CVar 의 현재값/목표값/기록 여부 출력 (읽기 전용)
/cpeq anchor cursor       두 번째 누름을 [@cursor] 에 시전 (기본값)
/cpeq anchor target       두 번째 누름을 [@target] 에 시전 (수동 폴백)
/cpeq target              /cpeq anchor target 의 짧은 별칭
/cpeq extra auto|on|off   기타행동 분기 (기본 auto, 아래 참고)
/cpeq bind on|off         PAD4 오버라이드 적용/해제
/cpeq icon on|off         크로스바 Y 슬롯 아이콘 표시 (기본 on)
/cpeq xhair on|off        십자선 표시 켜기/끄기 (기본 on, CPEQDB 에 저장)
/cpeq y <0.01..0.99>      CursorCenteredYPos CVar 를 즉시 변경하고 십자선 재배치
```

`/cpsmart`, `/cpsb` 도 같은 명령의 별칭이다. 설정은 `CPEQDB`(캐릭터별 SavedVariables)에 저장된다. 이전 이름 `CPSEBDB` 는 최초 로드 시 한 번 승계되고 이후 사용하지 않는다.

## 두 번 누르기 동작

보호된(secure) 환경에서 `SpellIsTargeting()`은 읽을 수 없으므로, 상태 판별 대신 단계를 **무조건 1 → 2 → 1**로 진행한다.

| 모드 | 1번 누름 | 2번 누름 (`anchor=cursor`, 기본) |
|---|---|---|
| 주문 | `/cast <이름>` — 대상 지정 시작 / 조준점 표시 | `/stopspelltarget` + `/cast [@cursor] <이름>` |
| 아이템 | `/use item:ID` — 대상 지정 시작 | `/stopspelltarget` + `/use [@cursor] item:ID` |

SoftTip이 `CursorCenteredYPos` 높이에 십자선을 그리므로 커서와 십자선이 일치한다. 그래서 기본 앵커는 `@cursor` 다. 커서가 어긋나는 환경에서는 `/cpeq anchor target` 으로 현재 대상 시전으로 바꿀 수 있다. 이전 버전이 저장한 `target` 값은 **1회** `cursor` 로 마이그레이션되며 `status` 에 `anchor=cursor (migrated)` 로 표시된다. 마이그레이션 후 사용자가 직접 고른 `target` 은 다시 바뀌지 않는다.

앵커 변경은 보호 속성 재기록이므로 **전투 밖에서만** 적용된다. 전투 중에 바꾸면 값은 저장되고 `pending` 으로 표시된 뒤 전투 종료(`PLAYER_REGEN_ENABLED`) 때 다시 찍힌다.

## 기타행동(ExtraActionButton1) 통합

Y 단독은 원래 `EXTRAACTIONBUTTON1` 이므로, 기타행동이 떠 있을 때 그 동작이 계속 동작해야 한다. 이 애드온은 `IsShown()` 폴링이나 전투 중 보호 속성 교체를 하지 않고, **보안 매크로 조건 `[extrabar]`** 를 1번 누름 매크로에 넣는다. 조건은 클라이언트가 실행 시점에 판정하므로 전투 중에도 확실히 동작한다.

`/cpeq extra` 값:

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

`/cpeq status` 는 `extraQuestButton=loaded|absent`, `itemSource=questlog|eqb|fallback`, `item=` 을 표시한다. 어떤 경우에도 설정을 바꿔 아이템을 만들어내지 않는다.

## 크로스바 Y 슬롯 아이콘

ConsolePort 게임패드 바의 Y(PAD4) 슬롯 위에 현재 Y가 실행할 대상의 아이콘과 `Y` 키 힌트를 그린다.

- 슬롯 탐색 근거: ConsolePort `Model/Game/Actionbar.lua` 의 `Widget = 'ConsolePortGamepadBar%dSlot%d'`, `Controller/GamepadActions.lua` 의 `CreateActionSlotHandler(bar,index)`, 그리고 `OnNewBindings` 가 받는 바인딩 테이블. 이 애드온은 공개 API `ConsolePort:GetCurrentBindings()` 를 **읽기 전용**으로 조회해 PAD4 세트의 `ConsolePortGamepadBar%dSlot%d` 이름을 조립한다.
- 바인딩을 읽을 수 없으면 `ConsolePortGamepadBar1Slot4`, `ConsolePortGamepadBar2Slot4` 후보를 순차 확인한다. 그래도 프레임이 없으면 **아무것도 그리지 않고** `status` 에 `iconSlot=missing` 만 표시한다(추정 배치 금지).
- 아이콘 소스: `extra`(기타행동 활성) → `spell`(`C_Spell.GetSpellTexture`/`GetSpellTexture`) → `item`(`GetItemIcon`) → `none`. `extra=auto` 는 `ExtraActionButton1:IsShown()` 을 표시용으로만 pcall 확인한다(보호 속성 교체에는 사용하지 않음).
- 갱신: 아이템/주문 변경, 퀘스트 로그 갱신, `ACTIONBAR_UPDATE_STATE`, `SPELLS_CHANGED`, `PLAYER_ENTERING_WORLD`, 전투 종료. 아이콘 프레임은 보호 슬롯에 앵커되므로 **전투 중 갱신은 보류**되고 전투 종료 후 반영된다.
- 툴팁: 오버레이 `OnEnter` → 전역 `GameTooltip:SetOwner(overlay,'ANCHOR_RIGHT')` 후 아이템은 `SetItemByID`, 주문은 `SetSpellByID`. `OnLeave` → `GameTooltip:Hide()`. 실패는 pcall 로 무시한다. **전역 GameTooltip 금지 규칙은 SoftTip 소유권에 대한 것이며, 여기서는 Blizzard 기본 툴팁을 표시용으로 쓰는 것이 의도된 예외다.** 새 툴팁 프레임은 만들지 않는다.
- `/cpeq icon off` 는 오버레이를 숨기고 `CPEQDB.icon=false` 로 저장한다. `status` 는 `iconSlot`, `iconSource`, `iconTexture`, `icon=on|off` 를 출력한다.

## 십자선 (ConsolePort_CombatModeCrosshair 합병)

- 이 애드온이 **자기 십자선 프레임**(`CPEQCrosshairFrame`)을 만든다. 프레임 이름이 원본과 다르므로 옛 애드온과 충돌하지 않는다.
- 텍스처는 이 애드온 폴더의 `assets/crosshairDefault.blp` / `assets/crosshairDefault-hit.blp` 를 쓴다(크기 64, 알파 0.8, 배율 1 → 0.9 애니메이션 유지).
- Y 위치는 `CursorCenteredYPos` CVar 에서 읽는다. 값이 없거나 `0` 이하 / `1` 초과면 `0.6` 으로 폴백한다.
- 색은 소프트 타깃 이벤트(`PLAYER_SOFT_ENEMY_CHANGED`, `PLAYER_SOFT_INTERACT_CHANGED`)로 결정한다. 적은 빨강, 아군은 초록, 오브젝트는 노랑, 대상 없음은 흰색(기본 텍스처)이다. 이 이벤트는 **기존 이벤트 프레임**(`CPEQEvents`)에 등록하며 별도 이벤트 프레임을 만들지 않는다.
- `/cpeq xhair off` 는 십자선을 숨기고 `CPEQDB.xhair=false` 로 저장한다. 기본값은 `on` 이다.
- `/cpeq y 0.4` 는 `CursorCenteredYPos` CVar 만 `0.4` 로 바꾸고 십자선을 즉시 재배치한다. `0.01..0.99` 밖의 값은 거부한다. **다른 CVar 나 ConsolePort 설정은 건드리지 않는다.**

### 툴팁 소유권

SoftTip 툴팁은 ConsolePort가 이미 제공한다. 이 애드온은 SoftTip 툴팁을 만들지 않는다. 크로스바 아이콘 오버레이의 호버 툴팁만 위 절처럼 Blizzard 전역 `GameTooltip` 을 사용한다.

## 두 개의 타게팅 CVar 영구 적용 (게임 재시작에도 유지)

이 애드온은 **오직 두 개의 게임 CVar** 만 로드 시 기록한다.

| CVar | 기록값 | 이유 |
|---|---|---|
| `GamePadCursorCenteredEmulation` | `1` | 게임 커서를 숨겨 십자선이 가리키는 지점만 남긴다. |
| `CursorCenteredYPos` | `0.675` | 십자선을 원래 높이에 둔다. |

이미 값이 맞으면 아무것도 쓰지 않는다. 전투 중에는 기록하지 않고 전투 종료 때까지 보류한다. 기록 내역은 `/cpeq cvars` 로 확인할 수 있다(읽기 전용).

**그 밖의 설정은 절대 건드리지 않는다.** `GamePadCursorCentering`, `mouseAlwaysCentered`, 그 어떤 `ConsolePortSettings` / ConsolePort SavedVariables 값도 쓰지 않는다. ConsolePort 읽기는 아이콘 슬롯 조회(`GetCurrentBindings`)뿐이다. 이 애드온이 만드는 것은 **자기 프레임 / 자기 `CPEQDB` / 자기 키 오버라이드 바인딩 / 위 두 CVar** 뿐이다.

## 제한

- 보호 환경 제약으로 대상 지정 중 여부를 알 수 없다. 두 번 연속 누르는 것이 자동 시전 제스처다.
- `[extrabar]` 조건은 클라이언트가 판정하므로 전투 중에도 동작하지만, `extra` 모드 자체를 바꾸는 것은 매크로 재기록이라 전투 밖에서만 적용된다.
- 커서가 십자선 중앙에 없으면 `[@cursor]`가 엉뚱한 곳에 시전된다. 로드 시 두 타게팅 CVar를 맞추지만 환경에 따라 어긋날 수 있다. `/cpeq diag` 로 확인하고 `/cpeq anchor target` 폴백을 쓴다.
- 크로스바 슬롯 이름·레이아웃은 ConsolePort 버전/설정에 따라 다를 수 있다. **인게임 검증 불가**이며, 탐색 실패 시 아이콘을 그리지 않는다. 실제 슬롯 이름이 다르면 `iconSlot=missing` 이 표시된다.
- 아이콘 오버레이는 보호 슬롯에 앵커되므로 전투 중 갱신되지 않는다.
- 퀘스트 아이템 재읽기, 주문 지정, 초기화는 전투 밖에서만 일어난다.
- `X-Dependency`는 안내용이며 하드 의존성이 아니다. **ExtraQuestButton은 선택 사항이며 없어도 동작한다.**

## 개발 / 검증

오프라인 테스트(게임·ConsolePort 설치 불필요):

```
luajit -b ConsolePort_ExtraQuestButton.lua /dev/null
luajit tests/extra-quest-button.lua
```

현재 기준: `passed=354 failed=0 scenarios=67`.

## 저장소 안내

- `AGENTS.md` — 개발 루프, 배포 경로, 금지 규칙
- `docs/design.md` — 시퀀스·앵커·기타행동·아이콘 결정과 폐기한 대안
- `CHANGELOG.md` — 커밋 이력과 미검증 항목
- `tests/extra-quest-button.lua` — 게임 없이 검증하는 스텁 하네스

배포 스크립트 기본 대상:
`/home/Miriam/ShareDrive/Games/World of Warcraft/_retail_/Interface/AddOns/ConsolePort_ExtraQuestButton/`
런타임 파일은 `lua`, `toc`, `assets/`만 복사한다.
