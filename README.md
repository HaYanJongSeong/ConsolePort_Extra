# ConsolePort Smart Extra Button

ConsolePort 자식 애드온. **RB+Y**(= `ALT-PAD4`) 한 버튼으로 퀘스트 아이템과 사용자가 지정한 광역(AoE) 주문을 모두 처리한다. 두 번 누르면 십자선(crosshair) 위치에 즉시 시전한다.

`ConsolePort_CombatModeCrosshair`의 십자선 기능을 이 애드온 하나로 합병했다. 자체 십자선 프레임(`CPSEBCrosshairFrame`)과 전용 블프 파일(`assets/crosshairDefault*.blp`)을 포함하며, 소프트 타깃 반응에 따라 색이 바뀐다. 툴팁은 만들지 않는다(아래 참고).

## 설치 / 바인딩

- `Interface/AddOns/ConsolePort_SmartExtraButton/`에 넣고 활성화한다.
- 이 애드온이 로드되면 `ALT-PAD4` 오버라이드 바인딩을 **자기 버튼**(`CPSEBSmartButton`)으로 건다. 기존 `bind ALT-PAD4 EXTRAQUESTBUTTON`을 대체한다.
- 별도로 게임 내 바인딩을 손댈 필요 없다.

## 사용법

```
/cpsmart spell <이름|ID>   사용할 AoE 주문 지정 (예: /cpsmart spell 12345)
/cpsmart item              퀘스트 아이템 모드로 전환
/cpsmart reset             두 단계 시퀀스를 1단계로 되돌림
/cpsmart status            현재 모드 / 주문 / 아이템 / 단계 / 바인딩 + 앵커 + 커서 진단 출력
/cpsmart diag              커서/십자선 진단 전체 출력 (읽기 전용)
/cpsmart cursor            /cpsmart diag 와 동일 (진단 전용, 앵커를 바꾸지 않음)
/cpsmart cvars             두 타게팅 CVar 의 현재값/목표값/기록 여부 출력 (읽기 전용)
/cpsmart anchor cursor     두 번째 누름을 [@cursor] 에 시전 (폴백)
/cpsmart anchor target     두 번째 누름을 [@target] 에 시전 (기본값)
/cpsmart target            /cpsmart anchor target 의 짧은 별칭
/cpsmart xhair on|off      십자선 표시 켜기/끄기 (기본 on, CPSEBDB 에 저장)
/cpsmart y <0.01..0.99>    CursorCenteredYPos CVar 를 즉시 변경하고 십자선 재배치
```

`/cpsb` 도 같은 명령의 별칭이다. 설정은 `CPSEBDB`(캐릭터별 SavedVariables)에 저장된다. 앵커도 여기에 `anchor` 값으로 저장되며, 코드 기본값은 `target`이다. `cursor` / `target` 외의 값은 `target`으로 처리된다.

주의: `/cpsmart cursor` 는 **진단 별칭 그대로**다. 앵커를 바꾸려면 `/cpsmart anchor cursor` 를 써야 한다.

## 두 번 누르기 동작

보호된(secure) 환경에서 `SpellIsTargeting()`은 읽을 수 없으므로, 상태 판별 대신 단계를 **무조건 1 → 2 → 1**로 진행한다.

| 모드 | 1번 누름 | 2번 누름 (`anchor=target`, 기본) | 2번 누름 (`anchor=cursor`, 폴백) |
|---|---|---|---|
| 주문 | `/cast <이름>` — 대상 지정 시작 / 조준점 표시 | `/stopspelltarget` + `/cast [@cursor] <이름>` — 커서(십자선)에 즉시 시전 | `/stopspelltarget` + `/cast [@target] <이름>` — 현재 대상에 시전 |
| 아이템 | `/use item:ID` — 대상 지정 시작 | `/stopspelltarget` + `/use [@cursor] item:ID` — 십자선에 즉시 시전 | `/stopspelltarget` + `/use [@target] item:ID` — 현재 대상에 시전 |

### 두 번째 누름 앵커 (`@cursor` vs `@target`)

기본은 `@target` 다. 십자선을 원래 높이(0.675)에 두면 커서와 세로로 약 140px 어긋나므로, 사용자가 `@target` 앵커를 선택했다. `@cursor`는 예전 동작이 필요할 때 `/cpsmart anchor cursor`로 되돌리는 폴백이다.

`@target` 는 커서와 십자선이 어긋날 때(`/cpsmart diag` 의 `dx`/`dy` 가 큼) 시도하는 **실험 옵션**이다. 커서 좌표 대신 현재 대상을 기준으로 광역 주문을 시전한다. 지상 대상 주문에 따라 `@target` 를 거부할 수 있으므로 **반드시 게임에서 직접 확인**해야 한다. 앵커를 바꾸는 것 자체는 설정이나 CVar 를 쓰지 않는다(로드 시 적용되는 두 개의 타게팅 CVar 는 아래 절 참고).

앵커 변경은 보호 속성 재기록이므로 **전투 밖에서만** 적용된다. 전투 중에 바꾸면 값은 저장되고 `pending` 으로 표시된 뒤 전투 종료(`PLAYER_REGEN_ENABLED`) 때 주문·아이템 매크로가 함께 다시 찍힌다.

### 아이템 ID 해석 우선순위 (전투 밖에서만)

1. `ExtraQuestButton`(p3lim) 전역 버튼의 `item` 속성을 읽는다(기존 동작).
2. 없으면 퀘스트 로그를 **읽기 전용**으로 직접 훑는다(`C_QuestLog`의 questID 시그니처, 또는 클래식 전역 `GetQuestLogSpecialItemInfo(index)` 시그니처). 첫 번째 유효한 아이템을 쓴다.
3. 그래도 없으면 `/click ExtraQuestButton`으로 원래 애드온에 넘긴다. `ExtraQuestButton` 전역 버튼 자체가 없을 때만 두 번째 줄로 `/click ExtraActionButton1`도 함께 시도한다.

따라서 아이템 모드는 **`ExtraQuestButton`이 반드시 켜져 있어야 동작하지는 않는다**. 이 애드온이 나중에 로드되는 `ExtraQuestButton`도 `ADDON_LOADED` 이벤트로 다시 읽는다. 어떤 경우에도 설정을 바꿔 아이템을 만들어내지 않는다.

### 커서/십자선 진단 (읽기 전용)

`/cpsmart diag`(또는 `/cpsmart cursor`)는 아래 값을 **출력만 하고 아무것도 설정하지 않는다**:

- `cur=` 커서 좌표(`GetCursorPosition`), `xh=` 십자선 프레임 중심, `dx=` / `dy=` 두 값의 차
- `ctr=` `GamePadCursorCentering`, `emu=` `GamePadCursorCenteredEmulation`, `ypos=` `CursorCenteredYPos`
- `mac=` `ConsolePortSettings.mouseAlwaysCentered`(테이블이 있을 때)
- 현재 모드 / 단계 / 해석된 아이템 / 주문 / `anchor=`(현재 두 번째 누름 앵커)

`[@cursor]` 폴백이 십자선을 가리키려면 **게임 커서가 십자선 중앙에 고정**돼 있어야 한다. `diag`로 본 `dx`/`dy`가 크면 커서와 십자선이 어긋난 것이다. 정렬에 필요한 두 CVar 는 아래 절처럼 이 애드온이 로드 시 맞춰 준다. `diag` 자체는 읽기 전용이다.

## 십자선 (ConsolePort_CombatModeCrosshair 합병)

- 이 애드온이 **자기 십자선 프레임**(`CPSEBCrosshairFrame`)을 만든다. 프레임 이름이 원본과 다르므로 옛 애드온과 충돌하지 않는다.
- 텍스처는 이 애드온 폴더의 `assets/crosshairDefault.blp` / `assets/crosshairDefault-hit.blp` 를 쓴다(크기 64, 알파 0.8, 배율 1 → 0.9 애니메이션 유지).
- Y 위치는 `CursorCenteredYPos` CVar 에서 읽는다. 값이 없거나 `0` 이하 / `1` 초과면 `0.6` 으로 폴백한다.
- 색은 소프트 타깃 이벤트(`PLAYER_SOFT_ENEMY_CHANGED`, `PLAYER_SOFT_INTERACT_CHANGED`)로 결정한다. 적은 빨강, 아군은 초록, 오브젝트는 노랑, 대상 없음은 흰색(기본 텍스처)이다. 이 이벤트는 **기존 이벤트 프레임**(`CPSEBEvents`)에 등록하며 별도 이벤트 프레임을 만들지 않는다.
- `/cpsmart xhair off` 는 십자선을 숨기고 `CPSEBDB.xhair = false` 로 저장한다. `on` 은 다시 보이게 한다. 기본값은 `on` 이다.
- `/cpsmart y 0.4` 는 `CursorCenteredYPos` CVar 만 `0.4` 로 바꾸고 십자선을 즉시 재배치한 뒤 새 값을 출력한다. `0.01..0.99` 밖의 값은 거부한다. **다른 CVar 나 ConsolePort 설정은 건드리지 않는다.** 이 값은 현재 세션에 적용되며, 다음 로그인에는 아래 두 개의 타게팅 CVar 영구 적용 값(`0.675`)으로 되돌아간다.
- `status` / `diag` 출력에 `xhair=`(on/off)가 추가됐고 `ypos=` 도 그대로 표시된다.

### 툴팁은 만들지 않는다

소프트 타깃 툴팁은 **ConsolePort 가 이미 제공**한다. 이 애드온은 십자선만 그리며 `GameTooltip` 이나 어떤 툴팁 프레임도 생성하지 않는다. 예전에 툴팁이 중복된다는 보고가 있어 명시적으로 제외했다.

### 배포 후 옛 애드온 비활성화 (중요)

`ConsolePort_CombatModeCrosshair` 를 배포한 뒤에는 **애드온 목록에서 이 애드온의 체크를 반드시 해제**해야 한다. 켜 두면 십자선이 두 개 겹쳐 표시된다. 이 애드온(`ConsolePort_SmartExtraButton`)만 켜져 있으면 된다.

## 두 개의 타게팅 CVar 영구 적용 (게임 재시작에도 유지)

사용자 요청으로, 이 애드온은 **오직 두 개의 게임 CVar** 만 로드 시 기록한다. 게임을 완전히 껐다 켜도 정렬이 유지되도록 하기 위해서다.

| CVar | 기록값 | 이유 |
|---|---|---|
| `GamePadCursorCenteredEmulation` | `1` | 게임 커서를 숨겨 십자선이 가리키는 지점만 남긴다. |
| `CursorCenteredYPos` | `0.675` | 십자선을 원래 높이에 둔다. `0.52`는 사용자가 너무 낮다고 해서 되돌렸다. |

`0.52` 상태에서 `/cpsmart diag` 로 확인한 값은 `dy=-16.6`, `emu=1` 이었고, 사용자가 십자선이 너무 낮다고 해서 원래 높이인 `0.675` 로 복귀했다. `mouseAlwaysCentered=false` 는 그대로다. 애드온 로드 때, `PLAYER_LOGIN` 때, 전투가 끝난 뒤(`PLAYER_REGEN_ENABLED`) 적용한다. 이미 값이 맞으면 아무것도 쓰지 않는다. 전투 중에는 기록하지 않고 전투 종료 때까지 보류한다. 기록 내역은 `/cpsmart cvars` 로 확인할 수 있다(읽기 전용).

**그 밖의 설정은 절대 건드리지 않는다.** `GamePadCursorCentering`, `mouseAlwaysCentered`, 그 어떤 `ConsolePortSettings` / ConsolePort SavedVariables 값도 쓰지 않는다. ConsolePort API도 호출하지 않는다. 이 애드온이 만드는 것은 오직 **자기 프레임 / 자기 `CPSEBDB` / 자기 키 오버라이드 바인딩 / 위 두 CVar** 뿐이다.

## 제한

- 보호 환경 제약으로 대상 지정 중 여부를 알 수 없다. 두 번 연속 누르는 것이 자동 시전 제스처다. 지정 단계를 취소(ESC / 우클릭)했다면 다음 누름부터 주기가 이어진다.
- 커서가 십자선 중앙에 없으면 `[@cursor]`가 엉뚱한 곳에 시전된다. 로드 시 두 타게팅 CVar(`GamePadCursorCenteredEmulation=1`, `CursorCenteredYPos=0.675`)를 맞추지만, 게임 환경에 따라 어긋날 수 있다. `/cpsmart diag`로 확인하고, 기본은 이미 `/cpsmart anchor target`이다. 지면 지정기에서 동작을 직접 확인하고, 안 되면 `/cpsmart anchor cursor`로 되돌린다.
- `@target` 는 주문마다 동작이 다를 수 있다. 대상이 없거나 주문이 대상 조건을 거부하면 시전되지 않을 수 있다. `@cursor` 폴백으로 돌아가려면 `/cpsmart anchor cursor` 를 쓴다.
- 퀘스트 아이템은 전투 중에 다시 읽을 수 없다. 아이템 변경 반영(`PLAYER_LOGIN`, `QUEST_LOG_UPDATE`, `QUEST_ACCEPTED`, `QUEST_TURNED_IN`, `ADDON_LOADED`, `ZONE_CHANGED`, 전투 종료)은 전투 밖에서만 일어난다.
- 주문 지정(`/cpsmart spell`)과 초기화도 전투 중에는 보류되고 전투 종료 때 반영된다.
- `X-Dependency`는 안내용이며 하드 의존성이 아니다. ExtraQuestButton이 없어도 자체 퀘스트 로그 스캔으로 아이템을 찾을 수 있다. 찾지 못하면 폴백으로 동작한다.

## 개발 / 검증

오프라인 테스트(게임·ConsolePort 설치 불필요):

```
luac -p ConsolePort_SmartExtraButton.lua tests/smart-extra-button.lua
lua tests/smart-extra-button.lua
luajit tests/smart-extra-button.lua
```

## 저장소 안내

이 저장소만 읽고 다른 세션이 이어서 개발할 수 있도록 문서를 함께 둔다.

- `AGENTS.md` — 개발 루프, 배포 경로, 금지 규칙(승인 CVar 2개, 전역 툴팁 금지 등)
- `docs/design.md` — 시퀀스·앵커·아이템 해석 결정과 폐기한 대안
- `CHANGELOG.md` — 커밋 이력과 미검증 항목
- `tests/smart-extra-button.lua` — `lua`·`luajit` 모두 실행, 게임 없이 검증

설치 경로(스팀덱):
`/home/deck/Games/World of Warcraft/_retail_/Interface/AddOns/ConsolePort_SmartExtraButton/`
런타임 파일은 `lua`, `toc`, `assets/`만 복사한다.
