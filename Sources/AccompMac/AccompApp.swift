import AccompCore
import AppKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct AccompApp: App {
    init() {
        // SwiftPM 실행 파일은 앱 번들이 아니라서 직접 일반 앱으로 띄움
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate()
    }

    var body: some Scene {
        WindowGroup("kampala-반주앱") { ContentView() }
            .defaultSize(width: 900, height: 820)
    }
}

struct ContentView: View {
    @State private var player = Player()
    @State private var song: Song?
    @State private var songURL: URL?
    @State private var picking = false
    @State private var error: String?
    @State private var score: NSImage?            // 원본 악보(곡 파일의 source)
    @AppStorage("scoreOpacity2") private var scoreOpacity = 0.6
    @AppStorage("melodyVolume") private var melodyVolume = 1.0
    // 기본값: YDP 그랜드 + 느린 스트링(MuseScore), 사용자 선택(11/28). 파일이 없으면 맥 내장·GeneralUser 웜 패드로 대신함. 키를 바꿔 예전 선택을 새 기본값으로 초기화
    @AppStorage("pianoSound3") private var pianoSound = "YDP 그랜드"
    @AppStorage("padSound2") private var padSound = "느린 스트링 (MuseScore)"
    @AppStorage("leadSound2") private var leadSound = AppSettings.factory.lead
    @AppStorage("bassSound") private var bassSound = AppSettings.factory.bass
    @AppStorage("drumSound") private var drumSound = AppSettings.factory.drums
    @AppStorage("savedSettings") private var savedSettings = Data()   // "현재 설정 저장"으로 저장한 것(한 벌)
    @State private var notice = ""
    @AppStorage("soundBankFolder") private var soundBankFolder = ""   // 비어 있으면 기본 폴더
    @State private var missingMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            transport
            if let song {
                SectionButtons(song: song, player: player)
                if let score {
                    // 마디 위치가 없으면 악보만 보여 주고, 이동은 구간 버튼으로
                    let boxes = song.barBoxes.flatMap { $0.count == song.bars.count ? $0 : nil } ?? []
                    ScoreView(image: score, boxes: boxes, player: player, opacity: scoreOpacity,
                              cues: Dictionary((song.cues ?? []).map { ($0.bar, $0.name ?? "") }, uniquingKeysWith: { a, _ in a }))
                } else {
                    BarGrid(song: song, player: player)
                }
            }
            settings
            if let error { Text(error).foregroundStyle(.red) }
        }
        .padding(12)
        .alert("악기 음원", isPresented: Binding(get: { missingMessage != nil }, set: { if !$0 { missingMessage = nil } })) {
            Button("확인") {}
        } message: { Text(missingMessage ?? "") }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result { open(url) }
        }
        .onAppear { // 실행할 때 곡 파일 경로를 주면 바로 연다 (개발·시험용)
            // 반주법·가이드 멜로디·카운트인은 켤 때마다 초기값(풀, 켜짐, 켜짐)으로 시작. 악기 음원 등은 마지막 값 기억
            // 가이드 멜로디를 끄면 앱을 닫을 때까지 곡을 바꿔도 꺼진 채
            player.dynamics = Dynamics(rawValue: AppSettings.factory.dynamics) ?? .full
            player.melodyOn = AppSettings.factory.melodyOn
            player.countIn = AppSettings.factory.countIn
            player.melodyVolume = Float(melodyVolume)
            if !soundBankFolder.isEmpty { Player.soundBankFolder = URL(fileURLWithPath: soundBankFolder) }
            applySounds()
            warnMissing(selectedSounds)
            if let path = CommandLine.arguments.dropFirst().first(where: { $0.hasSuffix(".json") }) {
                open(URL(fileURLWithPath: path))
                player.melodyOnly = CommandLine.arguments.contains("--melody-only")
                if CommandLine.arguments.contains("--play") { player.play() }
            }
        }
    }

    /// 한 줄: 곡 제목·조 | 지금 위치 | 예약된 이동 | 곡 열기
    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(song?.title ?? "곡을 열어 주세요").font(.title3.bold())
            if let song { Text("\(keyName(song.key, player.transpose))조").foregroundStyle(.secondary) }
            Text(positionText).font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
            Text(pendingText ?? "").foregroundStyle(.red)
            Spacer()
            Button("곡 열기…") { picking = true }
        }
    }

    private var transport: some View {
        HStack(spacing: 12) {
            Button(player.isPlaying ? "■ 정지" : "▶ 재생") { player.isPlaying ? player.stop() : player.play() }
                .keyboardShortcut(.space, modifiers: [])
                .controlSize(.large)
            Button("엔딩 (E)") { player.endSong() }
                .keyboardShortcut("e", modifiers: [])
                .disabled(!player.isPlaying)
            Toggle("구간 반복 (L)", isOn: $player.loop)
                .toggleStyle(.button)
                .keyboardShortcut("l", modifiers: [])
            Button("예약 취소 (Esc)") { player.cancelJump() }
                .keyboardShortcut(.escape, modifiers: [])
                .disabled(player.conductor?.pending == nil)
            Spacer()
            Picker("이동", selection: $player.switchAtPhraseEnd) {
                Text("마디 끝").tag(false)
                Text("프레이즈 끝").tag(true)
            }
            .pickerStyle(.segmented)
            .frame(width: 220)
        }
        .disabled(song == nil)
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("반주법")
                Picker("반주법", selection: $player.dynamics) {
                    ForEach(Dynamics.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 420)
                Button("▼") { step(-1) }.keyboardShortcut(.downArrow, modifiers: [])
                Button("▲") { step(1) }.keyboardShortcut(.upArrow, modifiers: [])
                Spacer()
                Text(notice).foregroundStyle(.secondary)
                Button("설정 초기화") { apply(.factory); notice = "초기값으로 되돌림" }
                    .help("가이드 멜로디 피아노(YDP), 반주법 풀, 가이드 멜로디·카운트인 켬, 나머지 기본 음원")
                    .disabled(player.isPlaying)
                Button("현재 설정 저장") {
                    savedSettings = (try? JSONEncoder().encode(currentSettings)) ?? Data()
                    notice = "저장함"
                }
                Button("저장한 설정 불러오기") {
                    if let s = try? JSONDecoder().decode(AppSettings.self, from: savedSettings) { apply(s); notice = "불러옴" }
                }
                .disabled(player.isPlaying || savedSettings.isEmpty)
            }
            HStack {
                Toggle("♪ 가이드 멜로디 (M)", isOn: $player.melodyOn)
                    .keyboardShortcut("m", modifiers: [])
                    .disabled(song?.melody == nil)
                Toggle("멜로디만 듣기", isOn: $player.melodyOnly)
                    .disabled(song?.melody == nil)
                Text("멜로디 크기")
                Slider(value: $melodyVolume, in: 0...1).frame(width: 110)
                    .onChange(of: melodyVolume) { player.melodyVolume = Float(melodyVolume) }
                    .disabled(song?.melody == nil)
                Text("\(Int(melodyVolume * 100))%").monospacedDigit().frame(width: 40, alignment: .leading)
                Spacer()
            }
            .toggleStyle(.button)
            HStack {
                // 템포는 바꿔도 곡 파일에 바로 쓰지 않고 "템포 저장"을 눌러야 씀(12/12 사용자 요청)
                Text("템포")
                Button("−") { nudgeTempo(-1) }.disabled(player.tempo <= Self.tempoRange.lowerBound)
                Slider(value: $player.tempo, in: Self.tempoRange, step: 1)
                    .frame(width: 220)
                Button("+") { nudgeTempo(1) }.disabled(player.tempo >= Self.tempoRange.upperBound)
                Text("\(Int(player.tempo))").monospacedDigit().frame(width: 36)
                Button("템포 저장") { saveTempo() }
                    .help("지금 템포를 곡 파일(json)의 tempo에 씁니다")
                    .disabled(song.map { Int($0.tempo.rounded()) == Int(player.tempo.rounded()) } ?? true)
                Text("조옮김").padding(.leading, 12)
                Group {
                    Button("−") { player.transpose -= 1; save() }
                    Text(player.transpose == 0 ? "0" : String(format: "%+d", player.transpose)).monospacedDigit().frame(width: 30)
                    Button("+") { player.transpose += 1; save() }
                }
                .disabled(player.isPlaying) // 재생 중 바꾸면 이미 예약된 마디와 섞임
                Spacer()
                Text("악보 배경")
                Slider(value: $scoreOpacity, in: 0...1).frame(width: 110).disabled(score == nil)
                Text("\(Int(scoreOpacity * 100))%").monospacedDigit().frame(width: 40, alignment: .leading)
                Toggle("카운트인", isOn: $player.countIn)
                Toggle("인트로", isOn: $player.introOn)
                    .onChange(of: player.introOn) { save() }
            }
            .toggleStyle(.button)
            // 찬양팀 악기 순서. "없음"이면 그 악기를 빼고 연주(건반은 반주의 중심이라 없음 없음)
            HStack(spacing: 10) {
                soundPicker("가이드 멜로디", Player.leads, $leadSound) { player.leadSound = $0 }
                soundPicker("건반 (코드 반주)", Player.pianos, $pianoSound) { player.pianoSound = $0 }
                soundPicker("베이스", Player.basses, $bassSound) { player.bassSound = $0 }
                soundPicker("패드 (신디)", Player.pads, $padSound) { player.padSound = $0 }
                soundPicker("드럼 (소프트에선 쉼)", Player.drumKits, $drumSound) { player.drumSound = $0 }
                Spacer(minLength: 0)
            }
            HStack {
                Text("악기 라이브러리").foregroundStyle(.secondary)
                Text((soundBankFolder.isEmpty ? Player.defaultSoundBankFolder.path : soundBankFolder).replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                Button("폴더 선택…") { chooseFolder() }
                Button("기본 폴더") { setFolder(nil) }.disabled(soundBankFolder.isEmpty)
                Spacer()
            }
            .disabled(player.isPlaying) // 재생 중 음원 교체는 소리가 끊길 수 있음
        }
        .disabled(song == nil)
    }

    /// 곡과 상관없는 앱 설정(템포·조옮김·인트로는 곡 파일에 저장되므로 뺌)
    private var currentSettings: AppSettings {
        AppSettings(lead: leadSound, piano: pianoSound, bass: bassSound, pad: padSound, drums: drumSound,
                    dynamics: player.dynamics.rawValue, melodyOn: player.melodyOn, melodyVolume: melodyVolume,
                    countIn: player.countIn, atPhraseEnd: player.switchAtPhraseEnd, scoreOpacity: scoreOpacity)
    }

    private func apply(_ s: AppSettings) {
        leadSound = s.lead; pianoSound = s.piano; bassSound = s.bass; padSound = s.pad; drumSound = s.drums
        applySounds()
        warnMissing(selectedSounds)
        player.dynamics = Dynamics(rawValue: s.dynamics) ?? .full
        player.melodyOn = s.melodyOn
        melodyVolume = s.melodyVolume; player.melodyVolume = Float(s.melodyVolume)
        player.countIn = s.countIn
        player.switchAtPhraseEnd = s.atPhraseEnd
        scoreOpacity = s.scoreOpacity
    }

    /// 고른 이름의 음원. 파일이 없어도 그대로 돌려줌(재생기가 기본 음원으로 대신함)
    private func choice(_ list: [Player.SoundChoice], _ name: String) -> Player.SoundChoice {
        list.first { $0.name == name } ?? list[0]
    }

    private var selectedSounds: [Player.SoundChoice] {
        [choice(Player.leads, leadSound), choice(Player.pianos, pianoSound), choice(Player.basses, bassSound),
         choice(Player.pads, padSound), choice(Player.drumKits, drumSound)]
    }

    private func applySounds() {
        player.leadSound = choice(Player.leads, leadSound)
        player.pianoSound = choice(Player.pianos, pianoSound)
        player.bassSound = choice(Player.basses, bassSound)
        player.padSound = choice(Player.pads, padSound)
        player.drumSound = choice(Player.drumKits, drumSound)
        player.reloadSounds() // 폴더가 바뀌면 같은 이름이라도 다시 불러와야 함
    }

    /// 파일이 없는 음원이 있으면 알림. 재생기는 이미 기본 음원(맥 내장·GeneralUser)으로 대신하고 있음
    private func warnMissing(_ sounds: [Player.SoundChoice]) {
        let missing = sounds.filter { !$0.available }.map(\.name)
        // 이미 띄운 알림이 있으면 그대로(설정 불러오기 등으로 메뉴가 한꺼번에 바뀔 때 메뉴마다 덮어쓰지 않게)
        guard !missing.isEmpty, missingMessage == nil else { return }
        missingMessage = "\(missing.joined(separator: ", "))의 악기음원이 없습니다. 기본 음원을 사용합니다.\n\n악기 라이브러리: \(Player.soundBankFolder.path)"
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "선택"
        panel.message = "sf2 음원 파일이 들어 있는 악기 라이브러리 폴더를 고르세요"
        panel.directoryURL = Player.soundBankFolder
        if panel.runModal() == .OK, let url = panel.url { setFolder(url) }
    }

    private func setFolder(_ url: URL?) {
        soundBankFolder = url?.path ?? ""
        Player.soundBankFolder = url ?? Player.defaultSoundBankFolder
        applySounds()
        warnMissing(selectedSounds)
    }

    private func soundPicker(_ title: String, _ list: [Player.SoundChoice], _ selection: Binding<String>,
                             apply: @escaping (Player.SoundChoice) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Picker(title, selection: selection) {
                ForEach(list, id: \.name) { Text($0.available ? $0.name : "\($0.name) (음원 없음)").tag($0.name) }
            }
            .labelsHidden()
            .frame(width: 168)
            .onChange(of: selection.wrappedValue) {
                let c = choice(list, selection.wrappedValue)
                apply(c)
                warnMissing([c])
            }
        }
    }

    private var positionText: String {
        guard let song else { return "—" }
        if player.isCountingIn { return "카운트…" }
        if player.isEnding { return "엔딩" }
        guard let bar = player.currentBar else { return player.isPlaying ? "…" : "정지" }
        return "\(song.sectionName(ofBar: bar)) · \(bar)마디"
    }

    private var pendingText: String? {
        guard let song, let c = player.conductor else { return nil }
        if c.endingRequested { return "이 마디를 마치고 엔딩" }
        guard let p = c.pending else { return nil }
        let bar = c.order[p.index]
        let when = p.atPhraseEnd ? "프레이즈 끝에서" : "다음 마디에서"
        return "\(when) → \(song.sectionName(ofBar: bar)) \(bar)마디 · 이후 \(c.after(p))"
    }

    private func step(_ d: Int) {
        player.dynamics = Dynamics(rawValue: min(2, max(0, player.dynamics.rawValue + d))) ?? .normal
    }

    private func open(_ url: URL) {
        do {
            let s = try Song.load(from: url)
            song = s; songURL = url; error = nil
            score = s.source.flatMap { NSImage(contentsOf: url.deletingLastPathComponent().appendingPathComponent($0)) }
            player.load(s)
        } catch { self.error = "곡 파일을 읽지 못했습니다: \(error.localizedDescription)" }
    }

    static let tempoRange: ClosedRange<Double> = 40...160

    private func nudgeTempo(_ d: Double) {
        player.tempo = min(Self.tempoRange.upperBound, max(Self.tempoRange.lowerBound, player.tempo.rounded() + d))
    }

    /// 조옮김·인트로를 곡 파일에 씀. 템포는 파일에 저장된 값을 그대로 둠("템포 저장"으로만 바뀜).
    private func save() {
        guard let songURL, let song else { return }
        try? Song.saveSettings(tempo: song.tempo, transpose: player.transpose, melodyOn: player.melodyOn,
                               introOn: player.introOn, to: songURL)
    }

    private func saveTempo() {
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

    private func keyName(_ key: String, _ shift: Int) -> String {
        guard let c = Chord(key) else { return key }
        let names = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]
        return names[(c.root + shift + 120) % 12] + (key.hasSuffix("m") ? "m" : "")
    }
}

/// 구간별 마디 칸(악보 그림의 마디 위치가 없는 곡용). 누르면 이동 예약(정지 중이면 그 마디부터 재생).
struct BarGrid: View {
    let song: Song
    let player: Player

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(song.sections.enumerated()), id: \.offset) { i, section in
                    HStack(alignment: .top, spacing: 10) {
                        Text(section.name).frame(width: 70, alignment: .leading)
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(150), spacing: 6), count: 4), alignment: .leading, spacing: 6) {
                            ForEach(range(of: i), id: \.self) { bar in cell(bar) }
                        }
                    }
                }
            }
        }
    }

    private func range(of i: Int) -> [Int] {
        let start = song.sections[i].start
        let end = i + 1 < song.sections.count ? song.sections[i + 1].start - 1 : song.bars.count
        return Array(start...end)
    }

    private func cell(_ bar: Int) -> some View {
        let current = player.currentBar == bar
        let target = player.conductor?.pending.map { player.conductor!.order[$0.index] == bar } ?? false
        let chords = song.bars[bar - 1].split(separator: " ").filter { $0 != "." }.joined(separator: " ")
        return Button { player.tap(bar: bar) } label: {
            HStack {
                Text("\(bar)").font(.caption).foregroundStyle(.secondary).frame(width: 22, alignment: .leading)
                Text(chords).font(.body.weight(.medium)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(current ? Color.accentColor.opacity(0.35) : Color.secondary.opacity(0.08), in: .rect(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(target ? Color.orange : .clear, lineWidth: 3))
        }
        .buttonStyle(.plain)
    }
}

/// 구간 버튼. 숫자 키 1~9 = 구간 첫 마디로 이동
struct SectionButtons: View {
    let song: Song
    let player: Player

    var body: some View {
        HStack {
            ForEach(Array(song.sections.enumerated()), id: \.offset) { i, section in
                Button("\(i + 1) \(section.name)") { player.tap(section: i) }
                    .keyboardShortcut(i < 9 ? KeyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: []) : nil)
            }
        }
    }
}

/// 원본 악보 위의 마디를 눌러 이동. 창 너비에 맞춰 키우고 휠로 위아래를 넘긴다.
struct ScoreView: View {
    let image: NSImage
    let boxes: [[Double]]
    let player: Player
    let opacity: Double
    /// 시작 지점이 있는 마디 → 이름 (곡 파일 cues)
    let cues: [Int: String]
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = w * image.size.height / max(1, image.size.width)
            ScrollView(.vertical) {  // 위아래 위치는 사용자가 휠로 정한 대로 둠(자동 이동 없음)
                    ZStack(alignment: .topLeading) {
                        Image(nsImage: image).resizable().frame(width: w, height: h).opacity(opacity)
                        ForEach(boxes.indices, id: \.self) { i in
                            cell(bar: i + 1, rect: CGRect(x: boxes[i][0] * w, y: boxes[i][1] * h,
                                                          width: (boxes[i][2] - boxes[i][0]) * w,
                                                          height: (boxes[i][3] - boxes[i][1]) * h))
                        }
                    }
                    .frame(width: w, height: h)
            }
        }
    }

    /// 마디 칸: 파란 테두리(2), 누른 곳(이동 예약) 붉은 테두리(6), 지금 마디는 옅게 칠함.
    /// 왼쪽 위에 칸 번호(파란 바탕). 시작 지점(cues) 마디는 그 옆에 초록 ▶ 표시, 0.7초 이상 누르면 녹색으로 칠해지고 그 지점부터 시작.
    private func cell(bar: Int, rect: CGRect) -> some View {
        let current = player.currentBar == bar
        let target = player.conductor?.pending.map { player.conductor!.order[$0.index] == bar } ?? false
        let cueName = cues[bar]
        let fill: Color = player.cueBar == bar ? .green.opacity(0.35) : current ? Color.accentColor.opacity(0.22) : .clear
        let tap = TapGesture().onEnded { player.tap(bar: bar) }
        let hold = LongPressGesture(minimumDuration: 0.7).onEnded { _ in player.hold(bar: bar) }
        return Rectangle()
            .fill(fill)
            .overlay(Rectangle().strokeBorder(target ? Color.red : Color.blue.opacity(0.7), lineWidth: target ? 6 : 2))
            .overlay(alignment: .topLeading) {
                // 칸 번호(앱이 인식한 순서 = 곡 파일 마디 번호, 악보에 인쇄된 마디 번호와 다를 수 있음) + 시작 지점 이름
                HStack(spacing: 3) {
                    Text("\(bar)").font(.caption2.bold()).monospacedDigit().foregroundStyle(.white)
                        .padding(.horizontal, 4).background(Color.blue.opacity(0.75), in: .rect(cornerRadius: 3))
                    if let cueName {
                        Text("▶ \(cueName)").font(.caption2.bold()).foregroundStyle(.white)
                            .padding(.horizontal, 4).background(.green, in: .rect(cornerRadius: 3))
                    }
                }
                .padding(3)
            }
            .contentShape(Rectangle())
            .gesture(cueName != nil ? AnyGesture(hold.exclusively(before: tap).map { _ in () }) : AnyGesture(tap.map { _ in () }))
            .frame(width: rect.width, height: rect.height)
            .id(bar)  // padding 안쪽에 둬야 스크롤 위치가 칸 자리를 가리킴(offset은 배치 위치를 안 바꿈)
            .padding(.leading, rect.minX)
            .padding(.top, rect.minY)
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

    /// 초기값(사용자 지정 11/28): 가이드 멜로디 피아노(YDP), 반주법 풀, 가이드 멜로디·카운트인 켬. 나머지는 이전 기본값
    static let factory = AppSettings(
        lead: "피아노 (YDP 그랜드)", piano: "YDP 그랜드", bass: "핑거 베이스 (GeneralUser)",
        pad: "느린 스트링 (MuseScore)", drums: "스탠다드 (GeneralUser)",
        dynamics: Dynamics.full.rawValue, melodyOn: true, melodyVolume: 1, countIn: true, atPhraseEnd: false, scoreOpacity: 0.6)
}
