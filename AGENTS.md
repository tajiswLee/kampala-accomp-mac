# 악보 반주(MR) 앱 — 코드 저장소

맥·아이패드용 SwiftUI 앱. 코드 기반 피아노·베이스 반주를 재생하고, 리더가 누른 위치로 마디/프레이즈 끝에서 자연스럽게 넘어간다.

- 계획안(확정 사항 Q1~Q29, 단계 M1~M5): Google Drive 프로젝트 폴더(`내 드라이브/@AI_Works/@261127_악보반주`, 아래 "Drive 프로젝트")의 `계획안.md`
- 곡 폴더: 같은 Google Drive 폴더의 `songs/`
- 곡 파일 형식과 변환 방법: 변환 스킬 `score-to-song/SKILL.md` (형식의 기준 문서). 12/2부터 이 저장소가 아니라 Drive 프로젝트의 `score-to-song/`에 있음(다른 PC에서도 Drive로 씀, 12/1까지의 기록은 이 저장소 git `db8a49b`까지). 곡 형식을 바꾸면 그 문서와 검사기도 함께 고친다. 스킬이 설치되지 않은 도구에서는 이 파일을 직접 읽고 따른다
- 작업 인수인계: 문서·곡 폴더(Google Drive)의 `handoff.md`·`AGENTS.md`. 이 파일(AGENTS.md)은 코드 쪽 구조·주의점. CLAUDE.md는 `@AGENTS.md`로 이 파일을 가져온다(Claude·Codex 공용)
- 곡 파일 검사: `python3 -I <Drive 프로젝트>/score-to-song/check_song.py <곡.json>` / `--selftest`

## 원칙

- 단계마다 사용자 확인 후 다음 단계로 진행
- 앱은 D.S./Coda를 해석하지 않음. 곡 파일의 `order`만 따름
- 마디 첫 칸은 항상 코드 → 어느 마디로 이동해도 바로 연주 가능
- 재생은 완전 오프라인
- 응답과 문서는 한국어

## 진행 상황

- M1 곡 파일 형식 + 변환 스킬: 완료, 사용자 확인됨
- M2 맥 앱 기본 재생: 완료, 사용자 청취 확인(소리 남)
- M2.5 소리 다듬기: ① 리버브·보이스 리딩·휴머나이즈·패드 완료 / ② GeneralUser GS v2.0.3 음원 교체 완료
- M2.6 가이드 멜로디(Q26~Q29): 곡 파일 `melody`·`melodyOn`, 변환 스킬·검사기, 악보1 멜로디 36마디, 재생(M 키, 멜로디만 듣기) 완료, 청취 확인 대기
- M3 인도 기능: 완료, 사용자 확인 대기. `Conductor`(다음 마디 결정: 이동 예약·Q14-1 규칙·프레이즈 끝·구간 반복·엔딩·인트로) + 세기 3단계 + 카운트인 + 간단한 마디 칸 화면(M4에서 코드 차트로 다듬음)
- 악보 위 마디 클릭: 곡 파일 `barBoxes`(find_bars.py가 오선·마디선 검출, 줄별 마디 수 `--rows` 필요) + `ScoreView`(창 너비 맞춤, 지금 마디 따라 스크롤, 투명도 조절). barBoxes 없으면 마디 칸 화면
- 곡 변환(2026-11-28): 충만·오직 예수뿐이네 완료(멜로디·마디 칸), 주이름찬양은 코드·구조만(스캔 화질), 나머지 스캔 4곡(엘리야·찬양의열기·구주예수·주가 일하시네)은 사용자 결정 대기
- 가이드 멜로디(2026-11-28 사용자 지적 "멜로디가 잘 안 들림"): 플루트(맥 내장 GS 73번)로 바꾸고, 멜로디 켤 때 피아노 세기 -12. 멜로디 켜기는 곡마다가 아니라 앱 전체 설정(AppStorage). 측정: 멜로디 평균이 피아노의 4~5배, 전체 최대 0.81(주 음량 0.8)
- find_bars.py 보강: 빔에 묻힌 오선 줄 찾기(깨끗한 줄로 간격 먼저 잼), 워터마크 대비 완화 재시도, 흐린 줄 끝 세로줄 보정
- 시작 지점 쉼표 건너뛰기(2026-12-02 사용자 요청): 시작 지점(cues)으로 갈 때 ① 시작 마디의 그 박에서 멜로디가 쉬면 쉼표를 건너뛰어 첫 음부터(`Song.leadingRest`, 1박 시작 지점도 `Conductor.Step.partial`) ② 재생 중이면 지금 마디 끝 멜로디 쉼표를 잘라 바로 이어 감(`Song.trailingRest`, `Player.cutTail`, `Conductor.willJumpToCueAfterCurrent`). 멜로디가 꺼져 있어도 곡 파일 멜로디 기준. 측정(「그가 오신 이유」 템포 120): 정지 중 17마디(1박) → 카운트인 4박 뒤 바로 D4, 17마디 1.5박 / 37마디("G4:2. r:4") 중 17마디로 → 37마디 3박 뒤 바로 17마디. 안드로이드는 0.6부터, 윈도우 네이티브는 처음부터 같은 동작
- 새 화면 A안·템포 −/+·「템포 저장」(2026-12-12, `c179921`·`3cfcf4d`): 곡 목록 | 구간 줄·악보·상태 줄 | 인스펙터, 설정 창(⌘,), 마디 칸 모양 5가지, 반주 세기 설명 창. 앱 상태는 `AppModel`에 모음. 템포는 「템포 저장」(⌘S)만 곡 파일에 씀
- 새 기본 건반 「Salamander 그랜드 (sfz)」(2026-12-16, `820257c`): `SfzPiano`+`SfzEngine`(C)이 sfizz 1.2.3으로 재생(`Vendor/sfizz.xcframework`, Apple 칩 전용). 음원은 SoundBanks 폴더에서 읽음. 사용자 청취 확인 전
- 연주·예배 기능(2026-12-25, `897dcdf`, 앱 0.20261225): 안드로이드 1.0·윈도우 0.2.0에도 같은 기능
  - 페르마타: 곡 파일 `fermatas`(형식·규칙은 SKILL.md). `Fermata.swift`의 `Song.holds`가 붙들 구간을 정하고 `Hold.apply`가 그 음을 늘리고 뒤를 `extra`박 미룸. 마지막 박이 페르마타면 드럼 필인 없음. 악보 칸 오른쪽 아래 보라색 표시
  - 재생: 일시 정지·이어서(스페이스, 울리던 화음·멜로디를 다시 울림), 정지는 따로. 카운트인은 곡 박자에 맞춤(`countInBeats`, 못갖춘마디는 남은 박만). 이동을 마디 중간에 예약·취소해도 필인을 맞춤. 앱이 잠깐 멈췄다 돌아오면 밀린 음을 몰아서 내지 않고 뒤로 밂. 멜로디 끄기는 바로 적용
  - 조 올리기(K: 반음 → 온음 → 취소): 다음 구간 또는 이동한 곳부터, 이번 연주에만(곡 파일에 저장 안 함). 탭 템포(T, `TapTempo.swift`, 세 번 이상)
  - 코드: maj9·13·add9·dim7·5·b9 등 종류를 넓히고, 음이 넷을 넘으면 오른손에서 5음·근음 순으로 뺌(`Chord.handIntervals`)
  - 화면(`Setlist.swift`·`AccompApp.swift`·`ScoreViews.swift`): 세트리스트(⌘←/→), 예배 전 점검, 페달 동작 고르기(←/→·Page Up/Down), 예배 모드(⌃⌘W), 악보 맞춤 3가지(너비·한눈에·두 단), 연주 중 다른 곡 열기·끝내기 확인
  - 곡 파일: 앱이 멈출 수 있는 내용은 열 때 걸러 이유를 알림. 조옮김·인트로·템포는 바꾼 값 하나만 다시 씀
  - 확인: `swift test` 27개 통과. G조 곡(「은혜」)의 베이스를 낮춘 비교 녹음은 사용자가 "별 차이 없음"이라 반주 소리는 바꾸지 않음
- 다음: M4 수정 화면(Q15 코드 차트는 악보 위 클릭으로 대체됨 — 사용자와 범위 재확인)

## 구조 (M2)

- SwiftPM 패키지. `AccompCore`(곡 모델·코드 해석·반주 패턴·재생기) + `AccompMac`(맥 SwiftUI 실행 파일) + 테스트
- 빌드: `swift build` / 실행: `.build/debug/AccompMac "<곡.json>" [--play]` (경로를 주면 바로 열림, `--play`면 바로 재생)
- 맥용 앱(이름 kampala-반주앱, 11/28 변경): `scripts/make_app.sh` → `dist/kampala-반주앱.app`. `assets/AppIcon.png`가 있으면 icns로 바꿔 아이콘으로 넣음. 아이콘은 A안 "악보+재생"(남색→보라, 사용자 선택 11/28). 그림을 만든 스크립트는 Drive `.work/handoff/tools/icon/make_icons.swift`(릴리스 빌드 + 음원 묶음 Accomp_AccompCore.bundle을 Contents/Resources에, 임시 서명). 이 맥에는 /Applications에 복사해 설치함(2026-11-28). 코드를 고친 뒤 앱에 반영하려면 스크립트를 다시 돌리고 다시 복사. 스크립트는 끝에 Drive 프로젝트 폴더의 `Mac-app/`에도 앱을 복사함(12/12 사용자 요청, `MAC_APP_DIR`로 바꾸거나 빈 값으로 끔). 추가 음원은 앱에 넣지 않음(SoundBanks 폴더에서 읽음)
- 출력 크기 확인: 믹서 출력에 탭을 걸어 0.5초 단위 최대값으로 잰다. 탭 블록은 MainActor 밖(별도 파일의 전역 함수)에서 만들어야 함. MainActor 안에서 만든 클로저는 오디오 스레드에서 호출되면 Swift 6 격리 검사로 중단됨
- 멜로디: 마디 안 붙임줄은 곡 모델에서 합치고, 마디를 넘는 붙임줄은 `Arranger.heldMelody`로 다시 누르지 않고 이어 울림. 이동해서 다른 음이 오면 마디 시작에서 뗌
- 음 예약: 마디를 꺼내 음을 `pending`에 쌓고, 150ms 안에 울릴 음만 음원 모듈에 보냄 → 정지하면 남은 음은 버리기만 하면 됨
- 테스트: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` (swift-testing은 Xcode 도구에만 있음)
- 재생기(`Player`): 마디를 하나씩 꺼내 150ms 앞서 샘플 단위로 예약. M3 이동 기능은 "다음에 꺼낼 마디"(`queue`)를 바꾸는 방식
- 음원 모듈은 출력과 같은 샘플레이트로 연결해야 함(아니면 44.1kHz로 돌아 박이 밀림, 오프라인 렌더로 확인)
- 음원: `Sources/AccompCore/Resources/GeneralUser-GS.sf2` (32MB, 작가 공식 GitHub mrbumpy409/GeneralUser-GS, 라이선스 파일 동봉). 베이스·패드에 사용
- **알려진 문제**: GeneralUser의 그랜드 피아노(0·1번)를 AVAudioUnitSampler로 쓰면 같은 프로세스의 다른 샘플러(베이스·패드)가 몇 초씩 무음이 됨. 기록한 음을 독립 샘플러에 재생해 재현·확인. 동시 발음 수(64, 설정 안 바뀜)·디스크 스트리밍 끄기·엔진 분리·같은 파일 공유 여부로는 안 고쳐짐. 피아노(0번)만 맥 내장 GS 음원으로 바꾸면 사라짐 → 맥은 피아노·멜로디에 내장 음원 사용. **M5(아이패드)에서 다른 피아노 음원 필요**
- 악기 크기(overallGain)는 악기별 출력 최대값을 재서 맞춘 값. 음원을 바꾸면 다시 잴 것(피아노는 맥 내장 음원보다 약 18dB 큼)

- 음원 선택(2026-11-28): 화면 "피아노·기타 음원" 11종(맥 내장·업라이트 KW·업라이트 밝은·MuseScore·YDP·TOH 그랜드·TOH 나일론·TOH 스틸·스패니시 클래식 기타·FSBS 일렉 클린·FSBS 일렉 재즈), "패드 음원" 11종(GeneralUser 웜 패드·MuseScore 웜 패드·MuseScore 느린 스트링·FreePats 뉴에이지·콰이어·스윕·보우드·신스 스트링·TOH 웜 스트링·TOH 느린 스트링·TOH 스윕). **기본값 YDP 그랜드 + 느린 스트링(MuseScore)**(사용자 선택, AppStorage 키 pianoSound3·padSound2). 파일은 ~/Library/Application Support/AccompMac/SoundBanks/(라이선스 함께, git 밖, 약 903MB). 파일이 없으면 메뉴에서 빠지고 맥 내장 피아노·GeneralUser 웜 패드로 대신함. 목록·보정값은 Player.pianos/pads(목록은 코드에 고정, 폴더를 읽지 않음)
- 음원 검증: 음역 전체(반음마다 세기 40/80/120) 무음 검사 + 실제 재생기 측정 통과. **큰 sf2는 AUSampler가 일부 음역을 못 읽음**: Salamander(1.2GB, 183개 중 62개 무음)·FSBS 원본(446MB, 135개 중 130개 무음) → 제외(사용자가 Salamander 파일 삭제). TOH(440MB)는 정상. 새 음원은 음역 검사 후 추가
- 라이선스: TOH는 저작권 보유·개인 비상업 사용만·재배포 금지(앱에 포함 금지). YDP는 CC-BY 3.0(배포 시 표기), 나머지 FreePats CC0, MuseScore MIT
- 악기 메뉴 5개(2026-11-28, 찬양팀 순서): 가이드 멜로디(Player.leads 7종) · 건반(pianos) · 베이스(basses 7종+없음) · 패드(pads+없음) · 드럼(drumKits 8종+없음). "없음"은 SoundChoice.off → 연주할 때 그 파트 음을 뺌. 기본값 플루트(맥 내장)·YDP·GeneralUser 핑거 베이스·느린 스트링·GeneralUser 스탠다드 드럼. AppStorage 키 leadSound·pianoSound3·bassSound·padSound2·drumSound
- 드럼(`Arranger.drums`): 소프트는 쉼, 보통 하이햇 8분·킥 1·3·사이드 스틱 2·4, 풀 라이드·킥 1·3·3.5·스네어. 구간이 바뀌어 들어오면(이동 포함) 첫 박 크래시, 구간 끝·이동 직전·엔딩 직전 마디는 마지막 박 16분 필인(`Conductor.willJumpAfterCurrent`). 엔딩 화음에 킥+크래시. 3·2·6박 마디 패턴 따로
- 음량 보정: 멜로디·베이스·드럼 gain은 「주님의 선하심」 보통 반주 재생 측정(0.5초 최대값 평균)으로 플루트 0.23·핑거 베이스 0.23·드럼 0.18에 맞춤. 출력 앞에 맥 기본 피크 리미터(풀 + TOH 브러시 드럼 + TOH 콘트라베이스가 1.06 → 리미터 후 0.80)

- 설정 버튼(2026-11-28): "설정 초기화"(AppSettings.factory: 가이드 멜로디 피아노 YDP, 반주법 풀, 가이드 멜로디·카운트인 켬, 나머지 기본 음원) · "현재 설정 저장"/"저장한 설정 불러오기"(한 벌, UserDefaults 키 savedSettings). 대상: 악기 5개·반주법·가이드 멜로디·멜로디 크기·카운트인·이동 시점·악보 배경. 곡 파일에 저장되는 템포·조옮김·인트로는 뺌. 앱을 켜면 반주법·가이드 멜로디·카운트인은 초기값, 악기 음원은 마지막 값
- 악기 라이브러리 폴더(11/28): 화면 "폴더 선택…"으로 바꿈(UserDefaults 키 soundBankFolder, 비면 기본 ~/Library/Application Support/AccompMac/SoundBanks). `Player.soundBankFolder`(전역) + `reloadSounds()`. 메뉴는 파일이 없는 음원도 "(음원 없음)"으로 보여 주고, 고른 음원 파일이 없으면 "~의 악기음원이 없습니다. 기본 음원을 사용합니다." 알림 후 기본 음원(맥 내장·GeneralUser)으로 연주. 켤 때·폴더 바꿀 때·설정 불러올 때·메뉴 고를 때 검사
- 곡 파일 마디 묶음 형식(2026-12-01, 사용자가 곡 20개를 이 형식으로 바꿈): `"measures": [{"n", "bar", "melody", "box"}]`. `Song.decode`가 읽을 때 bars·melody·barBoxes로 풀어서 나머지 코드는 그대로. n이 1부터 차례대로가 아니면 `Song.FileError`로 열지 않음. 예전 목록 셋 형식도 읽음. check_song.py(flatten), tools/write_song.py(항상 measures로 씀), find_bars.py --write(measures면 box 채움)도 대응. 화면의 칸 번호(ScoreView 왼쪽 위) = n
- 테스트 songFolderLoads: Drive 곡 폴더의 모든 곡이 열리고 기본 규칙(마디 첫 칸 코드, 칸·멜로디 수, 순서 범위)을 지키는지 봄. 곡별 내용 값은 보지 않음(사용자가 곡을 바꾸므로)

## 나중에 할 일 (사용자 요청으로 미룸)

- 변환 스킬: 시작 지점(cues)의 `beat`를 생략하지 말고 **항상 명시**하도록 규칙 변경(SKILL.md "시작 지점(cues) 추가" 절, 검사기에서 beat 필수 검사) — 2026-11-28 요청, "나중에"
