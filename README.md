# ConsolePort_SmartExtraButton

ConsolePort 자식 애드온. **Y(PAD4)** 한 버튼으로 퀘스트 아이템과 사용자가 지정한 광역(AoE) 주문을 처리하고, 실행할 item/spell이 없거나 기타행동이 떠 있으면 그 행동을 **직접** 실행한다. 두 번 누르면 십자선(crosshair) 위치에 즉시 시전한다.

현재 버전: **0.11.7** — **ExtraQuestButton(verified pattern) 차용**: 보안 스니펫이 표시 중인 동안 프레임 메소드 `SetBindingClick`로 Y(PAD4)를 대여하고, 기타행동 바/펫배틀 때는 state driver가 버튼을 숨겨 `ClearBindings()`로 키를 되돌려 준다. **저장된 바인딩은 여전히 쓰지 않는다.** (0.10.2까지: 읽기 전용 자동 후보 감지 + `/cpsmart next`(별칭 `cycle`) 명령 순환, 0.9.4부터 11.0.2 매크로 `/click` 체이닝 금지 → `CPEQButton`이 보호 속성 `type='action'`으로 기타행동을 직접 실행; https://warcraft.wiki.gg/wiki/MACRO_click). **매크로는 자동 생성, 바인딩은 사용자가 게임 UI에서 슬롯에 지정**한다(아래 "매크로 / 바인딩" 참고).

**이름 규칙:** 폴더·파일·toc `Title`은 정확히 `ConsolePort_SmartExtraButton`이다. 내부 설명자는 데이터 연속성을 위해 `CPEQ`를 그대로 쓴다(`CPEQButton`, `CPEQEvents`, `CPEQDB`, `/cpeq`). 폴더/파일명이 애드온 정체성이고, `CPEQ`는 내부 접두사일 뿐이다. 이전 이름 `ConsolePort_ExtraQuestButton`은 `git mv`로 이름만 바꿨다(이력 유지).

`ConsolePort_CombatModeCrosshair`의 십자선 기능을 이 애드온 하나로 합병했다. **단, `ConsolePort_SoftTip`이 설치돼 있으면 십자선은 SoftTip이 소유**하고 이 애드온은 그 십자선을 공유한다(아래 "두 애드온 동시 사용" 참고). SoftTip이 없으면 예전처럼 자체 십자선 프레임(`CPEQCrosshairFrame`)과 전용 블프 파일(`assets/crosshairDefault*.blp`)을 사용한다. 이 애드온은 어떤 경우에도 자체 툴팁 프레임을 만들지 않는다. 단, 크로스바 Y 슬롯 아이콘의 호버 툴팁은 Blizzard 전역 `GameTooltip`을 **표시용으로만** 사용한다.

## 설치 / 바인딩 (애드온은 바인딩을 쓰지 않는다)

- `Interface/AddOns/ConsolePort_SmartExtraButton/`에 넣고 활성화한다.
- **0.9.0 사고 경위:** 0.8.0은 `SetBindingClick`/`SetBinding`/`SaveBindings`/`ClearOverrideBindings`와 `SetOverrideBindingClick`(PAD4·ALT-PAD4)으로 게임패드 바인딩을 직접 썼다. ConsolePort도 게임패드 바인딩을 스스로 다시 쓰기 때문에 두 주체가 충돌했고, 클라이언트를 강제 종료했을 때 인게임 바인딩이 초기화됐다(디스크의 WTF 사본은 정상이었다).
- **0.9.0 규칙 (0.11.0에서도 유지):** 이 애드온은 **저장된 키 바인딩을 쓰지 않는다.** 전역 `SetBinding*`, `SaveBindings`, `GetCurrentBindingSet`, `ClearOverrideBindings`, `SetOverrideBindingClick` 호출이 코드에 없다. `db.bindMode`는 로드 시 항상 `off`로 강제되고, 예전 저장값의 `db.prevPad4`는 삭제된다.
- **0.11.0 — 보안 스니펫 방식으로 키를 대여한다 (ExtraQuestButton 패턴 차용).** `db.bindMode='off'`의 의미는 "저장 바인딩을 쓰지 않는다"이고, 실제 동작은 아래 스니펫이 한다.
  - 버튼은 `SecureHandlerAttributeTemplate`을 포함한 템플릿을 가지며, `_onattributechanged` 스니펫(`ATTRIBUTE_HANDLER`)이 실행된다.
  - **표시 중:** `GetBindingKey(bindingParent)`에 설정한 키가 있을 때만 **프레임 메소드** `self:SetBindingClick(1, configured, self, 'LeftButton')`으로 그 키 하나를 등록 → Y를 누르면 그대로 `CPEQButton`이 눌린다.
  - **숨김:** **프레임 메소드** `self:ClearBindings()` → 키가 원래 바인딩(보통 `EXTRAACTIONBUTTON1`)으로 복귀한다.
  - `bindingParent`는 `db.bindParent`(`'PAD4'` 기본 | `'ALT-PAD4'` | `'off'`)를 읽기 전용 `GetBindingAction`으로 바인딩 커맨드로 번역한 값이다. `/cpsmart bind pad4|alt|off`로 바꾼다.
  - state driver: 키가 `PAD4`면 `[extrabar][petbattle] hide; show`, 그 외엔 `[petbattle] hide; show`. **기타행동 바가 뜨면 우리 버튼이 숨고 PAD4가 네이티브 기타행동으로 복귀**한다. 펫배틀도 숨는다.
  - 전투 중 갱신은 `pendingBind`로 미루고 `PLAYER_REGEN_ENABLED`에 반영한다.
  - **0.11.2(P4): `UPDATE_BINDINGS` 재주장은 1프레ーム 지연**된다. ConsolePort가 `Controller/Bindings.lua`에서 **다음 프레임**에 자기 오버라이드를 되잡기 때문에 같은 프레임에 찍으면 같은 키 경쟁에서 우리 쪽이 진다. `RunNextFrame` → 없으면 `C_Timer.After(0)` 순으로 스케줄하고, 같은 프레임의 여러 이벤트는 재진입 가드 `bindDeferred` 때문에 스탬프 1회로 합쳐진다. 전투 중에는 스케줄 없이 기존 `pendingBind` 경로를 쓴다. `UPDATE_EXTRA_ACTIONBAR` / `PLAYER_ENTERING_WORLD` / `PLAYER_LOGIN` / `PLAYER_REGEN_ENABLED`의 재주장 경로는 그대로다.
  - 위의 전역 바인딩 쓰기 API는 스니펫 안에서도 **호출하지 않는다.** 프레임 로컬 `SetBindingClick`/`ClearBindings`만 쓰므로 저장된 바인딩은 건드릴 수 없다(0.9.0 사고 방지).
- 버튼 `CPEQButton`은 그대로 존재한다. 스니펫이 꺼져 있으면(`off`) 사용자가 게임의 **키 설정**에서 Y(PAD4) 또는 원하는 키를 `/click CPEQButton`(또는 `/click` 매크로)에 직접 연결한다.
- **매크로는 자동 생성, 바인딩은 사용자가 게임 UI에서 슬롯에 지정:** 로드 시 전역 매크로 2개를 **없을 때만** 만든다.
  - `CPEQ_Y` — 아이콘 `INV_Misc_QuestionMark`, 본문 `/click CPEQButton`
  - `CPEQ_Clear` — 아이콘 `Spell_Shadow_MindBlink`, 본문 `/cleartarget`
  - 이미 같은 이름의 매크로가 있으면 아이콘·본문을 **바꾸지 않는다**(사용자 수정 보존). `CreateMacro` 실패는 pcall로 잡아 채팅에 한 줄 경고만 출력하고 재시도하지 않는다.
  - 두 매크로는 Y(PAD4), B(PAD2) 또는 원하는 슬롯에 **사용자가 게임 UI에서 직접 지정**한다. 애드온은 어떤 키도 바인딩하지 않는다.
- `/cpsmart status`는 `binding=off`, `button=CPEQButton`과 함께 `CPEQ_Y=created|exists|failed`, `CPEQ_Clear=created|exists|failed` 두 줄을 출력한다. `/cpsmart macros`는 현재 매크로 이름·아이콘·본문 첫 줄을 **읽기 전용**으로 보여준다.
- `/cpsmart bind`는 **저장 바인딩 진단**이다. `GetBindingAction('PAD4')`, `GetBindingAction('ALT-PAD4')`, `bindMode`, 버튼 이름, `bindParent`, 번역된 `bindingCommand`, 활성 `driver`를 출력한다. 인자 `pad4|alt|off`는 **`db.bindParent`만 바꾼다**(스니펫이 대여할 키를 고르는 것) — 저장된 바인딩은 어떤 인자에도 변경되지 않는다. 인자 없이 부르면 진단만 출력한다.
- 이전 폴더 `AddOns/ConsolePort_ExtraQuestButton/`이 남아 있으면 두 벌이 동시에 로드된다. 배포 스크립트는 이 폴더를 **삭제하지 않고 경고만** 출력한다. 정리는 사용자 승인 후 수동으로 한다.

### 채팅 입력 없이 다음 후보 선택

1. WoW에서 **Esc → 설정(Options) → 단축키(Keybindings) → 애드온(AddOns)**을 연다.
2. **ConsolePort SmartExtraButton → 다음 후보 선택(Select Next Candidate)**에 사용하지 않는 키를 지정한다. 기본 키는 없으며, 애드온이 기존 키를 덮어쓰지 않는다. ConsolePort 자체 설정 화면에 이 항목이 표시되는지는 확인되지 않았다.
3. 지정한 키를 눌렀다 놓으면 다음 후보를 선택한다. 원하는 퀘스트 아이템이 선택되면 기존 SmartExtraButton 버튼으로 사용한다. 이 키 자체는 아이템을 사용하지 않는다.

키로 선택하면 `/cpsmart next`와 동일한 상태 메시지가 채팅에 표시되지만 명령을 입력할 필요는 없다. 전투 중 선택은 전투가 끝난 뒤 버튼에 반영된다.

### 버튼과 클릭 대상

- 버튼은 `RegisterForClicks('LeftButtonUp')`만 등록한다(다운/업 중복 클릭 방지).
- **0.11.0부터 버튼은 조건에 따라 숨고/나타난다.** 표시 중일 때만 스니펫이 키를
  등록하고, 숨으면 `ClearBindings()`가 키를 되돌린다. 템플릿은
  `SecureActionButtonTemplate,SecureHandlerBaseTemplate,SecureHandlerStateTemplate,SecureHandlerAttributeTemplate`.
  스니펫을 `off`로 끄면(예전 방식) 예전처럼 항상 `Show()` 상태를 유지한다.
  `SetAlpha(0)`+`Hide()`는 쓰지 않는다.

## 사용법

```
/cpsmart spell <이름|ID>  사용할 AoE 주문 지정 (예: /cpsmart spell 12345)
/cpsmart item             퀘스트 아이템 모드로 전환
/cpsmart next             자동 후보 다음으로 순환 (별칭 /cpsmart cycle, 단축키 지정 가능)
/cpsmart candidates       감지된 후보 목록 출력 (읽기 전용)
/cpsmart reset            두 단계 시퀀스를 1단계로 되돌림
/cpsmart status           모드/캐스트모드/주문/아이템/바인딩/앵커/타겟 + fallback/actionId/debugClicks + candidates/candidate + 매크로 생성 상태 출력
/cpsmart macros           전역 매크로 이름/아이콘/본문 요약 (읽기 전용)
/cpsmart diag             커서/십자선 진단 전체 출력 (읽기 전용)
/cpsmart cursor           /cpsmart diag 와 동일 (진단 전용, 앵커를 바꾸지 않음)
/cpsmart cvars            두 타게팅 CVar 의 현재값/목표값/기록 여부 출력 (읽기 전용)
/cpsmart anchor cursor    두 번째 누름을 [@cursor] 에 시전 (기본값)
/cpsmart anchor target    두 번째 누름을 [@target] 에 시전 (수동 폴백)
/cpsmart target           /cpsmart anchor target 의 짧은 별칭
/cpsmart castmode soft|aim  1번 누름 방식 (기본 soft, 아래 참고)
/cpsmart extra auto|on|off  기타행동 분기 (기본 auto, 아래 참고)
/cpsmart bind pad4|alt|off  스니펫이 대여할 키 를 선택 (pad4 기본, off=스니펫 끔)
/cpsmart bind             저장 바인딩 진단 출력 (저장 바인딩은 어떤 인자에도 변경되지 않음)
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
/cast [@target,harm,exists,nodead] <이름>
/cast [@softenemy,exists,harm,nodead] <이름>
/cast [@softinteract,exists] <이름>
/cast <이름>
```

0.9.4부터 **매크로에 `/click` 줄이 없다.** WoW 11.0.2에서 매크로text가 다른 버튼을 `/click`할 수 없기 때문이다(https://warcraft.wiki.gg/wiki/MACRO_click). 기타행동은 아래 "기타행동 통합"처럼 `CPEQButton`의 보호 속성으로 직접 실행한다.

- **수동 타겟 우선.** RT로 잡아 둔 대상이 해로운 대상이면 그 대상을 쓴다. 아군이거나 해롭지 않으면 `[@target,harm,...]` 조건이 false가 되어 건너뛰며, **타겟은 해제·변경되지 않는다.**
- `/target`, `/cleartarget`, `/targetenemy`, `/startattack` 같은 타겟 변경 명령은 매크로에 넣지 않는다.
- 아이템 모드는 같은 순서를 `/use`로 쓴다. 아이템을 못 찾으면 매크로를 찍지 않고 `CPEQButton`을 action 버튼으로 전환한다(`extra=off`면 아무 동작도 하지 않음).
- 2번 누름은 두 모드 모두 `/stopspelltarget` + `[@cursor]`(앵커가 `target`이면 `[@target]`)로 즉시 시전한다.

### `castmode=aim`

1번 누름은 기존처럼 대상 지정만 시작한다(`/cast <이름>`, `/use item:ID`). 2번 누름은 `soft`와 동일하다.

| 모드 | 1번 누름 (`soft`, 기본) | 1번 누름 (`aim`) | 2번 누름 (`anchor=cursor`) |
|---|---|---|---|
| 주문 | `[@target]` → `[@softenemy]` → `[@softinteract]` → bare `/cast` | `/cast <이름>` — 대상 지정 시작 | `/stopspelltarget` + `/cast [@cursor] <이름>` |
| 아이템 | `[@target]` → `[@softenemy]` → `[@softinteract]` → bare `/use` | `/use item:ID` — 대상 지정 시작 | `/stopspelltarget` + `/use [@cursor] item:ID` |

SoftTip이 `CursorCenteredYPos` 높이에 십자선을 그리므로 커서와 십자선이 일치한다. 그래서 기본 앵커는 `@cursor` 다. 커서가 어긋나는 환경에서는 `/cpsmart anchor target` 으로 현재 대상 시전으로 바꿀 수 있다. 이전 버전이 저장한 `target` 값은 **1회** `cursor` 로 마이그레이션되며 `status` 에 `anchor=cursor (migrated)` 로 표시된다. 마이그레이션 후 사용자가 직접 고른 `target` 은 다시 바뀌지 않는다.

앵커·castmode 변경은 보호 속성 재기록이므로 **전투 밖에서만** 적용된다. 전투 중에 바꾸면 값은 저장되고 `pending` 으로 표시된 뒤 전투 종료(`PLAYER_REGEN_ENABLED`) 때 다시 찍힌다.

## 기타행동(ExtraActionButton1) 통합 — 0.9.4

Y 단독은 원래 `EXTRAACTIONBUTTON1` 이므로 기타행동이 떠 있을 때 그 동작이 계속 동작해야 한다. **WoW 11.0.2부터 매크로가 다른 버튼을 `/click`할 수 없다**(https://warcraft.wiki.gg/wiki/MACRO_click). 예전의 `/click ExtraActionButton1` 프리픽스는 Y가 `CPEQButton`까지 도달해도 눈 아이콘을 실행하지 못했다. 이제 **`CPEQButton`이 스스로 action을 실행한다**:

- `button:SetAttribute('type', 'action')`
- `button:SetAttribute('action', id)` — `id`는 읽기 전용 pcall로 `ExtraActionButton1.action` → `CPAPI.ExtraActionButtonID` → 마지막 폴백 `217`.
- 보호 속성이라 **전투 밖에서만** 쓰고, 전투 중에는 `pending`으로 미뤄 `PLAYER_REGEN_ENABLED` 때 반영한다.
- PRE는 action 폴백 상태에서 `type`/`action`/`macrotext`/`step`을 **건드리지 않는다.** item/spell 매크로가 있을 때만 `type='macro'`로 바꾼다.

`/cpsmart extra` 값:

| 값 | 동작 | 의미 |
|---|---|---|
| `auto` (기본) | 기타행동이 떠 있거나 실행할 item/spell이 없으면 action, 아니면 item/spell 매크로 | 기본 smart 분기 |
| `on` | 항상 action | item/spell이 해석돼도 기타행동만 실행 |
| `off` | action 분기 없음 | item/spell 매크로만, 없으면 아무 동작 없음 |

2번 누름은 어느 모드에서도 기존 시전 단계(`/stopspelltarget` + `[@cursor]`)다. `auto`/`on`/`off` 변경은 보호 속성 재기록이므로 전투 중에는 보류되고 전투 종료 때 적용된다. `ExtraActionButton1.action`이 상황에 따라 바뀌면 **다음 비전투 시점**에 새 id가 반영된다.

## 자동 후보 감지 / 순환 — 0.10.0

`collectCandidates()`는 읽기 전용 클라이언트 API로 Y가 쓸 수 있는 항목을 모아 **이 애드온의 `CPEQDB`**에 저장한다(`candidates` 배열, `candidateIndex` 정수). ConsolePort DB/바인딩/CVar는 건드리지 않는다.

감지 순서:

1. **퀘스트 로그 전체:** `C_QuestLog.GetNumQuestLogEntries` → `GetInfo` → `questLogIndex` 우선, 없으면 `GetLogIndexForQuestID`(폴백 `GetQuestLogIndexForQuestID`) → `GetQuestLogSpecialItemInfo(로그 인덱스)` → `item:<id>`(메타 `questID`). 전역 인덱스 API 경로도 유지한다.
2. **감시(watch) 목록:** `GetNumQuestWatches` → `GetQuestIDForQuestWatchIndex` → `GetLogIndexForQuestID` → 같은 아이템 경로.
3. **월드퀘스트 워치 목록 (0.11.1):** `GetNumWorldQuestWatches` → `GetQuestIDForWorldQuestWatchIndex` → `GetLogIndexForQuestID` → 같은 아이템 경로. 두 API가 모두 `type(...) == 'function'`일 때만 읽고, 없으면 조용히 건너뛴다(ExtraQuestButton `utils.lua:207-208`과 같은 소스). 메타 `source=worldwatch`.
4. **존 능력:** `C_ZoneAbility.GetActiveAbilities()` → `spell:<id>`. `C_ActionBar.FindSpellActionButtons(spellID)`가 버튼을 반환하면 이미 액션바에 있으므로 제외한다.
5. **기타행동:** `ExtraActionButton1.action` → `CPAPI.ExtraActionButtonID`(217) → `action:<id>`. `db.extra=off`면 후보에서 제외한다.

`kind:id`로 중복 제거하고 **최대 8개**다. `C_Item.IsUsableItem`은 pcall로 확인한다. API가 없거나 예외면 "알 수 없음"으로 유지하고 명시적 `false`만 제외한다.

`/cpsmart next`(별칭 `cycle`)는 저장된 `candidateIndex`만 `1 → … → 1`로 바꾸고 즉시 스탬프한다. **`db.mode`는 바꾸지 않는다.** 버튼의 보호 `mode` 속성만 후보 종류에 맞춰 PRE가 `/cast` 또는 `/use` 매크로를 고르게 한다. 주문/아이템 후보는 체이닝 없는 일반 `/cast`·`/use` 매크로, 기타행동 후보는 기존 `type='action'` 경로(`debugClicks` 유지)를 쓴다.

**Y를 누를 때마다 후보가 넘어가지 않는다.** 순환은 명령으로만 한다. 전투 중 명령은 인덱스만 저장하고 `pending`을 세운 뒤 `PLAYER_REGEN_ENABLED`에 반영한다. PRE의 `cycleN` 속성 전환 확장은 보호 속성 쓰기 자체가 전투 중 금지되어 실익이 없으므로 적용하지 않았다(보류 패턴으로 같은 안전성을 확보한다).

`/cpsmart candidates`는 목록을, `/cpsmart status`는 `candidates=<n>`, `candidate=<key>`, `candidateActive=yes|no`를 출력한다. 두 명령 모두 `worldWatches=<n>` 한 줄을 추가로 출력한다(`C_QuestLog.GetNumWorldQuestWatches()` 결과, API가 없으면 0). 갱신 이벤트: `QUEST_WATCH_LIST_CHANGED`, `QUEST_WATCH_UPDATE`, `QUEST_DATA_LOAD_RESULT`, `UNIT_QUEST_LOG_CHANGED`, `SPELLS_CHANGED`, `ACTIONBAR_SLOT_CHANGED`, `BAG_UPDATE_DELAYED`, `UPDATE_BINDINGS`, `UPDATE_EXTRA_ACTIONBAR`, `PLAYER_ENTERING_WORLD`(기존 `QUEST_LOG_UPDATE`도 유지). 수동 `spell`/`item`/`extra` 명령은 후보 선택을 해제하고 기존 동작으로 돌아간다.

**인게임 미검증:** 실제 퀘스트/watch API 반환값, 존 능력 감지, 후보 순환 뒤 Y 입력 동작은 게임에서 확인하지 않았다.

### 읽기 전용 클릭 카운터

PRE 실행마다 `debugClicks`를 1 증가시킨다(동작에 영향 없음). 인게임에서 Y 입력이 버튼까지 도달했는지 확인:

```
/script print(CPEQButton:GetAttribute("debugClicks"))
```

`/cpsmart status`와 `/cpsmart diag`에도 `debugClicks`가 표시된다.

## 아이템 해석 우선순위 (전투 밖에서만)

1. 퀘스트 로그를 **읽기 전용**으로 직접 훑는다(`C_QuestLog.GetQuestLogSpecialItemInfo` 등). ExtraQuestButton이 없어도 이 경로만으로 동작한다. **0.9.2: ExtraQuestButton의 `questID→logIndex` 변환 방식을 채택했다.** 이 API는 questID가 아니라 **로그 인덱스**를 받으므로, `C_QuestLog.GetInfo(i)`가 주는 `questLogIndex`를 우선 쓰고 없으면 `C_QuestLog.GetLogIndexForQuestID(questID)`(폴백 `GetQuestLogIndexForQuestID`)로 인덱스를 얻어 호출한다. 전역 `GetQuestLogSpecialItemInfo(i)` 폴백은 인덱스 호출을 유지한다. EQB의 완료 보정(`noCompleteItems`/`completeItems`)은 복사하지 않으며, 완료 퀘스트라도 itemLink가 있으면 그대로 사용한다.
2. `ExtraQuestButton`이 **로드된 경우에만** 그 `item` 속성을 읽는다(`C_AddOns.IsAddOnLoaded` 확인).
3. 그래도 없으면 item 매크로를 찍지 않고(action 폴백으로 전환; `extra=off`면 none). 11.0.2 `/click` 체이닝 금지로 `ExtraQuestButton`/`ExtraActionButton1`을 매크로에서 클릭하지 않는다.
4. 로드되지 않은 애드온을 가리키는 `/click` 줄은 어느 경우에도 매크로에 넣지 않는다.

`/cpsmart status` 는 `extraQuestButton=loaded|absent`, `itemSource=questlog|eqb|fallback`, `item=`, 그리고 `fallback=extra-action(<id>)|item|spell|none`, `actionId`, `debugClicks` 를 표시한다. 어떤 경우에도 설정을 바꿔 아이템을 만들어내지 않는다.

## 크로스바 Y 슬롯 아이콘

ConsolePort 게임패드 바의 Y(PAD4) 슬롯 위에 현재 Y가 실행할 대상의 아이콘과 `Y` 키 힌트를 그린다.

- 슬롯 탐색은 **실제로 존재하는 소스를 순서대로** 시도하고, 찾은 소스를 `slotSource=` 로 표시한다(0.11.2, P6).
  1. `consoleport` — Camelot(Forever) 전용. `Controller/GamepadActions.lua:1`이 `if not CPAPI.IsCamelotVersion then return end` 로 일찍 돌아가고 `Model/Game/Actionbar.lua` 의 `Gamepad = { Format, Widget }` 도 Camelot 에서만 채워지므로 **Retail 12.1.x에는 `ConsolePortGamepadBar*Slot*` 위젯이 없다.** 공개 API `ConsolePort:GetCurrentBindings()` 를 읽기 전용으로 조회해 PAD4 세트의 `CLICK ConsolePortGamepadBar%dSlot%d...` 타깃을 조립한다.
  2. `pad4` — `GetBindingKey(bindParent/PAD4)` → `GetBindingAction(key)` → 명령이 가리키는 프레임. `CLICK <프레임>:` 정규식 또는 `Actionbar.lua:39-53` 의 Action→Widget 이름 매핑(`ACTIONBUTTON%d`→`ActionButton%d`, `EXTRAACTIONBUTTON1`→`ExtraActionButton1`, `MULTIACTIONBAR*`→`MultiBar*Button%d`). 자기 버튼·자기 오버레이를 앵커로 쓰지 않는다.
  3. `extra` — `ExtraActionButton1`(`Actionbar.lua:39` 이 `CPAPI.ExtraActionButtonID` 에 매핑하는 네이티브 기타행동 단추).
  4. `scan` — `GetActionInfo` 슬롯 스캔으로 기타행동 id(217)를 찾아, 블리자드 고정 슬롯 레이아웃에서 **이름을 확실히 말할 수 있는 범위만** 위젯명으로 바꾼다.
- 어느 소스에서도 못 찾으면 **아무것도 그리지 않고** `status` 에 `iconSlot=missing slotSource=none` 만 표시한다. **추정 배치 금지** — 0.11.1 까지의 `ConsolePortGamepadBar1Slot4` / `...2Slot4` 하드코딩 폴백은 Retail 에 존재하지 않는 위젯명이라 제거했다.
- 아이콘 소스: `extra`(기타행동 활성) → `spell`(`C_Spell.GetSpellTexture`/`GetSpellTexture`) → `item`(`GetItemIcon`) → `none`. 아이콘은 버튼의 `useAction` 상태를 따라가며, `extra=auto`는 버튼의 표시 여부 대신 `C_ActionBar.HasExtraActionBar` 또는 전역 `HasExtraActionBar`로 실제 기타행동 유무를 확인한다. 전투 중 보호 속성 갱신은 미룬다.
- 갱신: 아이템/주문 변경, 퀘스트 로그 갱신, `ACTIONBAR_UPDATE_STATE`, `SPELLS_CHANGED`, `PLAYER_ENTERING_WORLD`, 전투 종료. 아이콘 프레임은 보호 슬롯에 앵커되므로 **전투 중 갱신은 보류**되고 전투 종료 후 반영된다.
- 툴팁: 오버레이 `OnEnter` → 전역 `GameTooltip:SetOwner(overlay,'ANCHOR_RIGHT')` 후 아이템은 `SetItemByID`, 주문은 `SetSpellByID`. `OnLeave` → `GameTooltip:Hide()`. 실패는 pcall 로 무시한다. **전역 GameTooltip 금지 규칙은 SoftTip 소유 툴팁에 대한 것이며, 여기서는 Blizzard 기본 툴팁을 표시용으로 쓰는 것이 의도된 예외다.** 새 툴팁 프레임은 만들지 않는다.
- `/cpsmart icon off` 는 오버레이를 숨기고 `CPEQDB.icon=false` 로 저장한다. `status` 는 `iconSlot`, `slotSource`(어떤 소스로 찾았는지), `iconSource`, `iconTexture`, `icon=on|off` 를 출력한다.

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

**0.11.3(P7): 외부가 바꿔도 되돌린다.** `ConsolePort/Controller/Mouse.lua:396-400` 의 `Mouse:SetEnabled(true)` 는 `GamePadCursorCenteredEmulation` 을 **0으로 강제**하고, ConsolePort 도 `CursorCenteredYPos` 로 자기 크로스헤어/리티클을 배치한다(`View/Cursors/Crosshair.lua:28`, `SwingTimer.lua:133`). 중앙 고정이 꺼지면 **커서는 자유롭게 움직이는데 크로스헤어는 0.675 에 고정**돼 둘이 다른 유닛을 가리키고, `ConsolePort_SoftTip` 의 `TooltipToken()` 은 `mouseover` 를 최우선으로 쓰기 때문에 LT/RT 타게팅이 크로스헤어와 다른 유닛을 잡는다. **`mouseover` 최우선은 중앙 고정이 켜져 있을 때만 성립**하며, 꺼져 있는 동안에는 soft token 폴백으로 강등된다(그 판단은 SoftTip 소유 — 이 애드온은 그 파일을 수정하지 않는다).
- `CVAR_UPDATE` 를 등록하고 **승인된 2개 CVar 외부의 변경만** 감시한다. 값이 다르면 `cvarDrift=<이름>:<현재>-><목표>` 를 남기고 우리 목표값으로 되돌린다(전투 중이면 `pending` → `PLAYER_REGEN_ENABLED`에서 적용). 같은 값이면 스킵하고, 다른 CVar 는 읽지도 쓰지도 않는다. `cvarDrift=` 한 줄은 `/cpsmart status` 와 `/cpsmart cvars` 에서 확인할 수 있다.

**그 밖의 설정은 절대 건드리지 않는다.** `GamePadCursorCentering`, `mouseAlwaysCentered`, 그 어떤 `ConsolePortSettings` / ConsolePort SavedVariables 값도 쓰지 않는다. ConsolePort 읽기는 아이콘 슬롯 조회(`GetCurrentBindings`)뿐이다. 다음 후보 단축키에는 기본 키가 없으며, 애드온은 저장된 키 바인딩을 쓰지 않는다.

## 제한

- 보호 환경 제약으로 대상 지정 중 여부를 알 수 없다. 두 번 연속 누르는 것이 자동 시전 제스처다.
- `castmode=soft`의 마지막 줄은 조건 불충족 시 게임 조준 모드로 들어간다. **지상 지정 스킬이 `@softenemy`를 실제로 받아들이는지는 인게임 미검증**이며, 거부하면 bare `/cast` 폴백으로 기존 조준 흐름이 된다.
- action 폴백의 보호 속성(`type`/`action`)은 전투 밖에서만 쓴다. `extra` / `castmode` 모드 자체를 바꾸는 것도 보호 속성 재기록이라 전투 밖에서만 적용되고, 전투 중 변경은 `pending`으로 미뤄진다. `ExtraActionButton1.action`이 상황에 따라 바뀌면 다음 비전투 시점에 반영된다.
- 커서가 십자선 중앙에 없으면 `[@cursor]`가 엉뚱한 곳에 시전된다. 로드 시 두 타게팅 CVar를 맞추지만 ConsolePort 가 `GamePadCursorCenteredEmulation` 을 0 으로 되돌리는 등 환경에 따라 어긋날 수 있다(0.11.3 부터 `CVAR_UPDATE` 로 재기록 + `cvarDrift=` 로 보고). `/cpsmart diag`·`/cpsmart cvars` 로 확인하고 `/cpsmart anchor target` 폴백을 쓴다.
- 크로스바 슬롯 이름·레이아웃은 ConsolePort 버전/설정에 따라 다를 수 있다. **인게임 검증 불가**이며, 탐색 실패 시 아이콘을 그리지 않는다. 실제 소스가 하나도 없으면 `iconSlot=missing slotSource=none` 이 표시된다.
- 아이콘 오버레이는 보호 슬롯에 앵커되므로 전투 중 갱신되지 않는다.
- 퀘스트 아이템 재읽기, 주문 지정, 초기화, 후보 순환 스탬프는 전투 밖에서만 일어난다(전투 중에는 인덱스만 저장하고 `pending` → 전투 종료 반영).
- **자동 후보 감지는 인게임 미검증**이다. 퀘스트/watch 목록과 존 능력 API의 실제 반환 형태, `FindSpellActionButtons` 제외 결과, 후보 선택 후 Y 입력은 게임에서 확인해야 한다.
- toc 메타데이터: `## RequiredDeps: ConsolePort`로 애드온 목록에서 ConsolePort 하위에 묶인다.
  `## OptionalDeps: ExtraQuestButton` — **ExtraQuestButton은 선택 사항이며 없어도 동작한다.**
  아이콘은 `## IconTexture: Interface\Icons\INV_Misc_QuestionMark`(Blizzard 기본 퀘스트 아이콘, 새 파일 없음).
- 공유 십자선의 로드 순서 전환(`ADDON_LOADED`에서 SoftTip 감지)과 `crosshairOwners` 표시는 인게임 검증 전이다.

### 알려진 인게임 증상 (0.5.0 배포본)

- 증상: Y를 눌러도 반응이 없고 크로스바 아이콘만 정상 갱신됨 → 매크로/아이콘 해석은 되지만 클릭이 버튼에 전달되지 않는 상태.
- 0.9.0은 0.8.0의 바인딩 쓰기를 전부 제거했다. 애드온은 이제 **저장된 어떤 바인딩도 쓰지 않는다.** 0.11.0부터는 보안 스니펫이 표시 중인 동안 프레임 로컬 `SetBindingClick`으로 키를 대여하고, 숨을 때 `ClearBindings()`로 돌려준다(ExtraQuestButton 패턴). `/cpsmart status`가 버튼 이름과 스니펫 상태를, `/cpsmart bind`가 진단을 출력한다.
- 0.9.1은 `CPEQ_Y`/`CPEQ_Clear` 전역 매크로를 없을 때만 자동 생성한다. **매크로는 자동 생성, 바인딩은 사용자가 게임 UI에서 슬롯에 지정**하므로 바인딩 사고가 재발하지 않는다.
- 0.9.2는 퀘스트 아이템 해석 버그를 고쳤다. `GetQuestLogSpecialItemInfo`에 questID를 넘겨 아이템을 찾지 못해 매크로가 `/click ExtraActionButton1`만 남던 문제였다. ExtraQuestButton과 동일하게 `questID→logIndex` 변환 후 인덱스로 호출한다.
- 0.9.3은 이전 본문의 `CPEQ_Y`/`CPEQ_Clear` 전역 매크로만 전투 밖에서 `#showtooltip`가 붙은 본문으로 자동 갱신한다. 사용자가 수정한 매크로는 그대로 유지한다.
- 0.9.4는 11.0.2 매크로 `/click` 체이닝 금지(https://warcraft.wiki.gg/wiki/MACRO_click)에 따라 `/click ExtraActionButton1` 폴백을 없애고 `CPEQButton`이 `type='action'`으로 기타행동을 직접 실행한다. PRE의 읽기 전용 `debugClicks`로 Y 도달 여부를 인게임에서 판별한다.
- 인게임 미검증: 사용자가 직접 연결한 뒤 Y 입력이 버튼 클릭으로 이어지는지, 그리고 강제 종료/재접속 후에도 게임이 바인딩을 정상 보존하는지는 확인하지 않았다. `match=yes`인데도 무반응이면 입력 경로/전투 상태 쪽을 본다.

## 개발 / 검증

오프라인 테스트(게임·ConsolePort 설치 불필요):

```
luajit -b ConsolePort_SmartExtraButton.lua /dev/null
luajit tests/smart-extra-button.lua
```

이전 릴리스 기준(0.11.3): `passed=725 failed=0 scenarios=147`.

**인게임 미검증 (0.11.0):** PAD4가 스니펫의 `SetBindingClick`으로 실제로 우리
버튼을 누르는지, 기타행동 바가 뜨면 PAD4가 `EXTRAACTIONBUTTON1`로 복귀하는지,
펫배틀 숨김, `/cpsmart bind alt|off` 실측, 프레임 메소드 `SetBindingClick` 첫
인자의 정확한 의미(인덱스 vs 우선순위 — ExtraQuestButton은 `1`/`2`, AzerPad은
`true`를 쓰며 둘 다 배포판에 존재).

## 진단 기록 (ConsolePort_BugFix 로 이전)

자동 진단 스냅샷(`CPEQDB.diag`)과 마우스 hover 기록, `/cpsmart dump`, 30초/0.25초 폴링은 **0.7.0에서 제거**했고 별도 애드온 **`ConsolePort_BugFix`**(`CPBugFixDB.diag`)로 이전했다. 필요 없으면 애드온 목록에서 `ConsolePort_BugFix`를 끄면 기록이 멈춘다. 이 애드온의 `/cpsmart status`·`/cpsmart diag`·`/cpsmart bind`는 채팅 출력 전용이며 파일에 아무것도 쓰지 않는다.

## 저장소 안내

- `AGENTS.md` — 개발 루프, 배포 경로, 금지 규칙
- `docs/design.md` — 시퀀스·앵커·기타행동·아이콘·공유 십자선 결정과 폐기한 대안
- `CHANGELOG.md` — 커밋 이력과 미검증 항목
- `tests/smart-extra-button.lua` — 게임 없이 검증하는 스텁 하네스

배포 스크립트 기본 대상:
`/home/Miriam/ShareDrive/Games/World of Warcraft/_retail_/Interface/AddOns/ConsolePort_SmartExtraButton/`
런타임 파일은 `lua`, `toc`, `assets/`만 복사한다.
