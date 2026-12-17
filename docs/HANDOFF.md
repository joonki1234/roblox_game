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
- (6차에서 처리) 시그 남은 시간·피버 게이지 구현 완료. 피지컬 단계 표시는 칸(pip) 방식 그대로

## 6차: 플레이 피드백 반영
- 타이틀: 로딩(스타트) 화면에 왕관+날개 엠블럼(`UIKit.Emblem`: 빛 번짐·숨쉬기·광택 스윕)
- 입장 채널 카드: 혼성 ranks_1 / 남성 icons_a_1 / 여성 ranks_4 (`Config.UIKitMap.ChannelEmblems`)
- 로비 버튼 위계: LobbyUI ScreenGui Attribute `DefaultSkin = "Lobby"` → 모든 로비 버튼 실버(buttons_6), [방송 입장]만 Main + 맥박 연출. 선택된 탭은 Main
- 아이콘 자동 채움: `Config.UIKitMap.AutoIcons`(글자 키워드 → 아이콘). Icon이 없는 모든 버튼·탭, 모달 제목 양옆, 알림(Toast)에 적용. 키워드 추가만으로 확장
- 게이지: 서버 SigTurnService가 `SigTurnEndsAt`/`FeverEndsAt` Attribute → BroadcastHUD 상단 [시그 남은 시간]·[피버 타임](텐션 폭발 턴) 카운트다운 바
- 9-slice: KitFrame 원본 해상도를 EditableImage로 읽어 SliceCenter 계산(실패 시 1024 가정), 모서리는 카드 짧은 변의 20%로 고정
- 필기체: Parisienne/Dancing Script는 글자에 한글 등 ASCII 밖 문자가 있으면 자동으로 한글 폰트로 분기(Text 변경 시 재판정)
- 로비 쇼케이스에 피지컬 VFX 오라 복사, 피지컬 강화 성공 시 Anime/Charge-01 이펙트
- 설정 모달(SettingsUI, 로비 메뉴 [설정]): 배경 음악·효과음·카메라 흔들림 켜기/끄기

## 남은 일
- F5로 확인: 채널 카드 엠블럼 크기, 로비 실버 버튼 위 흰 글자 가독성, EditableImage 권한이 없으면 프레임은 1024 가정값 사용

## 7차: 입장 불가 긴급 수정 + 리더보드
- 원인: RoleSelectUI 좌석 버튼이 이미지 스킨이라 UIStroke가 없는데 `:: UIStroke`로 강제 → refreshSeat에서 nil.Color 에러, 좌석 선택 창이 열리다 멈춤. Stroke를 선택형으로 바꾸고 스킨 색으로 강조
- 장식 입력 통과: `UIKit.PassThrough`(엠블럼), Button 자식 장식 전부 Active=false. 채널 카드는 카드 전체가 클릭 영역(CardHit)
- 실버 버튼 글자: 이미지 스킨 버튼 UIStroke 두께 2.2, 진한 남보라, 불투명
- LeaderboardService: ServerStorage/UserAssets의 ActiveBoards(별풍선 후원 순위)·TimePlayedLeaderboard(방송 참여 분) 복제 → 스크립트 전부 제거 → 무대 좌우 x=±37, z=22에 관객석을 보게 세움 → 5초마다 갱신. Workspace에 직접 꺼내 둔 사본은 시작 시 지움. 1번 보드 옆 NPC는 별풍선 1위 아바타·태그로 바뀜
- Studio 실측: 방송 입장 → 여자엑셀 카드 → 플레이어(BJ) → 4번 좌석 → 무대 진입 성공, 보드 2종 표시·데이터 확인

## 8차: 방송 화면 레이아웃 (참고 화면 구조 반영, 우리 퍼플·골드 테마 유지)
- 위 가운데: LIVE · 회차 · 타이머 · 채널 + 회차 진행 바, 그 아래 상태 배너 · 시그/피버 게이지, 알림 배너(Toast, Notify 원격도 여기로)
- 오른쪽 위: 시청자 수·뽑기권 칩, 회차 별풍선 목표 바(BroadcastService: 목표 = 4000 + 접속자 x 6000, 달성 시 전원 코인 200 · 회차당 1회), 큰손 TOP 5(글자만)
- 오른쪽: 실시간 알림·채팅
- 아래 좌/우: 블루팀/레드팀 순위표 (팀 합계 줄 승리중/패배중 · 순위 | BJ | 좌석 직급 | 별풍선 | 기여도). 좌석 배치판 SeatBoard 착석자 기준 (`ClientState.SeatedBJs`)
- 아래 가운데: 무대·대표석 태그, 블루 vs 레드 팀 점수 바, 액션 바 [코인(충전/교환)] [선물하기] [출연 신청/역할 변경/대기 N번] [내 등급]. VIP 상점은 오른쪽 위 왕관 아이콘
- 선물하기 창: 받는 BJ(좌석 착석자) 최대 3명 선택 → 선물 카드 1종 → +1/+10/+100 → 보내기. 서버 ItemService가 {Id, Targets, Count}를 검증하고 코인 차감(별풍선 이동 없음), 텐션 상한 GiftMaxTension
- 댄스 Lv 박스는 [로비로] 옆으로 이동
- 남은 확인: 여러 명 접속 시 팀표·선물 BJ 칩 동작, 목표 수치 밸런스

## 9차: 100% 개인전 서열표 + 배경 일러스트 5종 + 시그 2배
- 블루·레드 팀전 완전 제거: 팀 순위표 2개·팀 점수 바 삭제, `Config.Seats.Teams` → `Config.Seats.Wings`(왼쪽/오른쪽 날개석, 표시용), 좌석 색 퍼플 통일, 좌석 프롬프트는 "05번 부대표석"처럼 자리 직급으로.
- 방송 HUD 왼쪽 아래: 단일 "직급 서열표"(순위 휘장 · 직급 휘장(`UIKitMap.TierBadges`) · 얼굴+BJ · 누적 별풍선 · 기여도, 10줄 + 내 순위 줄). 시그 카드는 오른쪽 아래에서 슬라이드, 무대 태그·액션 바는 가운데 아래.
- 서열 좌석: 서버 `RankSeatService`가 `ExcelBoardService.Ranked`/`SeatedChanged`를 받아 `SeatService.ArrangeByRank` 호출 → 착석 BJ를 순위대로 `Config.Seats.SeatPriority`(00 → 05 → 06 → 04 …) 좌석에 즉시 재착석. 시그·진행 중(Away) 자리, 로벅스 보호 중 대표석, 대기열 예약 빈자리는 건드리지 않음. 역전 시 `RankShift` 리모트 → "순위 역전!" 배너 + 서열표 줄 금빛 플래시.
- 배경(입장 전 대기 화면 전체 = 로비·채널/역할 선택·상점·치장 모달 뒤): 스타트 씬 `StartScene`(타이틀 박힌 그림, 코드 타이틀 제거, 로딩 후 GAME START 버튼), 로비·대기 `LobbyScene`(LobbyUI + 접속 보상 단계 `WaitBackdrop`). 받은 설명과 ID 그림이 반대여서 그림 내용 기준으로 매칭(Config 주석).
- 무대 ㄷ자 벽 3면(9차 수정 3): 왼쪽 벽·가운데(뒤) 벽·오른쪽 벽 각 면 바로 앞에 스크린 파트(`Workspace.SigScreens`, Persistent 모델, `Config.SigScreens.Screens` = Center/Facing/Width/Height)를 세우고, 클라이언트 `SigScreenController`가 면마다 그림 1장을 `UDim2.fromScale(1,1)` Crop으로 꽉 채운다. 예전 뒤·좌·우 벽 LED 화면, 좌우 벽 텐션/다음 시그/퍼포머 패널(`legacySidePanels = false`), 위아래 네온 라인, 이퀄라이저는 지운다(`StudioScreenService.clearWallLED`). 평소 3면 = `Default`(보라·골드 무대), 엑셀 순위판은 가운데 면 앞. 시그 시작 때 `SigTurnService`가 핑크/골드/블루 중 하나를 골라 `info.Backdrop`으로 보내면 3면이 동시에 크로스페이드 + 금색 테두리, "End"에 기본으로 복귀.
- 시청자 모드(9차 수정 3): `RoleService`가 역할이 Viewer인 캐릭터의 모든 파트·데칼을 Transparency 1로 숨기고(원래 값은 Attribute `ViewerHideT`), 이름표를 끄고, `ViewerStandCFrame`(카메라 존 뒤)으로 옮긴다. BJ가 되면 되돌린다. `CameraDirector` Auto(시청자 기본): 평소 BJ들을 정면 / 45도로 번갈아 비추는 하드 컷 + 달리 인(`Config.Camera.ViewerCuts`, BJ 없으면 AutoIdle 전경), 시그 중에는 `MultiCamView` 정면캠 3분할(클로즈업 / 로어앵글 / 전신), 끝나면 BJ 컷으로 복귀.
- 이미지 ID 실제 그림(Studio에서 나란히 띄워 확인): 105475675842407 타이틀 박힌 왕관 무대(스타트 씬), 126561372080948 문구 없는 보라·골드 무대(로비·스크린 기본), 134134390337529 핑크 소용돌이, 77348689045086 골드 소용돌이, 83240682924845 블루 빛 폭발. 받은 설명과 다르므로 그림 기준으로 매핑.
- 시그 길이 2배: `Config.SigTurn.DurationMultiplier = 2` (서버 턴 길이 → 게이지 Attribute·카메라·배경·음악 모두 이 길이를 따름).
- 시그 종료 음성 제거: 시그 정산(SigPayout) 후원은 전자음성(Speak)을 읽지 않음(화면 멘트만).

## 시그 11종 최종 확정 (2026-12-15)

일반(가챠) 시그는 아래 11종만 남겼다. 로벅스 전용 프리미엄 시그 4종(`SigCatalog` Premium, `Config.Monetization`)은 그대로다.

| # | 시그 | 등급 | 별풍선(가격) | Id | 오디오 ID (GetProductInfo Name으로 자동 매칭) |
|---|---|---|---|---|---|
| 1 | 링링 | Common | 100 | `sig_ringring` | 81647333373437 |
| 2 | 곶감 | Common | 200 | `sig_gotgam` | 96140379553077 |
| 3 | L을 가져가 | Common | 300 | `sig_take_l` | 101776546688715 |
| 4 | 샤넬 | Rare | 500 | `sig_chanel` | 85411668587005 |
| 5 | 줴줴이야 | Rare | 800 | `sig_jwejwe` | 103063917736093 |
| 6 | 모찌송 | Rare | 1,000 | `sig_mochi` | 124892087048719 |
| 7 | BAD | Epic | 1,500 | `sig_bad` | 112889612326777 |
| 8 | 파라파라 | Epic | 2,000 | `sig_parapara` | 130775168157099 |
| 9 | 터미널 리믹스 | Epic | 2,500 | `sig_terminal_remix` | 124427229428718 |
| 10 | 최악의 세대 THE | Mythic | 3,500 | `sig_worst_gen` | 75049586546035 |
| 11 | 물만난 광어 | Mythic | 5,000 | `sig_flatfish` | 92545787202337 |

- 제외: `체포하겠어`, `GG YE-Z`.
- 스타터 시그(입장 시 무료 지급·장착) = 링링 (`Config.Gacha.StarterSigId`).
- 오디오 매핑: `Config.SigAudio.AssetIds`(순서 무관) → 서버 `SigAudioService`가 `MarketplaceService:GetProductInfo(id)`를 pcall로 조회해 `Name`이 `SigCatalog`의 `AudioName`과 같은 시그에 `rbxassetid://id`를 붙인다(공백·대소문자 무시, 없으면 포함 관계). 위 표의 매칭은 2026-12-15에 Roblox 공개 에셋 API로 이름을 확인한 결과와 같다. 서버 Output에 `[SigAudioService] 링링 <- rbxassetid://...` 줄이 찍힌다.
- 재생 시간: 서버가 곡을 불러와 `math.min(Sound.TimeLength, Config.SigAudio.MaxDuration = 20)`. 못 불러오면 시그 `Duration`(등급 기본 12~16초) + 등급별 기본 곡. 9차의 2배 배율과 IntroDelay는 시그 길이에 더 이상 쓰지 않는다.
- 동기화: `SigTurnService`가 이 길이로 "Start"(SoundId·Duration 포함)~"End"를 보낸다. 상단 시그 게이지(`SigEndsAt`/`SigDuration`), 무대 ㄷ자 3면 스크린, 시청자 정면캠 3분할, 시그 곡이 모두 같은 길이로 시작·끝난다.
- 페이드아웃: 클라이언트 `StudioSoundController.StartSigMusic(grade, soundId, duration)`가 끝나기 `Config.SigAudio.FadeOutSeconds`(1초) 전부터 시그 곡 볼륨을 0으로 줄인다.
- 시그 끝 전자음성(SigPayout)과 "앞으로 나와서 춤을 추세요" 배너·플로어 3D 안내는 띄우지 않는다.
- AI 시청자 시그 출격 후원(`DonationService.GrantSigCallDonation`) = 정확히 시그 가격(100~5,000개). 좌석·댄스 레벨·부스터·텐션 폭발·프리미엄 보너스는 개수 대신 기여도 배율에 곱한다.

## 시그 선물 (2026-12-16)

- [선물하기] 창: 위에서 받을 BJ를 최대 3명 고른 뒤 [시그니처](기본) / [아이템] 탭.
- 시그니처 탭: 최종 11종 카드(가격 순, 이름 + 별풍선 개수 + 등급). 하나 고르고 [선물하기] → 서버 `ItemService` "SigGift".
  - 비용 = 시그 가격 x 인원, 보낸 사람의 별풍선(leaderstats `Balloons`)에서 차감(`EconomyService.TrySpendBalloons`). 부족하면 거절.
  - 받는 BJ마다 `DonationService.GrantGiftSig`: 시그 가격만큼 별풍선 적립(+기여도), 보낸 사람 이름으로 후원 연출(Kind "SigGift").
  - `SigTurnService.QueueGiftSig`: 선물 시그 턴 예약. 자동 로테이션보다 먼저, 받은 순서대로 그 시그(장착 시그가 아니라 선물받은 시그)를 춘다. 대기 최대 `Config.SigGift.QueueMax`.
- 아이템 탭: 기존 하트·풍선 다발·불꽃놀이·왕관 (코인, 별풍선 이동 없음).
- 시청자 AI 자동 후원과 자동 시그 로테이션은 그대로 있다.
- Studio 테스트: 채팅 `!balloons 5000`으로 내 별풍선 지급 (`Config.SigGift.StudioBalloonCommand`).

## 6가지 수정 (2026-12-16)

1. 대표석 위 회사 간판("OO상사") 바로 아래 빈 네모 빌보드(ThroneBillboard) 제거: `Config.Seats.ShowThroneBillboard = false`.
2. 시그 선물 후원 멘트: 선물하기 시그니처 탭에 멘트 입력칸(최대 `Config.SigGift.MessageMaxLength` = 30자).
   서버 `ItemService`가 `TextService:FilterStringAsync` -> `GetNonChatStringForBroadcastAsync`로 거른 뒤(실패하면 멘트 없이 보냄)
   선물 순간 후원 배너 + 시그 시작(SigTurn "Start"의 GiftSender/GiftMessage) 때 화면 위쪽 가운데 큰 배너(`DonationFeedUI.ShowGiftMessage`).
3. AI 시청자 시그 주기 90초(`Config.SigTurn.TurnInterval`). 텐션 100%로 앞당기지 않고, 90초가 됐을 때 텐션이 꽉 차 있으면 폭발 턴.
   Mythic 쿨타임 단축 미사용. 선물 시그는 AI 타이머를 미루지 않는다.
4. 3분할캠 세 칸 모두 가운데 칸(정면 로어앵글)과 같은 Offset·Aim·FOV·추적 대상·흔들림.
5. 시그 카드(우측 하단) 미니 이퀄라이저 막대 삭제.
6. 화폐 2종: 코인(상점·뽑기) / 별풍선 ❤(후원·시그). 뽑기권 폐지(출석 보상은 1장 = 250코인으로 환산, 교환 메뉴 제거, HUD 뽑기권 칸 -> 내 별풍선).
   표기는 `Config.Currency`: `SigPrice("링링", 100)` = "링링 - ❤ x 100개", `Balloons(n)` = "❤ x n개", `Coins(n)` = "n 코인".

## ㄷ자 벽 순위판 · 역할 아이콘 · 큰 선물하기 창 (2026-12-16)

- 가운데 벽: 별풍선 후원 순위 = ExcelBoard를 `Config.WallBoards.ExcelSize`(60x25)로 키워 벽 가운데(y 21)에 박는다. 타이틀 "{company} 별풍선 후원 순위", 별풍선 칸 "❤ x N개".
- 왼쪽 벽: 직급 서열표 (`WallBoardService`): 대표(대표석) > 부대표(1위) … 사원(9위) > 인턴(그 외), 지금 그 직급인 사람과 별풍선.
- 오른쪽 벽: 방송 참여 순위 (`WallBoardService`, `LeaderboardService.Ranked("Playtime")`) 상위 10명.
- 순위판은 서버 SurfaceGui(ZOffset 20)로 벽 그림 위에 뜨고, 벽 그림은 순위판 둘레로 보인다. 무대 양옆 스탠드 보드는 `Config.Leaderboards.ShowStands = false`.
- 로비 역할 선택 아이콘: 시청자 = T_MCU_Ranks_mafia_ranks_10 (TierIntern), BJ = T_MCU_Ranks_mafia_ranks_4 (RankTop).
- 선물하기: 새 `GiftUI` (화면 94% x 92%). 왼쪽 BJ 지목 목록(스크롤, 최대 3명), 오른쪽 [시그니처]/[아이템] 탭 + 3열 큰 카드 그리드(스크롤),
  아래 후원 멘트 · 합계 · [선물하기]. ShopUI의 Gift 탭/OpenShop("Gift")은 모두 GiftUI로 연다.

## 벽 순위판 크기 · 멘트 창 · 대표석 라벨 · 시그별 춤 (2026-12-17)

- 가운데 벽 순위판 앞에 겹쳐 보이던 박스 제거: 예전 크기(36x18)로 남아 있던 ExcelBoard 네온 프레임(BoardFrame1~4)과 대표석 위 "OO상사" 간판(`Config.Brand.ShowThroneSign = false`). 회사명은 순위판 타이틀에 그대로 나온다.
- 크기: 가운데 별풍선 후원 순위 = 예전의 2/3 (40 x 16.7), 좌·우 벽 순위판 = 예전의 절반 (벽의 0.35 x 0.37). PixelsPerStud를 올려 글씨 선명도는 유지.
- 시그 선물 멘트 창: 고정 크기 대신 멘트 글자 크기(TextService:GetTextSize)에 맞춰 창을 계산. 등장은 UIScale 팝.
- 좌석 선택 대표석 버튼: 글자를 금색 테두리 안쪽으로 모으고 밝은 크림색 + 진한 외곽선.
- 시그 15종(일반 11 + 프리미엄 4) 모두 서로 다른 춤 (`SigCatalog`): 링링 Dance1 / 곶감 Baby / L을 가져가 Dance2 / 샤넬 Swan / 줴줴이야 Floss / 모찌송 Dorky /
  BAD Break / 파라파라 Line / 터미널 리믹스 Air / 최악의 세대 Hype / 물만난 광어 Dolphin / 로열 다이아몬드 Fancy Feet / 황금 황제 Top Rock / 네온 갤럭시 퀸 Twirl / 대표님 그랜드 피날레 Side to Side.
  새로 넣은 6종은 공식 이모트에서 꺼낸 Roblox(Creator 1) Animation ID. 예비: Dance3 · Monkey · Robot (`SigCatalog.SpareDances`).
