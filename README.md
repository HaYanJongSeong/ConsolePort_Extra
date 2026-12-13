# ConsolePort Extra

ConsolePort 자식 애드온 묶음(한 애드온, 폴더 `ConsolePort_SmartExtraButton`, 표시 제목 **ConsolePort Extra**). 세 모듈이 한 toc 아래에서 순서대로 로드된다.

| 파일 | 모듈 | 역할 |
|---|---|---|
| `Core.lua` | Smart 코어 | 네임스페이스 부트스트랩(공유 상태 `ns.S`), CPEQDB 캐시, 매크로, CVar 가드, 진단, CP 설정 글루, 슬래시 루트 디스패치, 이벤트 등록 |
| `Candidates.lua` | Smart | 퀘스트로그+가방 후보 발견/랭킹, 후보 선택/순환 |
| `Actions.lua` | Smart | 매크로 빌드/스탬프, 캐스트모드/앵커, bindParent 라우팅, 기타행동 핸드오프(+SmartEnabled 게이트) |
| `Presentation.lua` | Smart | CPEQButton/헤더 프레임, 페이로드 프로바이더, refreshIcon, Bar seam 클라이언트, 마운트 큐, Y 아이콘 오버레이 |
| `Crosshair.lua` | Crosshair(Smart+SoftTip 병합) | Smart 십자선 점유 + SoftTip 십자선/툴팁을 한 모듈로. 프레임 `CPSoftTipFrame` 유지, 유효 십자선 = SmartXhair AND SoftTipVisible. `/cpsofttip`, `/softtip` |
| `FishAssist.lua` | FishAssist | 낚시 세션 한정 사운드 리스·카메라·재캐스트 창. `/cpfish` |

로드 순서: Core → Candidates → Actions → Presentation → Crosshair → FishAssist. 모듈 간 호출은 `ns.<Module>.<fn>`으로 호출 시점에 해석한다(전역 `ConsolePortExtraSmartNS`).

현재 버전: **0.13.9** (LimitedLuaResources 공지 채팅 필터). 모듈별 내부 버전은 각 모듈 상태 출력에 그대로 남는다: Smart `_G.CPEQ.Version` = 애드온 버전 0.13.9, SoftTip 0.6.9, FishAssist 0.2.0.

**구 애드온 정리(배포 시 부모가 처리):** 독립 폴더 `ConsolePort_SoftTip`, `ConsolePort_FishAssist`는 이 병합본으로 대체되므로 **사용 안 함**으로 둔다(두 벌 동시 로드 금지 — 같은 SV/프레임 이름이 충돌한다). `ConsolePort_BugFix`는 별도 동반 애드온으로 그대로 둔다.

**이름 규칙:** 폴더명은 활성화 상태 승계를 위해 `ConsolePort_SmartExtraButton` 그대로다. toc `Title`만 `ConsolePort Extra`다. 내부 이름은 데이터 연속성을 위해 전부 그대로 유지한다: Smart의 `CPEQ*`/`CPEQDB`/`/cpeq`, SoftTip의 `CPSoftTip*`/`CPSoftTipDB`/`CPSoftTipFrame`, FishAssist의 `ConsolePortFishAssist*`/`ConsolePort_FishAssistDB`. 세 파일 모두 같은 `...` 애드온 이름(`ConsolePort_SmartExtraButton`)을 받으며, 각 모듈의 ADDON_LOADED 검사는 그 이름으로 적응돼 있다.

## 설정 위치 (모듈별로 그대로)

| 모듈 | CP 네이티브 그룹 | SavedVariables | 비고 |
|---|---|---|---|
| Smart | Smart (`SmartCastMode` 등) | `CPEQDB` (캐릭터별) | 레거시 값 1회 시드 후 레지스트리가 원본, CPEQDB는 캐시 |
| SoftTip | 없음 (0.13.2부터 패널 미등록) | `CPSoftTipDB` | visible/x/y/yUser 모두 CPSoftTipDB가 저장소 — 슬래시(`/cpsofttip on|off`, `<x> <y>`)로 조정 |
| FishAssist | `FishReelVolume`만 스마트 그룹에 등록 | `ConsolePort_FishAssistDB` | 나머지 설정은 SV가 저장소(레거시 키 시드), 릴 볼륨만 패널+슬래시 동기화 |

슬래시 명령은 각 모듈의 기존 적용 경로를 거쳐 레지스트리에도 쓴다. 세 모듈 모두 CP가 없으면 자기 폴백으로 동작한다(단, 이 애드온의 toc는 `RequiredDeps: ConsolePort`라 CP 없이는 로드되지 않는다).

**패널 정리 (0.13.2):** ConsolePort 설정 화면에는 **스마트(Smart) 그룹과 버그픽스(BugFix) 그룹만** 남는다. SoftTip과 FishAssist의 기존 CP 변수 등록은 제거됐고 두 모듈은 자기 SV 설정으로 동작한다. FishAssist의 릴 볼륨만 예외로, 스마트 그룹 안의 `릴 소리 크기`(`FishReelVolume`, Range 0~3 기본 2.0)로 등록된다.

**모듈 토글 (0.12.1):** 각 모듈은 CP 설정 화면에서 통째로 켜고 끌 수 있다.

| 모듈 토글 | 키 | 끄면 |
|---|---|---|
| Enable Smart | `SmartEnabled` (Bool, 기본 켬) | 크로스바 페이로드 정리 + CPEQButton 숨김. `SmartExtra` 정책은 건드리지 않으며 켜면 기존 동작 복원. `/cpsmart on|off` |
| Enabled | `SoftTipVisible` (Bool, 기본 켬) | 십자선 점유 해제 + 툴팁 보조 끔 |
| Enable FishAssist | `FishEnabled` (슬래시 전용, 기본 켬) | 낚시 세션 비활성 (휴면과 동일) — 0.13.2부터 패널 미등록, `/cpfish on|off`로 조정 |
| Quest Items | `SmartQuestItems` (Bool, 기본 켬) | 자동 퀘스트 아이템 후보 끔 (네이티브 기타행동/주문 경로는 그대로) |

## Smart 모듈

- **Y(PAD4)** 한 버튼으로 진행 중 퀘스트 사용형 아이템(가까운 후보 우선, 멀어도 후보 유지, 퀘스트 ID 없는 표시 아이템은 사용 주문 확인 시 후순위), 사용자가 지정한 광역 주문, 또는 기타행동을 직접 실행한다. 두 번 누르면 십자선 위치에 즉시 시전한다.
- 기타행동 바/펫배틀에서는 키를 돌려준다. **저장된 바인딩은 쓰지 않는다** (보안 스니펫이 표시 중에만 키를 대여).
- `/cpsmart spell <이름|ID>`, `item`, `next`(후보 순환), `candidates`, `status`, `macros`, `diag`, `cvars`, `anchor cursor|target`, `castmode soft|aim`, `extra auto|on|off`, `bind pad4|alt|off`, `icon on|off`, `xhair on|off`, `y <0.01..0.99>`. 별칭 `/cpeq`, `/cpsb`.
- 매크로는 자동 생성(없을 때만), 바인딩은 사용자가 게임 UI에서 지정: `CPEQ_Y`(`/click CPEQButton`), `CPEQ_Clear`(`/cleartarget`).
- 십자선은 SoftTip 모듈이 소유하고 Smart는 `CPSoftTip` API로 공유한다(병합본에서는 SoftTip이 항상 같은 애드온 안에 있다). SoftTip이 꺼져 있으면 자체 `CPEQCrosshairFrame`을 쓴다.
- 1번 누름 `soft`(기본): 수동 hostile 타깃 → softenemy → softinteract → bare cast. `aim`: 조준 시작만. 전투 중 변경은 `pending`으로 미뤄 전투 종료 시 반영.
- 채팅 공지 필터 (0.13.9): 로그인 시 `LimitedLuaResources: … capacity changed` 정보성 공지(전역/애드온 변형)만 채팅 표시에서 숨긴다. `capacity exceeded` 경고와 일반 메시지는 그대로 통과한다. 표시 전용 필터이며 CVar·로그 파일 설정은 건드리지 않는다.
- 지난 페이로드 재검증 (0.13.8): 후보 갱신 때마다 가방 수량 0인 아이템과 더 이상 배우지 못한 주문, 완료된 퀘스트의 수동 선택을 정리한다(`stale-clear reason=item-gone|spell-gone|quest-complete` 로그). 소프트타깃이 바뀌면 다음 프레임에 페이로드를 다시 읽어 범위 표시·퀘스트 영역 틴트가 새 대상을 즉시 반영한다.
- 자동 후보 랭킹 (0.13.7): ① 퀘스트 블롭 안(`C_Minimap.IsInsideQuestBlob`) ② 유한 거리 오름차순 ③ 로컬 POI ④ 알 수 없는 위치(마커 포함). 먼 로컬 POI 아이템보다 실제로 가까운 아이템이 우선하며, 블롭 안 아이템은 거리와 무관하게 이긴다. 블롭 상태는 매 수집마다 다시 읽어 이동하면 다음 틱에 강등된다. 수동 순환(`/cpsmart next`)은 랭킹과 무관하게 선택을 유지한다.

## SoftTip 모듈

- 십자선(64px, 반응 색상)과 소프트타깃 툴팁을 소유한다. Smart는 이 프레임/ API(`AcquireCrosshair`/`ReleaseCrosshair(ownerKey)`, `SetCrosshairState`, `GetCrosshairAnchor`)를 공유한다.
- `/cpsofttip on|off`, `status`, `cvars` (소프트타깃 CVar 4개 진단/복원), 위치 `<x> <y>` 지정.
- 설정: CP 패널 등록 없음(0.13.2). `visible/x/y/yUser`는 `CPSoftTipDB`에 저장되며 `/cpsofttip on|off`, `/cpsofttip <x> <y>`, `center`/`default` 슬래시로 조정한다.
- 텍스처는 병합 폴더의 `assets/crosshairDefault.blp`, `crosshairDefault-hit.blp`를 쓴다(구 SoftTip 폴더 텍스처와 동일 파일).

## FishAssist 모듈

- 수동 낚시 캐스트~채널 종료 사이에만 활성: 사운드 리스, 밥버 카메라 프레이밍, 종료 후 10초 재캐스트 창(PAD3 → 캐스트 버튼). 평소에는 완전히 휴면(PAD3 무접촉).
- `/cpfish on|off`, `sound on|off`, `camera on|off`, `recast on|off`, `zoom 1-8`, `reelvol <0-3>`, `status`.
- 설정: CP 패널 등록 없음(0.13.2) — `enabled/sound/camera/recast/zoomSteps`는 `ConsolePort_FishAssistDB`가 저장소(레거시 키가 있으면 캐시로 시드, 없으면 기본값). 유일한 예외는 릴 볼륨 `FishReelVolume`(스마트 그룹, 패널+`/cpfish reelvol` 동기화, SV에도 저장).
- **릴 소리 부스트:** CVar 리스는 100%를 넘을 수 없어, 릴 소리(`FISHING_REEL_IN` 3407)를 `C_Sound.PlaySound` volumeOverride로 재생한다(기본 2.0 ≈ 200%, 범위 0~3). 트리거는 `LOOT_READY`(낚시 루트 확인 시), 없으면 `LOOT_CLOSED` 후단 1회. 물결 소리 자체는 이벤트가 없어 탐지하지 않으며, 기존 CVar 리스(기본 음량 보정)는 그대로 둔다.
- **카메라 세션 생명주기:** 첫 밥버 락에서 기준 거리(baseline)를 기록하고 `baseline - zoomSteps`에 절대 줌인한다. 줌은 낚시 중단(입질)·루트·재캐스트 창·다음 캐스트 락을 거치며 유지되고(재캐스트 락은 같은 타깃 재적용, 재기준선 없음), 복원은 중단(interrupted)·창 만료·토글 끔 때만 기준 거리로 돌아간다. 전투 중에는 틱커만 멈추고 전투 종료 시 같은 타깃으로 재개한다.
- **재캐스트 창 만료 (0.13.3 수정):** 창에 절대 마감시각이 저장되고, 전투 중 만료되면 속성 해제가 보류됐다가 전투 종료 시 가장 먼저 재시도된다. 마감 후 전투가 끝나면 바인딩은 부활하지 않고 정리된다. 마감 전 전투 종료 시에만 창이 다시 바인딩된다.
- **창 상호작용 우선순위 (0.13.6):** 재캐스트 창이 열려 있어도 실제 상호작용 대상이 우선한다. 창이 열린 동안 0.25초 폴링(가능한 클라이언트에서는 `PLAYER_SOFT_TARGET_CHANGED` 이벤트가 즉시)이 다른 소프트인터랙트, 소프트프렌드 NPC, 또는 상호작용 가능한 하드 타깃을 감지하면 창을 해제해 X 키가 원래 상호작용으로 돌아간다. 밥버 자체를 겨냥 중일 때는 창이 유지된다.
- **낚시 지점 자동 준비 (기본 끔):** 성공한 밥버 락마다 그 지점을 기억한다(SV `spots`, 최대 24개 FIFO, 5야드 내 중복 제거). `FishAutoArm`(스마트 그룹의 `낚시 지점 자동 준비`)이나 `/cpfish autoarm on|off`로 켜면, 낚싯대를 든 채 기억된 지점 15야드 안에 들었거나 **수영 중**일 때 사운드 리스를 미리 준비하고(카메라 줌은 하지 않음), 20야드를 벗어나고 물에서도 나오거나 전투·낚싯대 없음·토글 끔이면 해제한다. 낚시 세션이 리스를 이어받으면 세션 종료 후에도 지점에 있으면 리스가 유지된다.
- **usable 프로브 (0.13.4, 확장 0.13.5):** 클라이언트 트리에 물/낚시 가능 영역 판정 API가 없어, `C_Spell.IsSpellUsable`이 물에서 막히는지 라이브 로그로 판정한다. 두 ID(주조용 131474·채널용 131476)를 각각 `(usable, insufficientPower)`로 샘플링한다: 밥버 락 시 `usable-at-lock id131474=<u>/<p> id131476=<u>/<p>`, 자동 준비 틱에서는 어느 한쪽 usable이 바뀔 때만 `autoarm-probe id131474=<u>/<p> id131476=<u>/<p> swimming=<v> nearSpot=<v>` (값은 true/false/nil). 판정 패턴: **육지에서 usable=false → 물가에서 true로, swimming 여부와 무관하게** 바뀌면 물 게이트 존재. 프로브는 측정만 하고 자동 준비 트리거에는 쓰지 않는다.
- 합성 키입력·무인 상호작용 없음. 낚시 주문 131476 + 이름 학습.

## 공통 규칙

- **저장된 키 바인딩을 쓰는 모듈은 없다.** Smart의 보안 스니펫 대여와 FishAssist의 세션 한정 스니펫만 프레임 로컬/레이어 방식을 쓴다.
- CVar 쓰기는 승인된 것만: Smart의 타게팅 2개(`GamePadCursorCenteredEmulation`, `CursorCenteredYPos`), SoftTip의 소프트타깃 진단 복원 범위. 그 외 ConsolePort 설정은 자기 모듈의 등록 키만 쓴다.
- 전투 중 보호 속성 변경은 각 모듈의 기존 보류 패턴(`pending`/`pendingBind` 등)을 그대로 따른다.

## 개발 / 검증

오프라인 테스트(게임·ConsolePort 설치 불필요):

```
luajit -b ConsolePort_SmartExtraButton.lua /dev/null
luajit -b SoftTip.lua /dev/null
luajit -b FishAssist.lua /dev/null
luajit tests/smart-extra-button.lua
luajit tests/soft-tip.lua
luajit tests/fish-assist.lua
luajit tests/test-merged-load.lua
python3 tests/test-next-binding.py
```

## 배포 파일

toc + `Core.lua` + `Candidates.lua` + `Actions.lua` + `Presentation.lua` + `Crosshair.lua` + `FishAssist.lua` + `assets/` + `Bindings.xml`. 구 폴더 `ConsolePort_SoftTip`/`ConsolePort_FishAssist`는 사용 안 함으로 둔다(삭제는 별도 승인 후).
