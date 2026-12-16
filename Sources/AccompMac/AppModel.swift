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
    var error: String?
    var notice = ""
    var missingMessage: String?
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
        soundBankFolder = d.string(forKey: "soundBankFolder") ?? ""
        savedSettings = d.data(forKey: "savedSettings") ?? Data()
    }

    /// 창이 뜰 때 한 번. 반주법·가이드 멜로디·카운트인은 켤 때마다 초기값, 악기 음원 등은 마지막 값.
    /// 가이드 멜로디를 끄면 앱을 닫을 때까지 곡을 바꿔도 꺼진 채.
    @ObservationIgnored private var started = false
    func start() {
        guard !started else { return }
        started = true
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

    func open(_ url: URL) {
        guard !Self.samePath(url, songURL) else { return }
        if player.isPlaying { player.stop() }
        do {
            let s = try Song.load(from: url)
            song = s; songURL = url; error = nil; notice = ""
            score = s.source.flatMap { NSImage(contentsOf: url.deletingLastPathComponent().appendingPathComponent($0)) }
            if s.source != nil && score == nil { error = "악보 그림(\(s.source!))을 찾지 못했습니다" }
            player.load(s)
        } catch { self.error = "곡 파일을 읽지 못했습니다: \(error.localizedDescription)" }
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

    func togglePlay() { player.isPlaying ? player.stop() : player.play() }

    func stepDynamics(_ d: Int) {
        player.dynamics = Dynamics(rawValue: min(2, max(0, player.dynamics.rawValue + d))) ?? .normal
    }

    func nudgeTempo(_ d: Double) {
        player.tempo = min(Self.tempoRange.upperBound, max(Self.tempoRange.lowerBound, player.tempo.rounded() + d))
    }

    func transpose(_ d: Int) { player.transpose += d; save() }

    var tempoChanged: Bool {
        song.map { Int($0.tempo.rounded()) != Int(player.tempo.rounded()) } ?? false
    }

    /// 조옮김·인트로를 곡 파일에 씀. 템포는 파일에 저장된 값을 그대로 둠("템포 저장"으로만 바뀜, 12/12 사용자 요청).
    func save() {
        guard let songURL, let song else { return }
        try? Song.saveSettings(tempo: song.tempo, transpose: player.transpose, melodyOn: player.melodyOn,
                               introOn: player.introOn, to: songURL)
    }

    func saveTempo() {
        guard let songURL, song != nil else { return }
        let tempo = player.tempo.rounded()
        do {
            try Song.saveSettings(tempo: tempo, transpose: player.transpose, melodyOn: player.melodyOn,
                                  introOn: player.introOn, to: songURL)
            song?.tempo = tempo
            notice = "템포 \(Int(tempo)) 저장함"
        } catch {
            self.error = "템포를 저장하지 못했습니다: \(error.localizedDescription)"
        }
    }

    // MARK: 표시

    func keyName(_ key: String, _ shift: Int) -> String {
        guard let c = Chord(key) else { return key }
        let names = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]
        return names[(c.root + shift + 120) % 12] + (key.hasSuffix("m") ? "m" : "")
    }

    var positionText: String {
        guard let song else { return "—" }
        if player.isCountingIn { return "카운트…" }
        if player.isEnding { return "엔딩" }
        guard let bar = player.currentBar else { return player.isPlaying ? "…" : "정지" }
        return "\(song.sectionName(ofBar: bar)) · \(bar)마디"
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
