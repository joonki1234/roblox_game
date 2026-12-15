# 4차 작업 인계 (2026-12-15)

## 완료
- `8cb6b0e`: 필기체 폰트, 피지컬 30단계 + 식스팩, 경제 긴축, 치장 48종·세트 5종·방송 아이템 8종, 등급 확정 뽑기
- 이번 커밋: `UserAssetService` 신설. `ServerStorage/UserAssets`(Studio에서 직접 넣은 모델, Rojo 관리 밖)의 VFX를 씀
  - 피지컬 등급 4~7: `Auras/*` 더미의 부위별 이펙트를 캐릭터 같은 부위에 복사 (`Config.UserAssets.PhysiqueAuras`)
  - 시그 출격: 등급별 `Anime/*`, `Big/*` 파트를 댄스 플로어에서 터뜨림 (`Config.UserAssets.SigBurst`, 프리미엄은 `PremiumBurst`)
  - 에셋이 없으면 조용히 건너뜀

## 남은 일
1. **F5 실제 확인**: 오라·출격 이펙트 크기/위치. 너무 크면 `Config.UserAssets` 경로를 다른 이펙트로 바꾸거나 `BurstEmitCount`를 낮춘다.
2. **로비 쇼케이스 VFX**: `LobbyAvatarService` 쇼케이스 모델에도 `UserAssetService.ApplyAura`를 호출(등급에 맞는 오라).
3. **레벨업 순간 이펙트**: `PhysiqueService` 업그레이드 성공 시 `UserAssetService.Burst("Anime/Charge-01", root.CFrame)`.
4. **리더보드 2종 (ActiveBoards, TimePlayedLeaderboard)**: 둘 다 월드용 SurfaceGui 보드이고 자체 DataStore 스크립트가 있음. 스타일만 참고할지, 실제 보드로 무대 옆에 세울지 사용자에게 물어볼 것. 세울 경우 자체 스크립트 대신 우리 `RankService` 데이터를 쓰도록 이름 라벨(Name1~10/Score1~10/Photo1~10)만 채우면 됨. ActiveBoards의 `AssetLoader` 스크립트는 런타임 InsertService 로딩이라 비활성 유지.
5. **설정 GUI (Settings Panel)**: 실제로는 ScreenGui + 버튼 하나뿐(내용은 LocalScript가 생성). 소리/카메라 옵션 모달은 `UIKit.Modal`로 직접 만드는 편이 안전.
6. `UserAssets.rbxmx`(레포 루트, gitignore)는 분석용 사본. 구조 확인은 `python3`로 XML 파싱.

## 5차: 퍼플·골드 UI 키트 29종 (ServerStorage/UserAssets T_MCU_*)
- 29종 전부 `Config.Assets.Images`에 이름으로 매핑 (KitFrame, Btn*, Gauge*, Icon*, Grade*, Rank*, Tier*), 사용처 규칙은 `Config.UIKitMap`
- 버튼: `UIKit.Button`이 Style로 이미지 버튼을 고름 (Primary/Gold=핑크·퍼플 메인, Ghost=골드·청록 보조, Danger=마젠타). `Skin`으로 Premium(로벅스·충전·VIP)·Aggro(선물·난입·방해) 직접 지정, `SetStyle(b, "Disabled")`=실버. 모든 모달 닫기 = 원형 골드 X
- 프레임: `UIKit.KitFrame` → 채널/역할 카드, 시그 결과 카드, 대형 후원 배너. 9-slice 중앙 값 `Config.UIKitMap.KitFrameSlice`(이미지 크기를 몰라 256px 가정, Studio에서 테두리가 늘어나 보이면 이 값만 조정)
- 게이지: `UIKit.SkinGauge` → 로딩 바, 댄스 경험치 바(초록·골드). 대표석 네임택 배경 = 네이비 바
- 아이콘: 코인/별풍선 = 금별, 트로피, 하트, 피지컬 = 파란 월계수 방패, 등급 방패 4종(시그 카드), 출석 체크, 부스터 불꽃, 마이크 난입 사이렌
- 랭크: 순위표 1위·2~3위·4~5위 휘장, 피지컬 창 티어 휘장(`Config.PhysiqueTierImage`)
- 확인 필요: buttons_2(핑크·퍼플 글로우)와 buttons_4(마젠타 테두리)는 썸네일이 작아 색으로 구분함. 뒤바뀌었으면 Config의 BtnMain/BtnAggro 번호만 맞바꾸면 됨
- 아직 안 붙인 곳: 시그 남은 시간·피버 카운트다운 게이지(현재 해당 바 UI가 없음, `GaugeFillTimer` 준비됨), 피지컬 단계 표시는 칸(pip) 방식이라 게이지 이미지 미적용
