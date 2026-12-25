import AccompCore
import AppKit
import Observation

/// 앱 상태 한 벌. 메인 창·설정 창(⌘,)·메뉴가 같이 쓴다.
/// 앱 설정은 UserDefaults에 둠(키는 예전 @AppStorage 키 그대로라 이전 선택이 이어짐).
@MainActor @Observable
final class AppModel {
    static let shared = AppModel()

    let player = Player()
    var song: Song?
    var songURL: URL?
    var score: NSImage?            // 원본 악보(곡 파일의 source)
    private(set) var scoreSplit: CGFloat? // 두 단 보기에서 나눌 높이
    var error: String?
    var notice = ""
    var missingMessage: String?
    /// 연주 중에 고른 다른 곡. 확인을 받으면 정지하고 엶
    var pendingOpen: URL?
    @ObservationIgnored private var pendingSetItem: UUID?
    /// 그날 부를 곡 순서(앱에 저장)와 거기서 연 줄
    var setlist: [SetItem] { didSet { defaults.set(try? JSONEncoder().encode(setlist), forKey: "setlist") } }
    var setItem: UUID?
    /// 예배 전 점검 결과(있으면 창으로 보임)
    var checks: [SongCheck]?
    /// 예배 모드(전체 화면, 악보만)
    var worship = false
    @ObservationIgnored var activity: NSObjectProtocol?
    @ObservationIgnored private var tapTempo = TapTempo()
    /// 사이드바 곡 목록(곡 폴더의 .json, 이름 순)
    private(set) var songFiles: [URL] = []

    @ObservationIgnored private let defaults = UserDefaults.standard
    var songFolder: URL? { didSet { defaults.set(songFolder?.path ?? "", forKey: "songFolder"); reloadSongList() } }
    // 기본값: Salamander 그랜드(sfz, 사용자 선택 12/16) + 느린 스트링(MuseScore, 11/28). 파일이 없으면 맥 내장·GeneralUser 웜 패드로 대신함
    var leadSound: String { didSet { defaults.set(leadSound, forKey: "leadSound2") } }
    var pianoSound: String { didSet { defaults.set(pianoSound, forKey: "pianoSound3") } }
    var bassSound: String { didSet { defaults.set(bassSound, forKey: "bassSound") } }
    var padSound: String { didSet { defaults.set(padSound, forKey: "padSound2") } }
    var drumSound: String { didSet { defaults.set(drumSound, forKey: "drumSound") } }
    var melodyVolume: Double { didSet { defaults.set(melodyVolume, forKey: "melodyVolume"); player.melodyVolume = Float(melodyVolume) } }
    var scoreOpacity: Double { didSet { defaults.set(scoreOpacity, forKey: "scoreOpacity2") } }
    /// 악보 마디 칸 모양(보기 메뉴·오른쪽 패널에서 고름)
    var boxStyle: BoxStyle { didSet { defaults.set(boxStyle.rawValue, forKey: "boxStyle") } }
    /// 악보 맞춤: 너비·한눈에·두 단
    var scoreFit: ScoreFit { didSet { defaults.set(scoreFit.rawValue, forKey: "scoreFit") } }
    /// 페달 동작: 오른쪽(→·Page Down), 왼쪽(←·Page Up)
    var rightPedal: PedalAction { didSet { defaults.set(rightPedal.rawValue, forKey: "rightPedal") } }
    var leftPedal: PedalAction { didSet { defaults.set(leftPedal.rawValue, forKey: "leftPedal") } }
    /// 악기 라이브러리 폴더. 비어 있으면 기본 폴더
    var soundBankFolder: String { didSet { defaults.set(soundBankFolder, forKey: "soundBankFolder") } }
    /// "현재 설정 저장"으로 저장한 것(한 벌)
    var savedSettings: Data { didSet { defaults.set(savedSettings, forKey: "savedSettings") } }

    static let tempoRange: ClosedRange<Double> = 40...160

    private init() {
        let d = UserDefaults.standard
        let f = AppSettings.factory
        songFolder = (d.string(forKey: "songFolder")).flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
        leadSound = d.string(forKey: "leadSound2") ?? f.lead
        pianoSound = d.string(forKey: "pianoSound3") ?? f.piano
        bassSound = d.string(forKey: "bassSound") ?? f.bass
        padSound = d.string(forKey: "padSound2") ?? f.pad
        drumSound = d.string(forKey: "drumSound") ?? f.drums
        melodyVolume = d.object(forKey: "melodyVolume") as? Double ?? 1
        scoreOpacity = d.object(forKey: "scoreOpacity2") as? Double ?? 0.6
        boxStyle = d.string(forKey: "boxStyle").flatMap(BoxStyle.init(rawValue:)) ?? BoxStyle(rawValue: f.boxStyle ?? "") ?? .thin
        scoreFit = d.string(forKey: "scoreFit").flatMap(ScoreFit.init(rawValue:)) ?? .width
        rightPedal = d.string(forKey: "rightPedal").flatMap(PedalAction.init(rawValue:)) ?? .nextSection
        leftPedal = d.string(forKey: "leftPedal").flatMap(PedalAction.init(rawValue:)) ?? .repeatSection
        setlist = d.data(forKey: "setlist").flatMap { try? JSONDecoder().decode([SetItem].self, from: $0) } ?? []
        soundBankFolder = d.string(forKey: "soundBankFolder") ?? ""
        savedSettings = d.data(forKey: "savedSettings") ?? Data()
    }

    /// 창이 뜰 때 한 번. 반주법·가이드 멜로디·카운트인은 켤 때마다 초기값, 악기 음원 등은 마지막 값.
    /// 가이드 멜로디를 끄면 앱을 닫을 때까지 곡을 바꿔도 꺼진 채.
    @ObservationIgnored private var started = false
    func start() {
        guard !started else { return }
        started = true
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            MainActor.assumeIsolated { self.handleKey(e) } ? nil : e
        }
        // 전체 화면을 다른 방법(초록 버튼 등)으로 나가면 예배 모드도 끝냄
        NotificationCenter.default.addObserver(forName: NSWindow.didExitFullScreenNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { self.setWorship(false) }
        }
        player.dynamics = Dynamics(rawValue: AppSettings.factory.dynamics) ?? .full
        player.melodyOn = AppSettings.factory.melodyOn
        player.countIn = AppSettings.factory.countIn
        player.melodyVolume = Float(melodyVolume)
        if !soundBankFolder.isEmpty { Player.soundBankFolder = URL(fileURLWithPath: soundBankFolder) }
        applySounds()
        warnMissing(selectedSounds)
        reloadSongList()
        // 실행할 때 곡 파일 경로를 주면 바로 연다(개발·시험용). 그 폴더가 곡 폴더가 됨
        if let path = CommandLine.arguments.dropFirst().first(where: { $0.hasSuffix(".json") }) {
            let url = URL(fileURLWithPath: path)
            if !Self.samePath(songFolder, url.deletingLastPathComponent()) {
                songFolder = url.deletingLastPathComponent()
            }
            open(url)
            player.melodyOnly = CommandLine.arguments.contains("--melody-only")
            if CommandLine.arguments.contains("--play") { player.play() }
        }
    }

    // MARK: 곡

    func reloadSongList() {
        guard let songFolder,
              let names = try? FileManager.default.contentsOfDirectory(at: songFolder, includingPropertiesForKeys: nil)
        else { songFiles = []; return }
        songFiles = names.filter { $0.pathExtension.lowercased() == "json" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    static func samePath(_ a: URL?, _ b: URL?) -> Bool {
        guard let a, let b else { return false }
        return a.standardizedFileURL.path.precomposedStringWithCanonicalMapping == b.standardizedFileURL.path.precomposedStringWithCanonicalMapping
    }

    func open(_ url: URL, setItem item: UUID? = nil) {
        guard !Self.samePath(url, songURL) else { setItem = item; return }
        if player.isPlaying { pendingOpen = url; pendingSetItem = item; return } // 실수로 연주가 끊기지 않게 먼저 물어봄
        do {
            let s = try Song.load(from: url)
            song = s; songURL = url; setItem = item; error = nil; notice = ""
            score = s.source.flatMap { NSImage(contentsOf: url.deletingLastPathComponent().appendingPathComponent($0)) }
            scoreSplit = score.flatMap { ScoreLayout.split(s.barBoxes ?? [], image: $0) }
            if s.source != nil && score == nil { error = "악보 그림(\(s.source!))을 찾지 못했습니다" }
            player.load(s)
        } catch { self.error = "곡 파일을 읽지 못했습니다: \(error.localizedDescription)" }
    }

    func openPending() {
        guard let url = pendingOpen else { return }
        pendingOpen = nil
        player.stop()
        open(url, setItem: pendingSetItem)
    }

    func chooseSongFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "선택"
        panel.message = "곡 파일(.json)과 악보 그림이 들어 있는 곡 폴더를 고르세요"
        panel.directoryURL = songFolder
        if panel.runModal() == .OK, let url = panel.url { songFolder = url }
    }

    /// 곡 파일 하나 열기. 그 파일이 든 폴더가 곡 폴더가 됨
    func chooseSongFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.directoryURL = songFolder
        if panel.runModal() == .OK, let url = panel.url {
            songFolder = url.deletingLastPathComponent()
            open(url)
        }
    }

    static func displayName(_ url: URL) -> String {
        url.deletingPathExtension().lastPathComponent.precomposedStringWithCanonicalMapping
    }

    // MARK: 연주

    /// 재생 → 일시 정지 → 이어서 재생 (스페이스)
    func togglePlay() {
        guard song != nil else { return }
        if player.isPaused { player.resume() } else if player.isPlaying { player.pause() } else { player.play() }
    }

    /// 단축키. 메뉴의 단축키는 메뉴가 한 번 갱신되기 전까지 꺼져 있고, 스페이스는 곡 목록·버튼이 가로채며,
    /// 한글 입력 중에는 글자가 달라(M → ㅡ) 듣지 않으므로 키 위치(keyCode)로 직접 받음. 처리했으면 true
    func handleKey(_ e: NSEvent) -> Bool {
        guard song != nil, let w = e.window, w.identifier?.rawValue.hasPrefix("main") == true, w.attachedSheet == nil,
              !(w.firstResponder is NSText), e.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]) else { return false }
        let digits: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25] // 1~9
        let once: () -> Void // 누르고 있어도 한 번만
        switch e.keyCode {
        case 30: nudgeTempo(1); return true
        case 33: nudgeTempo(-1); return true
        case 49: once = { self.togglePlay() }
        case 46 where song?.melody != nil: once = { self.player.melodyOn.toggle() }
        case 14 where player.isPlaying: once = { self.player.endSong() }
        case 37: once = { self.player.loop.toggle() }
        case 17: tapForTempo(); return true
        case 40 where player.isPlaying: once = { self.cycleKeyUp() }
        case 124, 121: once = { self.perform(self.rightPedal) } // → · Page Down
        case 123, 116: once = { self.perform(self.leftPedal) }  // ← · Page Up
        case 53 where player.conductor?.pending != nil: once = { self.player.cancelJump() }
        case let c where digits.contains(c): once = { self.player.tap(section: digits.firstIndex(of: c)!) }
        default: return false
        }
        if !e.isARepeat { once() }
        return true
    }

    func stepDynamics(_ d: Int) {
        player.dynamics = Dynamics(rawValue: min(2, max(0, player.dynamics.rawValue + d))) ?? .normal
    }

    func nudgeTempo(_ d: Double) {
        player.tempo = min(Self.tempoRange.upperBound, max(Self.tempoRange.lowerBound, player.tempo.rounded() + d))
    }

    /// T 키·탭 버튼: 박에 맞춰 세 번 이상 두드리면 그 템포로
    func tapForTempo() {
        guard song != nil, let bpm = tapTempo.tap(at: NSApp.currentEvent?.timestamp ?? ProcessInfo.processInfo.systemUptime) else { return }
        player.tempo = min(Self.tempoRange.upperBound, max(Self.tempoRange.lowerBound, bpm.rounded()))
    }

    /// K 키: 다음 구간부터 반음 → 온음 → 취소
    func cycleKeyUp() {
        switch player.pendingShift {
        case 0: player.raiseKey(by: 1)
        case 1: player.raiseKey(by: 2)
        default: player.raiseKey(by: player.pendingShift)
        }
    }

    func transpose(_ d: Int) {
        player.transpose += d
        write("조옮김", "transpose", String(player.transpose))
    }

    func setIntro(_ on: Bool) {
        player.introOn = on
        write("인트로", "introOn", String(on))
    }

    var tempoChanged: Bool {
        song.map { Int($0.tempo.rounded()) != Int(player.tempo.rounded()) } ?? false
    }

    /// 바꾼 값 하나만 곡 파일에 씀(템포는 "템포 저장"으로만, 12/12 사용자 요청). 실패하면 알림
    @discardableResult
    private func write(_ title: String, _ key: String, _ value: String) -> Bool {
        guard let songURL else { return false }
        do {
            try Song.save(key, value, to: songURL)
            error = nil
            return true
        } catch {
            self.error = "\(title)을(를) 곡 파일에 저장하지 못했습니다: \(error.localizedDescription)"
            return false
        }
    }

    func saveTempo() {
        let tempo = player.tempo.rounded()
        guard song != nil, write("템포", "tempo", String(Int(tempo))) else { return }
        song?.tempo = tempo
        notice = "템포 \(Int(tempo)) 저장함"
    }

    // MARK: 표시

    func keyName(_ key: String, _ shift: Int) -> String {
        guard let c = Chord(key) else { return key }
        let names = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]
        return names[(c.root + shift + 120) % 12] + (key.hasSuffix("m") ? "m" : "")
    }

    var positionText: String {
        guard let song else { return "—" }
        let paused = player.isPaused ? "일시 정지 · " : ""
        if player.isCountingIn { return paused + "카운트…" }
        if player.isEnding { return paused + "엔딩" }
        guard let bar = player.currentBar else { return player.isPlaying ? paused + "…" : "정지" }
        return paused + "\(song.sectionName(ofBar: bar)) · \(bar)마디"
    }

    /// 예약한 조 올리기(예: "다음 구간부터 Bb조")
    var keyUpText: String? {
        guard let song, player.pendingShift != 0 else { return nil }
        return "다음 구간부터 \(keyName(song.key, player.transpose + player.liveShift + player.pendingShift))조"
    }

    var pendingText: String? {
        guard let song, let c = player.conductor else { return nil }
        if c.endingRequested { return "이 마디를 마치고 엔딩" }
        guard let p = c.pending else { return nil }
        let bar = c.order[p.index]
        let when = p.atPhraseEnd ? "프레이즈 끝에서" : "다음 마디에서"
        return "\(when) → \(song.sectionName(ofBar: bar)) \(bar)마디 · 이후 \(c.after(p))"
    }

    /// 지금 연주 중인 구간 번호(0부터)
    var currentSection: Int? {
        guard let song, let bar = player.currentBar else { return nil }
        return song.sections.lastIndex { $0.start <= bar }
    }

    // MARK: 악기·설정

    /// 곡과 상관없는 앱 설정(템포·조옮김·인트로는 곡 파일에 저장되므로 뺌)
    var currentSettings: AppSettings {
        AppSettings(lead: leadSound, piano: pianoSound, bass: bassSound, pad: padSound, drums: drumSound,
                    dynamics: player.dynamics.rawValue, melodyOn: player.melodyOn, melodyVolume: melodyVolume,
                    countIn: player.countIn, atPhraseEnd: player.switchAtPhraseEnd, scoreOpacity: scoreOpacity,
                    boxStyle: boxStyle.rawValue)
    }

    func apply(_ s: AppSettings) {
        leadSound = s.lead; pianoSound = s.piano; bassSound = s.bass; padSound = s.pad; drumSound = s.drums
        applySounds()
        warnMissing(selectedSounds)
        player.dynamics = Dynamics(rawValue: s.dynamics) ?? .full
        player.melodyOn = s.melodyOn
        melodyVolume = s.melodyVolume
        player.countIn = s.countIn
        player.switchAtPhraseEnd = s.atPhraseEnd
        scoreOpacity = s.scoreOpacity
        if let b = s.boxStyle.flatMap(BoxStyle.init(rawValue:)) { boxStyle = b }
    }

    func saveCurrentSettings() {
        savedSettings = (try? JSONEncoder().encode(currentSettings)) ?? Data()
        notice = "설정 저장함"
    }

    func loadSavedSettings() {
        if let s = try? JSONDecoder().decode(AppSettings.self, from: savedSettings) { apply(s); notice = "설정 불러옴" }
    }

    func resetSettings() { apply(.factory); notice = "초기값으로 되돌림" }

    /// 고른 이름의 음원. 파일이 없어도 그대로 돌려줌(재생기가 기본 음원으로 대신함)
    func choice(_ list: [Player.SoundChoice], _ name: String) -> Player.SoundChoice {
        list.first { $0.name == name } ?? list[0]
    }

    var selectedSounds: [Player.SoundChoice] {
        [choice(Player.leads, leadSound), choice(Player.pianos, pianoSound), choice(Player.basses, bassSound),
         choice(Player.pads, padSound), choice(Player.drumKits, drumSound)]
    }

    func applySounds() {
        player.leadSound = choice(Player.leads, leadSound)
        player.pianoSound = choice(Player.pianos, pianoSound)
        player.bassSound = choice(Player.basses, bassSound)
        player.padSound = choice(Player.pads, padSound)
        player.drumSound = choice(Player.drumKits, drumSound)
        player.reloadSounds() // 폴더가 바뀌면 같은 이름이라도 다시 불러와야 함
    }

    /// 메뉴에서 음원 하나를 바꿈
    func setSound(_ part: Part, _ name: String) {
        switch part {
        case .lead: leadSound = name; player.leadSound = choice(Player.leads, name)
        case .piano: pianoSound = name; player.pianoSound = choice(Player.pianos, name)
        case .bass: bassSound = name; player.bassSound = choice(Player.basses, name)
        case .pad: padSound = name; player.padSound = choice(Player.pads, name)
        case .drums: drumSound = name; player.drumSound = choice(Player.drumKits, name)
        }
        warnMissing([choice(part.list, name)])
    }

    enum Part: CaseIterable {
        case lead, piano, bass, pad, drums
        var title: String { ["가이드 멜로디", "건반", "베이스", "패드", "드럼"][Self.allCases.firstIndex(of: self)!] }
        @MainActor var list: [Player.SoundChoice] { [Player.leads, Player.pianos, Player.basses, Player.pads, Player.drumKits][Self.allCases.firstIndex(of: self)!] }
    }

    func sound(_ part: Part) -> String {
        switch part {
        case .lead: leadSound
        case .piano: pianoSound
        case .bass: bassSound
        case .pad: padSound
        case .drums: drumSound
        }
    }

    /// 파일이 없는 음원이 있으면 알림. 재생기는 이미 기본 음원(맥 내장·GeneralUser)으로 대신하고 있음
    func warnMissing(_ sounds: [Player.SoundChoice]) {
        let missing = sounds.filter { !$0.available }.map(\.name)
        // 이미 띄운 알림이 있으면 그대로(설정 불러오기 등으로 메뉴가 한꺼번에 바뀔 때 메뉴마다 덮어쓰지 않게)
        guard !missing.isEmpty, missingMessage == nil else { return }
        missingMessage = "\(missing.joined(separator: ", "))의 악기음원이 없습니다. 기본 음원을 사용합니다.\n\n악기 라이브러리: \(Player.soundBankFolder.path)"
    }

    func chooseSoundBankFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "선택"
        panel.message = "sf2 음원 파일이 들어 있는 악기 라이브러리 폴더를 고르세요"
        panel.directoryURL = Player.soundBankFolder
        if panel.runModal() == .OK, let url = panel.url { setSoundBankFolder(url) }
    }

    func setSoundBankFolder(_ url: URL?) {
        soundBankFolder = url?.path ?? ""
        Player.soundBankFolder = url ?? Player.defaultSoundBankFolder
        applySounds()
        warnMissing(selectedSounds)
    }
}

/// 앱 설정 한 벌. "설정 초기화"는 factory, "현재 설정 저장/불러오기"는 한 벌을 UserDefaults에 둠
struct AppSettings: Codable {
    var lead, piano, bass, pad, drums: String
    var dynamics: Int
    var melodyOn: Bool
    var melodyVolume: Double
    var countIn: Bool
    var atPhraseEnd: Bool
    var scoreOpacity: Double
    /// 마디 칸 모양(12/12 추가). 예전에 저장한 설정에는 없음
    var boxStyle: String?

    /// 초기값(사용자 지정 11/28): 가이드 멜로디 피아노(YDP), 반주법 풀, 가이드 멜로디·카운트인 켬. 나머지는 이전 기본값
    static let factory = AppSettings(
        lead: "피아노 (YDP 그랜드)", piano: "Salamander 그랜드 (sfz)", bass: "핑거 베이스 (GeneralUser)",
        pad: "느린 스트링 (MuseScore)", drums: "스탠다드 (GeneralUser)",
        dynamics: Dynamics.full.rawValue, melodyOn: true, melodyVolume: 1, countIn: true, atPhraseEnd: false, scoreOpacity: 0.6,
        boxStyle: BoxStyle.thin.rawValue)
}
