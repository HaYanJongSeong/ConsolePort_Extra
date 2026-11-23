# ConsolePort Smart Extra Button

ConsolePort 자식 애드온. **RB+Y**(= `ALT-PAD4`) 한 버튼으로 퀘스트 아이템과 사용자가 지정한 광역(AoE) 주문을 모두 처리한다. 두 번 누르면 십자선(crosshair) 위치에 즉시 시전한다.

## 설치 / 바인딩

- `Interface/AddOns/ConsolePort_SmartExtraButton/`에 넣고 활성화한다.
- 이 애드온이 로드되면 `ALT-PAD4` 오버라이드 바인딩을 **자기 버튼**(`CPSEBSmartButton`)으로 건다. 기존 `bind ALT-PAD4 EXTRAQUESTBUTTON`을 대체한다.
- 별도로 게임 내 바인딩을 손댈 필요 없다.

## 사용법

```
/cpsmart spell <이름|ID>   사용할 AoE 주문 지정 (예: /cpsmart spell 12345)
/cpsmart item              퀘스트 아이템 모드로 전환
/cpsmart reset             두 단계 시퀀스를 1단계로 되돌림
/cpsmart status            현재 모드 / 주문 / 아이템 / 단계 / 바인딩 출력
```

`/cpsb` 도 같은 명령의 별칭이다. 설정은 `CPSEBDB`(캐릭터별 SavedVariables)에 저장된다.

## 두 번 누르기 동작

보호된(secure) 환경에서 `SpellIsTargeting()`은 읽을 수 없으므로, 상태 판별 대신 단계를 **무조건 1 → 2 → 1**로 진행한다.

| 모드 | 1번 누름 | 2번 누름 |
|---|---|---|
| 주문 | `/cast <이름>` — 대상 지정 시작 / 조준점 표시 | `/stopspelltarget` + `/cast [@cursor] <이름>` — 커서(십자선)에 즉시 시전 |
| 아이템 | `/use item:ID` — 대상 지정 시작 | `/stopspelltarget` + `/use [@cursor] item:ID` — 십자선에 즉시 시전 |

아이템 ID는 `ExtraQuestButton`(p3lim) 전역 버튼의 `item` 속성을 읽어 가져온다. 아이템이 없으면 `/click ExtraQuestButton`으로 원래 애드온에 넘긴다.

`[@cursor]`가 십자선을 가리키려면 **게임 커서가 십자선 중앙에 고정**돼 있어야 한다. 사용자의 현재 설정(ConsolePort_CombatModeCrosshair / 게임패드 커서 중앙 고정)을 그대로 전제로 하며, 이 애드온은 커서 위치를 바꾸지 않는다.

## ConsolePort 설정은 절대 변경하지 않음

이 애드온은 ConsolePort API를 호출하지 않고, `SetCVar`로 카메라/커서를 건드리지 않으며, ConsolePort의 SavedVariables를 수정하지 않는다. 만드는 것은 오직 **자기 프레임 / 자기 `CPSEBDB` / 자기 키 오버라이드 바인딩**뿐이다. 중앙 커서 설정은 사용자 기존 값을 소비만 한다.

## 제한

- 보호 환경 제약으로 대상 지정 중 여부를 알 수 없다. 두 번 연속 누르는 것이 자동 시전 제스처다. 지정 단계를 취소(ESC / 우클릭)했다면 다음 누름부터 주기가 이어진다.
- 커서가 십자선 중앙에 없으면 `[@cursor]`가 엉뚱한 곳에 시전된다. 커서 고정은 사용자 설정이다.
- 퀘스트 아이템은 전투 중에 다시 읽을 수 없다. 아이템 변경 반영(`PLAYER_LOGIN`, `QUEST_LOG_UPDATE`, `ZONE_CHANGED`, 전투 종료)은 전투 밖에서만 일어난다.
- 주문 지정(`/cpsmart spell`)과 초기화도 전투 중에는 보류되고 전투 종료 때 반영된다.
- `X-Dependency`는 안내용이며 하드 의존성이 아니다. ExtraQuestButton이 없으면 아이템 모드는 폴백으로 동작한다.

## 개발 / 검증

오프라인 테스트(게임·ConsolePort 설치 불필요):

```
luac -p ConsolePort_SmartExtraButton.lua tests/smart-extra-button.lua
lua tests/smart-extra-button.lua
luajit tests/smart-extra-button.lua
```
