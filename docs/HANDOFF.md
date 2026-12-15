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
