import AVFoundation
import Observation

/// 곡을 마디 단위로 꺼내 음을 만들고, 음은 150ms 앞서서만 샘플 단위로 예약해 재생한다.
/// 다음 마디는 `Conductor`가 정한다(이동 예약·구간 반복·엔딩은 마디 경계에서 반영).
@MainActor @Observable
public final class Player {
    public private(set) var isPlaying = false
    /// 일시 정지 중(isPlaying은 그대로 true). resume()하면 멈춘 박에서 이어 감
    public private(set) var isPaused = false
    /// 지금 소리 나는 마디 번호(1부터), 정지 중이면 nil
    public private(set) var currentBar: Int?
    public private(set) var isCountingIn = false
    public private(set) var isEnding = false
    /// 길게 눌러 고른 시작 지점의 마디(녹색 표시). 그 마디가 연주되기 시작하면 nil
    public private(set) var cueBar: Int?
    /// 연주 진행(예약된 이동 확인용). 정지 중이면 nil
    public private(set) var conductor: Conductor?
    /// 이동 시점: false 현재 마디 끝, true 현재 프레이즈(4마디) 끝 (Q3)
    public var switchAtPhraseEnd = false
    /// 구간 반복(Q8)
    public var loop = false { didSet { conductor?.loop = loop } }
    /// 반주 세기(Q11), 다음 마디부터
    public var dynamics = Dynamics.normal
    public var countIn = true
    public var introOn = false
    public var tempo: Double = 72
    public var transpose = 0
    /// 연주 중에 올린 조(반음). 이번 연주에만 쓰고 곡 파일에는 저장하지 않음
    public private(set) var liveShift = 0
    /// 올리기로 예약한 반음 수. 다음 구간에 들어가거나 이동할 때 적용
    public private(set) var pendingShift = 0
    /// 가이드 멜로디 켜기(앱 전체 설정, 곡을 바꿔도 유지). 끄면 울리던 멜로디 음을 바로 끔
    public var melodyOn = false { didSet { if !melodyOn && !melodyOnly { muteLead() } } }
    /// 가이드 멜로디 크기 0~1 (1 = 측정해 맞춘 기본 크기). 바로 적용
    public var melodyVolume: Float = 1 { didSet { lead.volume = melodyVolume } }
    /// 멜로디만 듣기(받아 적은 멜로디 확인용). 다음 마디부터 적용
    public var melodyOnly = false

    private let engine = AVAudioEngine()
    private let piano = AVAudioUnitSampler()
    #if os(macOS)
    private let sfz = SfzPiano()               // sfz 음원을 고르면 piano 대신 소리 냄
    #endif
    private let bass = AVAudioUnitSampler()
    private let pad = AVAudioUnitSampler()
    private let lead = AVAudioUnitSampler()    // 가이드 멜로디
    private let drums = AVAudioUnitSampler()
    private let click = AVAudioUnitSampler()   // 카운트인
    private let band = AVAudioMixerNode()      // 악기를 모아
    private let reverb = AVAudioUnitReverb()   // 홀 잔향을 입힘
    // 맥 기본 피크 리미터: 크게 섞이는 조합(풀 반주 + TOH 드럼·베이스)에서 최대 1.06이 나와(측정) 1.0을 넘는 순간만 누름
    private let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
        componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter,
        componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
    private var arranger = Arranger()
    private var timer: Timer?
    private var lastBar: Int?               // 직전에 꺼낸 마디(드럼 크래시: 구간이 바뀔 때만)

    /// 마지막으로 만든 마디의 드럼(뒤늦게 이동·엔딩을 예약하면 마지막 박을 필인으로 바꾸려고)
    private var lastDrums: (beats: Int, dynamics: Dynamics, natural: Bool, fill: Bool, samplesPerBeat: Double)?

    private var song: Song?
    private var finished = false            // 마지막 마디까지 예약함
    private var nextBarSample: Double = 0   // 다음 마디가 시작할 샘플 시각
    private var pending: [(sample: Double, unit: AVAudioUnitSampler, bytes: [UInt8])] = [] // 아직 안 보낸 음, 시각 순
    private var barStarts: [(sample: Double, bar: Int)] = [] // 화면 표시용 (-1 카운트인, 0 엔딩)
    private var endSample: Double?
    private var lastTrailingRest: Double = 0 // 직전 마디 끝 멜로디 쉼표(샘플). 시작 지점으로 넘어갈 때 잘라 냄
    private var sentUntil: Double = 0        // 음원 모듈에 이미 보낸 시각(그 앞은 못 바꿈)
    private var held: [Held: UInt8] = [:]    // 보낸 음 가운데 아직 떼지 않은 것과 세기(일시 정지 뒤 다시 울리려고)
    private struct Held: Hashable { let unit: ObjectIdentifier, note: UInt8 }
    private var quietAt: Double = 0          // 정지하며 예약한 "모두 끄기" 시각. 다음 재생은 그 뒤에 시작

    nonisolated static let soundBank = Bundle.module.url(forResource: "GeneralUser-GS", withExtension: "sf2", subdirectory: "Resources")
    private static let lookahead = 0.15   // 초
    private static let startDelay = 0.1   // 초

    public init() {
        for node in [piano, bass, pad, lead, drums, click, band, reverb, limiter] { engine.attach(node) }
        #if os(macOS)
        engine.attach(sfz.node)
        #endif
        reverb.loadFactoryPreset(.mediumHall)
        reverb.wetDryMix = 28
        connectAndStart()
        // 출력 장치가 바뀌면(오디오 인터페이스 연결 등) 정지 후 새 샘플레이트로 다시 연결
        NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.halt(flush: false) // 시계가 바뀌므로 예전 시각으로 예약하지 않음
                self?.connectAndStart()
            }
        }
    }

    private func connectAndStart() {
        // 음원 모듈을 출력과 같은 샘플레이트로 연결해야 예약 시각(샘플 단위)이 맞는다.
        // 기본값(nil)이면 44.1kHz로 돌아 48kHz 출력에서 박이 9%씩 밀림 (오프라인 렌더로 측정)
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        let format = AVAudioFormat(standardFormatWithSampleRate: rate > 0 ? rate : 48000, channels: 2)
        for s in [piano, bass, pad, lead, drums] { engine.connect(s, to: band, format: format) }
        #if os(macOS)
        sfz.rate = format?.sampleRate ?? 48000
        engine.connect(sfz.node, to: band, format: format)
        #endif
        engine.connect(band, to: reverb, format: format)
        engine.connect(reverb, to: limiter, format: format)
        engine.connect(limiter, to: engine.mainMixerNode, format: format)
        engine.connect(click, to: engine.mainMixerNode, format: format) // 클릭은 잔향 없이
        loadSounds()
        engine.mainMixerNode.outputVolume = 0.8 // 여유: 멜로디까지 켜면 악기 합이 최대 1.0에 닿음(측정)
        try? engine.start() // 계속 켜 둠: 재생 시각 계산에 쓰는 렌더 시각이 항상 유효하도록
    }

    private func loadSounds() {
        // 음원: GeneralUser GS v2.0.3 (S. Christian Collins, 소프트웨어 포함 허용 라이선스: Resources/GeneralUser-GS-LICENSE.txt)
        guard let bank = Self.soundBank else { return }
        // GeneralUser의 그랜드 피아노(0·1번)를 쓰면 같은 프로세스의 다른 음원 모듈(베이스·패드)이 몇 초씩 소리를 못 냄.
        // 측정으로 확인: 맥 내장 피아노로 바꾸면 사라짐. 동시 발음 수·디스크 스트리밍·엔진 분리로는 안 고쳐짐.
        // shortcut: 맥은 내장 GS 피아노·플루트 사용, 아이패드(M5)는 다른 음원을 찾아야 함
        loadPiano(); loadLead(); loadBass(); loadPad(); loadDrums()
        try? click.loadSoundBankInstrument(at: bank, program: 0, bankMSB: UInt8(kAUSampler_DefaultPercussionBankMSB), bankLSB: 0)
        click.overallGain = -6  // 0dB면 최대 0.99로 거의 찌그러짐(측정) → 반주와 비슷한 0.5 근처로
    }

    /// 고를 수 있는 음원 하나. file이 nil이면 기본 음원(피아노·멜로디: 맥 내장, 베이스·패드·드럼: 앱에 든 GeneralUser)
    public struct SoundChoice: Sendable, Hashable {
        public let name: String
        let file: String?       // 악기 라이브러리 폴더(soundBankFolder) 안의 파일 이름
        let program: UInt8
        let gain: Float         // overallGain(dB). 같은 화음을 오프라인 렌더해 기본 음원과 크기를 맞춘 값
        var percussion = false  // 드럼 세트(타악기 뱅크)
        /// "없음": 그 악기를 연주하지 않음
        public var off = false
        static let none = SoundChoice(name: "없음", file: nil, program: 0, gain: 0, off: true)
        var isSfz: Bool { file?.hasSuffix(".sfz") ?? false }
        var url: URL? { file.map { Player.soundBankFolder.appendingPathComponent($0) } }
        public var available: Bool { url.map { FileManager.default.fileExists(atPath: $0.path) } ?? true }
    }

    // 측정(C4·E4·G4 세기 80/70, 2026-11-28): 맥 내장 대비 업라이트 +7.7, 밝은 +5.9, MuseScore +6.5, YDP +5.2, TOH 그랜드 +9.1, TOH 나일론 +15.9, TOH 스틸 +13.5, 스패니시 +4.0, FSBS 클린 +5.1, 재즈 +6.1 dB
    // Accurate-Salamander V6.3(CC-BY, sfz 765MB)는 sfizz로 재생. 「주님의 선하심」 재생 측정으로 YDP에 맞춤(풀 0.287 대 0.283, 보통 0.152 대 0.141)
    // Salamander(1.2GB)·FSBS 원본(446MB)은 AUSampler가 일부 음역을 못 읽어 무음(음역 검사 183개 중 62개) → 제외. TOH(440MB)는 전 음역 정상
    public static let pianos: [SoundChoice] = [
        .init(name: "맥 내장", file: nil, program: 0, gain: 6),
        .init(name: "업라이트 KW", file: "UprightPianoKW-20220221.sf2", program: 0, gain: 6 - 7.7),
        .init(name: "업라이트 KW 밝은 소리", file: "UprightPianoKW-Bright.sf2", program: 0, gain: 6 - 5.9),
        .init(name: "MuseScore 그랜드", file: "MuseScore_General.sf2", program: 0, gain: 6 - 6.5),
        .init(name: "YDP 그랜드", file: "YDP-Grand.sf2", program: 0, gain: 6 - 5.2),
        .init(name: "Salamander 그랜드 (sfz)", file: "AccurateSalamander-V6.3/sfz_live/Accurate-SalamanderGrandPiano_flat.Recommended.sfz", program: 0, gain: 11.5),
        .init(name: "TOH 콘서트 그랜드", file: "TimbresOfHeaven.sf2", program: 0, gain: 6 - 9.1),
        .init(name: "TOH 나일론 기타", file: "TimbresOfHeaven.sf2", program: 24, gain: 6 - 15.9),
        .init(name: "TOH 스틸 기타", file: "TimbresOfHeaven.sf2", program: 25, gain: 6 - 13.5),
        .init(name: "스패니시 클래식 기타", file: "SpanishClassicalGuitar.sf2", program: 0, gain: 6 - 4.0),
        .init(name: "FSBS 일렉 기타 클린", file: "EGuitarFSBS-clean-small.sf2", program: 0, gain: 6 - 5.1),
        .init(name: "FSBS 일렉 기타 재즈", file: "EGuitarFSBS-jazz-small.sf2", program: 0, gain: 6 - 6.1),
    ]
    // GeneralUser 웜 패드 대비 MuseScore 웜 +1.0, MuseScore 스트링 +3.8, New Age +3.8, Choir +7.4, Sweep +4.7, Bowed +4.7, Strings2 +2.4, TOH 웜 +13.5, TOH 느린 +11.8, TOH 스윕 +14.3 dB
    public static let pads: [SoundChoice] = [
        .init(name: "웜 패드 (GeneralUser)", file: nil, program: 89, gain: -2),
        .init(name: "웜 패드 (MuseScore)", file: "MuseScore_General.sf2", program: 89, gain: -2 - 1.0),
        .init(name: "느린 스트링 (MuseScore)", file: "MuseScore_General.sf2", program: 49, gain: -2 - 3.8),
        .init(name: "뉴에이지 패드", file: "Pad-NewAge.sf2", program: 0, gain: -2 - 3.8),
        .init(name: "콰이어 패드", file: "Pad-Choir.sf2", program: 0, gain: -2 - 7.4),
        .init(name: "스윕 패드", file: "Pad-Sweep.sf2", program: 0, gain: -2 - 4.7),
        .init(name: "보우드 패드", file: "Pad-Bowed.sf2", program: 0, gain: -2 - 4.7),
        .init(name: "신스 스트링", file: "Strings-Synth2.sf2", program: 0, gain: -2 - 2.4),
        .init(name: "웜 스트링 (TOH)", file: "TimbresOfHeaven.sf2", program: 89, gain: -2 - 13.5),
        .init(name: "느린 스트링 (TOH)", file: "TimbresOfHeaven.sf2", program: 49, gain: -2 - 11.8),
        .init(name: "스윕 패드 (TOH)", file: "TimbresOfHeaven.sf2", program: 95, gain: -2 - 14.3),
        .none,
    ]
    // 가이드 멜로디(한 옥타브 위). 맥 내장 플루트 대비(C5 한 음, 세기 70, 2026-11-28): TOH 플루트 +10.9, YDP +0.8, 맥 피아노 -4.2, TOH 바이올린 +9.2, 오보에 +1.9, 클라리넷 -0.5 dB
    public static let leads: [SoundChoice] = [
        .init(name: "플루트 (맥 내장)", file: nil, program: 73, gain: 6),  // 12면 전체 최대 1.14로 찌그러짐(측정)
        .init(name: "플루트 (TOH)", file: "TimbresOfHeaven.sf2", program: 73, gain: 6 - 10.9 + 0.4),
        .init(name: "피아노 (YDP 그랜드)", file: "YDP-Grand.sf2", program: 0, gain: 6 - 0.8 - 1.4),
        .init(name: "피아노 (맥 내장)", file: nil, program: 0, gain: 12),  // 측정상 +7.4가 필요하나 overallGain 최대 12
        .init(name: "바이올린 (TOH)", file: "TimbresOfHeaven.sf2", program: 40, gain: 6 - 9.2 + 0.8),
        .init(name: "오보에 (MuseScore)", file: "MuseScore_General.sf2", program: 68, gain: 6 - 1.9 + 1.2),
        .init(name: "클라리넷 (MuseScore)", file: "MuseScore_General.sf2", program: 71, gain: 6 + 0.5),
    ]
    // 베이스. GeneralUser 핑거 베이스 대비(E2 한 음, 세기 70): 피크 +2.1, 프렛리스 +1.2, 콘트라 -1.6, MuseScore +2.0, TOH 일렉 +10.9, TOH 콘트라 +9.2 dB
    public static let basses: [SoundChoice] = [
        .init(name: "핑거 베이스 (GeneralUser)", file: nil, program: 33, gain: 6),
        .init(name: "피크 베이스 (GeneralUser)", file: nil, program: 34, gain: 6 - 2.1),
        .init(name: "프렛리스 베이스 (GeneralUser)", file: nil, program: 35, gain: 6 - 1.2 + 2.1),
        .init(name: "콘트라베이스 (GeneralUser)", file: nil, program: 32, gain: 6 + 1.6 + 3.7),  // 뜯는 소리라 빨리 사라짐(무음 아님, 음역 검사 통과)
        .init(name: "핑거 베이스 (MuseScore)", file: "MuseScore_General.sf2", program: 33, gain: 6 - 2.0 + 0.8),
        .init(name: "일렉 베이스 (TOH)", file: "TimbresOfHeaven.sf2", program: 33, gain: 6 - 10.9),
        .init(name: "콘트라베이스 (TOH)", file: "TimbresOfHeaven.sf2", program: 32, gain: 6 - 9.2 + 0.8),
        .none,
    ]
    // 드럼 세트. 소프트 반주법에서는 치지 않음(1절은 드럼 없이 시작하는 찬양 발라드처럼)
    // GeneralUser 스탠다드 대비(킥+스네어+하이햇, 세기 70): 룸 -4.2, 재즈 -5.7, 브러시 -7.1, MuseScore 스탠다드 -2.8, 룸 -2.2, TOH 스탠다드 +3.9, 브러시 +1.6 dB
    // 두 번째 항: 화음 측정만으로는 세트마다 하이햇·킥 비율이 달라 곡 안 크기가 0.13~0.35로 갈림 → 「주님의 선하심」 보통 반주 재생 측정으로 드럼 평균 0.18에 맞춤.
    // 멜로디·베이스의 두 번째 항도 같은 재생 측정으로 기본값(플루트 0.23, 핑거 베이스 0.23)에 맞춘 것
    static let drumBase: Float = 0
    public static let drumKits: [SoundChoice] = [
        .init(name: "스탠다드 (GeneralUser)", file: nil, program: 0, gain: drumBase + 2.8, percussion: true),
        .init(name: "룸 (GeneralUser)", file: nil, program: 8, gain: drumBase + 4.2 - 2.5, percussion: true),
        .init(name: "재즈 (GeneralUser)", file: nil, program: 32, gain: drumBase + 5.7 - 2.1, percussion: true),
        .init(name: "브러시 (GeneralUser)", file: nil, program: 40, gain: drumBase + 7.1 - 4.7, percussion: true),
        .init(name: "스탠다드 (MuseScore)", file: "MuseScore_General.sf2", program: 0, gain: drumBase + 2.8 + 0.5, percussion: true),
        .init(name: "룸 (MuseScore)", file: "MuseScore_General.sf2", program: 8, gain: drumBase + 2.2 - 0.5, percussion: true),
        .init(name: "스탠다드 (TOH)", file: "TimbresOfHeaven.sf2", program: 0, gain: drumBase - 3.9 - 2.5, percussion: true),
        .init(name: "브러시 (TOH)", file: "TimbresOfHeaven.sf2", program: 40, gain: drumBase - 1.6 - 5.8, percussion: true),
        .none,
    ]

    /// 추가 음원(sf2)을 찾는 악기 라이브러리 폴더. 기본은 ~/Library/Application Support/AccompMac/SoundBanks
    nonisolated public static let defaultSoundBankFolder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("AccompMac/SoundBanks")
    // shortcut: 앱 전체에 하나뿐인 설정이라 전역 값으로 둠. 바꾼 뒤 reloadSounds()를 불러야 소리에 반영됨
    nonisolated(unsafe) public static var soundBankFolder = defaultSoundBankFolder

    /// 폴더를 바꾼 뒤 다섯 악기를 다시 불러옴(파일이 없으면 기본 음원)
    public func reloadSounds() { loadPiano(); loadLead(); loadBass(); loadPad(); loadDrums() }

    /// 악기별 음원. 정지 중에 바꾼다(재생 중 교체는 소리가 끊길 수 있음)
    public var pianoSound = Player.pianos[0] { didSet { if pianoSound != oldValue { loadPiano() } } }
    public var padSound = Player.pads[0] { didSet { if padSound != oldValue { loadPad() } } }
    public var leadSound = Player.leads[0] { didSet { if leadSound != oldValue { loadLead() } } }
    public var bassSound = Player.basses[0] { didSet { if bassSound != oldValue { loadBass() } } }
    public var drumSound = Player.drumKits[0] { didSet { if drumSound != oldValue { loadDrums() } } }

    private func loadPiano() {
        #if os(macOS)
        let isSfz = pianoSound.isSfz && pianoSound.available
        silence(piano)
        if sfz.load(isSfz ? pianoSound.url : nil, gain: pianoSound.gain) { return }
        #endif
        load(piano, pianoSound.isSfz ? Self.pianos[0] : pianoSound, fallback: Self.pianos[0], bank: Self.macPiano ?? Self.soundBank)
    }
    private func loadLead() { load(lead, leadSound, fallback: Self.leads[0], bank: Self.macPiano ?? Self.soundBank) }
    private func loadBass() { load(bass, bassSound, fallback: Self.basses[0], bank: Self.soundBank) }
    private func loadPad() { load(pad, padSound, fallback: Self.pads[0], bank: Self.soundBank) }
    private func loadDrums() { load(drums, drumSound, fallback: Self.drumKits[0], bank: Self.soundBank) }

    /// 파일이 없으면 fallback으로. "없음"이면 불러오지 않고 연주할 때 그 악기 음을 빼 버림
    private func load(_ unit: AVAudioUnitSampler, _ choice: SoundChoice, fallback: SoundChoice, bank: URL?) {
        let c = choice.available ? choice : fallback
        silence(unit)
        if c.off { return }
        guard let url = c.url ?? bank else { return }
        let msb = UInt8(c.percussion ? kAUSampler_DefaultPercussionBankMSB : kAUSampler_DefaultMelodicBankMSB)
        try? unit.loadSoundBankInstrument(at: url, program: c.program, bankMSB: msb, bankLSB: 0)
        unit.overallGain = c.gain
    }

    private func isOff(_ part: NoteEvent.Part) -> Bool {
        switch part {
        case .bass: bassSound.off
        case .pad: padSound.off
        case .drums: drumSound.off
        case .piano, .melody: false
        }
    }

    nonisolated static let macPiano: URL? = {
        let url = URL(fileURLWithPath: "/System/Library/Components/CoreAudio.component/Contents/Resources/gs_instruments.dls")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }()

    public func load(_ song: Song) {
        stop()
        self.song = song
        tempo = song.tempo
        transpose = song.transpose
        introOn = song.introOn ?? false
    }

    /// 처음부터(인트로가 켜져 있으면 인트로부터) 재생
    public func play() { start(from: nil) }

    /// 마디를 누름: 재생 중이면 이동 예약(같은 곳을 다시 누르면 취소), 정지 중이면 그 마디부터 재생
    public func tap(bar: Int) {
        if isPaused { stop() } // 일시 정지 중에 누르면 거기부터 새로 시작
        if isPlaying { conductor?.request(bar: bar, atPhraseEnd: switchAtPhraseEnd); requestChanged() } else { start(from: bar) }
    }

    /// 마디를 0.7초 이상 길게 누름: 곡 파일 cues에 있는 마디만 반응.
    /// 정지 중이면 남은 박만 카운트인하고 시작 지점(예: 후렴 "주가")부터, 재생 중이면 현재 마디를 마친 뒤 그 지점부터.
    /// 시작 지점 마디의 그 박에서 멜로디가 쉬면 쉼표를 건너뛰어 첫 음부터, 재생 중이면 지금 마디 끝 쉼표도 잘라 바로 이어 감
    @discardableResult
    public func hold(bar: Int) -> Bool {
        guard let song, let cue = song.cue(atBar: bar) else { return false }
        let from = song.startBeat(of: cue)
        if isPaused { stop() }
        cueBar = bar
        if isPlaying { conductor?.request(bar: bar, atPhraseEnd: false, fromBeat: from); requestChanged() } else { start(from: bar, fromBeat: from) }
        return true
    }

    /// 구간 번호(0부터)의 첫 마디를 누른 것과 같음
    public func tap(section: Int) {
        guard let song, song.sections.indices.contains(section) else { return }
        tap(bar: song.sections[section].start)
    }

    public func cancelJump() { conductor?.cancel(); requestChanged() }

    /// 다음 구간부터 반음 수만큼 조를 올림(연주 중에만). 같은 값을 다시 부르면 취소
    public func raiseKey(by semitones: Int) {
        guard isPlaying, !isEnding else { return }
        pendingShift = pendingShift == semitones || abs(transpose + liveShift + semitones) > 11 ? 0 : semitones
    }

    /// 예약이 바뀐 뒤: 초록 시작 지점 표시와 이번 마디 끝 필인을 맞춤
    private func requestChanged() {
        cueBar = conductor.flatMap { c in c.pending.flatMap { $0.fromBeat == nil ? nil : c.order[$0.index] } }
        guard let d = lastDrums, let c = conductor else { return }
        let fill = d.natural || c.willJumpAfterCurrent
        let from = nextBarSample - d.samplesPerBeat, slack = 0.007 * sampleRate // 흔든 ±6ms 포함
        guard fill != d.fill, from - slack > sentUntil else { return } // 마지막 박을 이미 보냈으면 그대로
        pending.removeAll { $0.unit === drums && $0.sample >= from - slack && $0.bytes[0] & 0xF0 == 0x90 }
        let last = Double(d.beats - 1)
        enqueue(Arranger.drums(beats: d.beats, dynamics: d.dynamics, fill: fill, crash: false).filter { $0.start >= last }
            .map { var n = $0; n.start -= last; return n }, at: from, samplesPerBeat: d.samplesPerBeat)
        lastDrums?.fill = fill
    }

    /// 가이드 멜로디를 바로 끔: 이 마디에 남은 음도 버리고, 이미 보낸 음은 울리자마자 뗌
    private func muteLead() {
        pending.removeAll { $0.unit === lead && $0.bytes[0] & 0xF0 == 0x90 }
        silence(lead)
        if isPlaying { schedule(lead, at: sentUntil + 1, [0xB0, 123, 0]) }
    }

    /// 엔딩: 현재 마디를 마치고 으뜸화음으로 끝냄 (Q10)
    public func endSong() { conductor?.requestEnding(); requestChanged() }

    private func start(from bar: Int?, fromBeat: Int? = nil) {
        guard let song, !isPlaying else { return }
        if !engine.isRunning { do { try engine.start() } catch { return } }
        var c = Conductor(song: song, intro: bar == nil && introOn)
        c.loop = loop
        if let bar { c.request(bar: bar, atPhraseEnd: false, fromBeat: fromBeat) }
        conductor = c
        arranger = Arranger()
        lastBar = nil
        lastDrums = nil
        liveShift = 0
        pendingShift = 0
        barStarts = []
        endSample = nil
        finished = false
        isEnding = false
        nextBarSample = max(now + Self.startDelay * sampleRate, quietAt + 0.01 * sampleRate)
        lastTrailingRest = 0
        sentUntil = now
        if countIn { // 박자에 맞춰 셈. 시작 지점은 남은 박만(3박 + "주가")
            let first = bar ?? (introOn ? song.introBars?.first : nil) ?? song.order[0][0]
            scheduleCountIn(beats: (fromBeat ?? 0) > 0 ? fromBeat! : song.countInBeats(from: first))
        }
        isPlaying = true
        startTimer()
    }

    private func startTimer() {
        tick()
        let timer = Timer(timeInterval: 0.01, repeats: true) { _ in
            MainActor.assumeIsolated { self.tick() }
        }
        RunLoop.main.add(timer, forMode: .common) // 메뉴를 열거나 슬라이더를 잡고 있는 동안에도 돌게(기본 모드면 멈춰 반주가 끊김)
        self.timer = timer
    }

    /// 카운트인 딸깍. 첫 박은 높은 우드블록
    private func scheduleCountIn(beats: Int) {
        let samplesPerBeat = 60 / tempo * sampleRate
        for beat in 0..<beats {
            let at = nextBarSample + Double(beat) * samplesPerBeat
            let note: UInt8 = beat == 0 ? 76 : 77
            pending.append((at, click, [0x90, note, 100]))
            pending.append((at + samplesPerBeat / 2, click, [0x80, note, 0]))
        }
        barStarts.append((nextBarSample, -1))
        nextBarSample += Double(beats) * samplesPerBeat
    }

    public func stop() { halt(flush: isPlaying) }

    /// 일시 정지. 이미 보낸 음(150ms 앞까지)은 그대로 울리고 그 자리에서 멈춤. 울리던 음은 떼 두고 기억함
    public func pause() {
        guard isPlaying, !isPaused else { return }
        timer?.invalidate()
        timer = nil
        isPaused = true
        for unit in units { for key in held.keys where key.unit == ObjectIdentifier(unit) { send(unit, at: sentUntil, [0x80, key.note, 0]) } }
        showPosition(at: sentUntil)
    }

    /// 멈춘 박에서 이어 감. 울리던 화음·멜로디는 다시 울림(드럼·딸깍은 제외)
    public func resume() {
        guard isPlaying, isPaused else { return }
        if !engine.isRunning { do { try engine.start() } catch { return } }
        let from = sentUntil
        let at = max(now + Self.startDelay * sampleRate, from + 0.02 * sampleRate)
        let sounding = held
        held = [:]
        for unit in units where unit !== drums && unit !== click && (unit !== lead || melodyOn || melodyOnly) {
            for (key, velocity) in sounding where key.unit == ObjectIdentifier(unit) {
                // 곧 떼거나 다시 칠 음은 건너뜀
                if pending.contains(where: { $0.unit === unit && $0.bytes[1] == key.note && $0.sample < from + 0.1 * sampleRate }) { continue }
                pending.append((from, unit, [0x90, key.note, velocity]))
            }
        }
        pending.sort { $0.sample < $1.sample }
        let shift = at - from
        for i in pending.indices { pending[i].sample += shift }
        for i in barStarts.indices where barStarts[i].sample > from { barStarts[i].sample += shift }
        nextBarSample += shift
        endSample = endSample.map { $0 + shift }
        sentUntil = now
        isPaused = false
        startTimer()
    }

    private var units: [AVAudioUnitSampler] { [piano, bass, pad, lead, drums, click] }

    /// flush: 이미 음원 모듈에 보낸 음(150ms 앞까지)은 되돌릴 수 없으므로, 그 음이 울린 바로 뒤에 한 번 더 모두 끔.
    /// 안 하면 정지 뒤에 눌린 음을 떼 줄 사건이 없어 계속 울림(sfz 피아노는 스스로 버림)
    private func halt(flush: Bool) {
        timer?.invalidate()
        timer = nil
        pending = []
        held = [:]
        for s in units { silence(s) }
        quietAt = flush ? sentUntil + 1 : 0
        if flush {
            for s in units { schedule(s, at: quietAt, [0xB0, 123, 0]) }
        }
        isPlaying = false
        isPaused = false
        isCountingIn = false
        isEnding = false
        liveShift = 0
        pendingShift = 0
        lastDrums = nil
        currentBar = nil
        conductor = nil
        cueBar = nil
    }

    private func silence(_ unit: AVAudioUnitSampler) {
        #if os(macOS)
        if unit === piano { sfz.silence() }
        #endif
        unit.sendController(123, withValue: 0, onChannel: 0) // 울리는 음 끄기
    }

    private var sampleRate: Double { engine.outputNode.outputFormat(forBus: 0).sampleRate }
    private var now: Double { piano.lastRenderTime.map { Double($0.sampleTime) } ?? 0 }

    private func tick() {
        guard let song else { return }
        let t = now
        // 화면이 오래 멈춰 예약이 늦었으면 밀린 음을 한꺼번에 내지 않고, 멈춘 만큼 뒤로 밀어 이어 감
        if t > sentUntil {
            let late = t - sentUntil + 0.02 * sampleRate
            for i in pending.indices { pending[i].sample += late }
            for i in barStarts.indices where barStarts[i].sample > sentUntil { barStarts[i].sample += late }
            nextBarSample += late
            endSample = endSample.map { $0 + late }
        }
        let horizon = t + Self.lookahead * sampleRate

        // 시작 시각이 가까워진 마디를 꺼내 음을 만든다.
        // 다음이 시작 지점이면 지금 마디 끝 쉼표만큼 일찍 시작(이미 보낸 음 앞으로는 못 당김)
        while !finished {
            let cut = conductor?.willJumpToCueAfterCurrent == true ? lastTrailingRest : 0
            let boundary = max(nextBarSample - cut, min(sentUntil, nextBarSample))
            guard boundary < horizon else { break }
            guard let step = conductor?.next() else {
                finished = true
                endSample = nextBarSample + sampleRate // 마지막 음 1초 울린 뒤 정지
                break
            }
            let samplesPerBeat = 60 / tempo * sampleRate
            if case .partial = step, boundary < nextBarSample { cutTail(at: boundary) }
            let beats: Double, events: [NoteEvent], label: Int
            lastTrailingRest = 0
            // 예약한 조 올리기: 새 구간에 들어가거나 이동해 온 마디부터
            if pendingShift != 0, let n = step.bar, let last = lastBar, n != last + 1 || song.sections.contains(where: { $0.start == n }) {
                liveShift += pendingShift
                pendingShift = 0
            }
            let transpose = self.transpose + liveShift
            switch step {
            case .bar(let number):
                let bar = song.bar(number)
                let accompaniment = arranger.notes(for: bar, transpose: transpose, dynamics: dynamics) + drumNotes(number, bar)
                let melody = arranger.melody(song.melodyNotes(number), transpose: transpose) // 꺼져 있어도 붙임줄 상태는 따라감
                let holds = song.holds(inBar: number)
                events = holds.reduce((melodyOnly ? [] : accompaniment)
                    + melody.filter { melodyOn || melodyOnly || !$0.attack }) { $1.apply(to: $0) } // 떼기만 하는 음은 항상 보냄
                beats = Double(bar.beats) + holds.reduce(0) { $0 + $1.extra }
                label = number
                lastTrailingRest = song.trailingRest(bar: number) * samplesPerBeat
            case .partial(let number, let from):
                // 마디 전체를 만든 뒤 from 박 이전은 버리고, 걸쳐 울리던 음은 from부터 다시 울림.
                // from 박에서 멜로디가 쉬면 그 쉼표도 건너뛰어 첫 음부터(예: "r:8 D4:8 …" → 반 박 뒤 D4부터)
                let bar = song.bar(number)
                let accompaniment = arranger.notes(for: bar, transpose: transpose, dynamics: dynamics) + drumNotes(number, bar)
                let melody = arranger.melody(song.melodyNotes(number), transpose: transpose)
                let f = Double(from) + song.leadingRest(bar: number, from: Double(from))
                let holds = song.holds(inBar: number).filter { $0.end > f } // 이미 지난 페르마타는 뺌
                let all = holds.reduce((melodyOnly ? [] : accompaniment) + melody.filter { _ in melodyOn || melodyOnly }) { $1.apply(to: $0) }
                events = all.compactMap { n in
                    guard n.start + n.length > f + 1e-6 else { return nil }
                    var m = n
                    if m.start < f { m.length -= f - m.start; m.start = f; m.attack = true }
                    m.start -= f
                    return m
                }
                beats = Double(bar.beats) - f + holds.reduce(0) { $0 + $1.extra }
                label = number
                lastTrailingRest = song.trailingRest(bar: number) * samplesPerBeat
            case .ending:
                events = arranger.ending(key: song.key, transpose: transpose)
                    + (dynamics == .soft ? [] : Arranger.drumEnding()) // 마지막 화음에 크래시
                beats = 4
                label = 0
                lastDrums = nil
                finished = true
                endSample = nextBarSample + Double(beats) * samplesPerBeat + 1.5 * sampleRate // 1.5초 여운
            }
            enqueue(events, at: nextBarSample, samplesPerBeat: samplesPerBeat)
            barStarts.append((nextBarSample, label))
            nextBarSample += Double(beats) * samplesPerBeat
        }

        // 곧 울릴 음만 음원 모듈에 보낸다 (정지하면 남은 음은 버림)
        let due = pending.prefix { $0.sample < horizon }
        for e in due {
            send(e.unit, at: e.sample, e.bytes)
            held[Held(unit: ObjectIdentifier(e.unit), note: e.bytes[1])] = e.bytes[0] & 0xF0 == 0x90 ? e.bytes[2] : nil
        }
        pending.removeFirst(due.count)
        sentUntil = max(sentUntil, horizon)

        showPosition(at: t)
        if let endSample, t >= endSample { stop() }
    }

    /// 음들을 예약 목록에 넣음. base: 박 0의 샘플 시각
    private func enqueue(_ events: [NoteEvent], at base: Double, samplesPerBeat: Double) {
        for n in events where !isOff(n.part) {
            let unit = switch n.part { case .piano: piano; case .bass: bass; case .pad: pad; case .melody: lead; case .drums: drums }
            // 사람처럼: 피아노·드럼은 시작을 ±6ms, 세기를 ±6 흔듦
            let human = n.part == .piano || n.part == .drums
            let on = base + n.start * samplesPerBeat + (human ? Double.random(in: -0.006...0.006) * sampleRate : 0)
            // 멜로디가 켜져 있으면 피아노를 조금 여리게 해 멜로디 자리를 비움
            let duck = n.part == .piano && (melodyOn || melodyOnly) ? -12 : 0
            let velocity = human ? UInt8(clamping: Int(n.velocity) + duck + Int.random(in: -6...6)) : n.velocity
            if n.attack { pending.append((on, unit, [0x90, n.note, velocity])) }
            // 같은 음을 다시 누를 때 흔든 시작이 앞 음의 끝보다 먼저 오지 않게, 피아노는 15ms 일찍 뗌
            let release = human ? 0.015 * sampleRate : 1
            if n.release { pending.append((base + (n.start + n.length) * samplesPerBeat - release, unit, [0x80, n.note, 0])) }
        }
        pending.sort { $0.sample < $1.sample }
    }

    private func showPosition(at t: Double) {
        if let i = barStarts.lastIndex(where: { $0.sample <= t }) {
            let label = barStarts[i].bar
            isCountingIn = label == -1
            if label > 0 && label == cueBar { cueBar = nil } // 시작 지점이 연주되기 시작하면 녹색 해제
            isEnding = label == 0
            currentBar = label > 0 ? label : nil
            barStarts.removeFirst(i)
        }
    }

    /// 시작 지점으로 넘어가며 앞 마디를 at에서 끊음: 그 뒤에 누를 음은 버리고, 뗄 음은 at 조금 전에 뗌
    /// (새 마디의 같은 음을 흔든 시작(±6ms)보다 먼저 떼려고 20ms 앞, 이미 보낸 시각보다는 뒤)
    private func cutTail(at: Double) {
        let off = max(sentUntil, at - 0.02 * sampleRate)
        pending = pending.compactMap { e in
            guard e.sample >= off else { return e }
            return e.bytes[0] & 0xF0 == 0x90 ? nil : (off, e.unit, e.bytes) // 끊는 곳(흔든 ±6ms 포함)부터 누를 음은 버림
        }
        pending.sort { $0.sample < $1.sample }
        nextBarSample = at
    }

    /// 드럼 한 마디. 구간이 바뀌어 들어온 마디 첫 박에 크래시, 구간 끝·이동 직전·엔딩 직전 마디 마지막 박에 필인
    private func drumNotes(_ number: Int, _ bar: Bar) -> [NoteEvent] {
        defer { lastBar = number }
        guard let c = conductor else { return [] }
        let crash = lastBar.map { song?.sectionName(ofBar: $0) != song?.sectionName(ofBar: number) || $0 + 1 != number } ?? false
        // 마지막 박이 페르마타면 필인 없이 멈춤
        let held = song?.holds(inBar: number).contains { $0.end > Double(bar.beats) - 1 } ?? false
        let natural = c.isSectionEnd(number)
        let fill = !held && (natural || c.willJumpAfterCurrent)
        lastDrums = held || melodyOnly || drumSound.off || dynamics == .soft || bar.beats < 2 ? nil
            : (bar.beats, dynamics, natural, fill, 60 / tempo * sampleRate)
        return Arranger.drums(beats: bar.beats, dynamics: dynamics, fill: fill, crash: crash)
    }

    private func send(_ unit: AVAudioUnitSampler, at sample: Double, _ bytes: [UInt8]) {
        #if os(macOS)
        if unit === piano, sfz.isLoaded { sfz.send(at: sample, bytes); return }
        #endif
        schedule(unit, at: sample, bytes)
    }

    private func schedule(_ unit: AVAudioUnitSampler, at sample: Double, _ bytes: [UInt8]) {
        guard let block = unit.auAudioUnit.scheduleMIDIEventBlock else { return }
        bytes.withUnsafeBufferPointer { block(AUEventSampleTime(sample), 0, bytes.count, $0.baseAddress!) }
    }
}
