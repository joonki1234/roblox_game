# Project: Excel Streamer Battle (스튜디오 무대 엑셀 직급전)

## 1. Tech Stack & Architecture
- **Sync Tool:** Rojo v7.7.1 (`default.project.json` 기준)
- **Language:** Roblox Luau (`--!strict` 타입 표기 권장, `task.wait()`, `task.spawn()`, `task.delay()` 사용. 구버전 `wait()`, `spawn()` 금지)
- **Directory Mapping:**
  - `src/server/` -> `ServerScriptService.Server` (대표석·멤버석 점유, 채팅 참여도·시그 턴, 시청자 자동 후원 집계, 순위·직급 계산, 가챠 추첨, 라운드 타이머, 정산·벌칙)
  - `src/client/` -> `StarterPlayer.StarterPlayerScripts.Client` (`CameraDirector`, 시그 퍼포먼스 재생, 개인 HUD, 퀵 채팅 및 채팅 강화 UI)
  - `src/shared/` -> `ReplicatedStorage.Shared` (공통 설정, 시그 카탈로그·등급 혜택, 직급 테이블, `RemoteEvent`/`RemoteFunction` 정의)

## 2. Core Design Rules
- **Studio Stage Authority:** 무대는 중앙 대표석 `CenterThrone`(1석) + 날개형 멤버 테이블 `LeftWingTable`/`RightWingTable` + 앞쪽 `DanceFloor`로 구성된다. 좌석 착석/퇴장/대표석 도전, 채팅 참여도·텐션, 시그 턴 배정, 별풍선 후원 합산, 순위 및 직급 산정, 가챠 확률 추첨은 반드시 서버에서 권위 있게 처리한다.
- **Donations:** 별풍선은 시스템(시청자 AI)이 채팅 참여도와 시그 턴 호응에 따라 지급한다. 예외는 시그 선물 하나뿐이다(2026-12-16): [선물하기]의 시그니처 탭에서 BJ를 고르고 시그 가격(별풍선 100~5,000개)만큼 내 별풍선을 지불하면 그 BJ에게 별풍선이 적립되고 그 시그가 터진다. 잔액 확인·차감·적립·시그 예약은 서버(`ItemService` "SigGift")가 처리한다.
- **Sig Performance & Priority Queue:** 후원 발생 시 시그 등급(`Common`, `Rare`, `Epic`, `Mythic`)과 후원 규모에 따라 연출 우선순위를 판정하고, 큐/인터럽트 규칙에 따라 순차 또는 즉시 재생한다.
- **Camera Director Separation:** 카메라 이동, 줌(FOV), 쉐이크(Camera Shake)는 반드시 `CameraDirector` 클라이언트 모듈을 통해서만 제어한다.
- **Procedural & Safe UI:** 외부 `.rbxm` UI가 없어도 코드(`SurfaceGui`, `ScreenGui`)로 즉시 동작하게 구현하며, `UDim2.fromScale`, `UIStroke`, `UICorner`를 사용한다.
- **Fallback Geometry:** `Workspace`에 `FloorLEDStage`, `MainStage`, `DanceFloor`, `CenterThrone`, `LeftWingTable`, `RightWingTable`, `BackLEDWall`, `ExcelBoard`, `LeftLEDWall`, `RightLEDWall`, `CeilingLEDRig`, `PenaltyZone` 파트가 누락된 경우 서버 시작 시 기본 테스트 파트를 자동 생성해 즉시 `F5` 테스트가 가능하게 한다. 장식(`StudioDecor`)과 방송 크루·통제실(`StudioCrew`)도 같은 이름 폴더가 없을 때만 코드로 만든다(Creator Store 에셋을 직접 배치하면 생성을 건너뜀).
- **LED Theme Separation:** 무대 테마(등급) 결정은 서버 `StageThemeService`가 `ReplicatedStorage` Attribute로 알리고, LED 색·패턴·점멸·스포트라이트·Bloom 애니메이션은 클라이언트 `StudioLEDController`만 재생한다. 서버는 LED 파트에 CollectionService 태그(`Config.Studio.Tags`)만 붙인다.

## 3. Workflow Instructions
- 한 번에 전체 시스템을 구현하지 말고, 요청받은 단일 모듈/기능만 집중해서 작성한다.
- 새 `RemoteEvent`나 설정 상수를 추가할 때는 `src/shared/`에 먼저 정의하고 서버와 클라이언트가 이를 참조하게 한다.