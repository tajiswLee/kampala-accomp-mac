import AccompCore
import AppKit
import SwiftUI

@main
struct AccompApp: App {
    @State private var model = AppModel.shared

    init() {
        // SwiftPM 실행 파일은 앱 번들이 아니라서 직접 일반 앱으로 띄움
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate()
    }

    var body: some Scene {
        Window("kampala-반주앱", id: "main") { ContentView(model: model) }
            .defaultSize(width: 1280, height: 840)
            .commands { PlayCommands(model: model) }
        Settings { SettingsView(model: model) }
        Window("반주 세기 설명", id: "dynamics-help") { DynamicsHelpView() }
            .windowResizability(.contentSize)
    }
}

// MARK: - 메인 창: 사이드바(곡 목록) | 악보 | 인스펙터. 양쪽 패널은 툴바 버튼으로 접음(A안, 12/12 사용자 선택)

struct ContentView: View {
    @Bindable var model: AppModel
    @State private var columns = NavigationSplitViewVisibility.all
    @AppStorage("showInspector") private var showInspector = true

    private var player: Player { model.player }

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            SongList(model: model)
                .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 320)
        } detail: {
            detail
                .inspector(isPresented: $showInspector) {
                    InspectorView(model: model)
                        .inspectorColumnWidth(min: 260, ideal: 290, max: 360)
                }
                .toolbar { toolbar }
        }
        .navigationTitle(model.song?.title ?? "kampala-반주앱")
        .navigationSubtitle(subtitle)
        .alert("악기 음원", isPresented: Binding(get: { model.missingMessage != nil }, set: { if !$0 { model.missingMessage = nil } })) {
            Button("확인") {}
        } message: { Text(model.missingMessage ?? "") }
        .onAppear { model.start() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.reloadSongList() // 다른 곳(Drive 등)에서 곡이 바뀌었을 수 있음
        }
    }

    private var subtitle: String {
        guard let song = model.song else { return "곡을 고르세요" }
        let key = model.keyName(song.key, player.transpose)
        let shift = player.transpose == 0 ? "" : " (\(String(format: "%+d", player.transpose)))"
        return "\(key)조\(shift) · \(song.bars.count)마디"
    }

    @ViewBuilder private var detail: some View {
        if let song = model.song {
            VStack(spacing: 0) {
                SectionBar(model: model, song: song)
                Divider()
                Group {
                    if let score = model.score {
                        // 마디 위치가 없으면 악보만 보여 주고, 이동은 구간 버튼으로
                        let boxes = song.barBoxes.flatMap { $0.count == song.bars.count ? $0 : nil } ?? []
                        ScoreView(image: score, boxes: boxes, player: player, opacity: model.scoreOpacity,
                                  cues: Dictionary((song.cues ?? []).map { ($0.bar, $0.name ?? "") }, uniquingKeysWith: { a, _ in a }),
                                  style: model.boxStyle)
                            .background(.white)
                    } else {
                        BarGrid(song: song, player: player).padding(12)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                StatusBar(model: model)
            }
        } else {
            ContentUnavailableView {
                Label("곡을 고르세요", systemImage: "music.note.list")
            } description: {
                Text(model.songFolder == nil ? "곡 폴더를 고르면 왼쪽에 곡 목록이 나옵니다." : "왼쪽 목록에서 곡을 누르세요.")
            } actions: {
                if model.songFolder == nil { Button("곡 폴더 선택…") { model.chooseSongFolder() } }
            }
            .overlay(alignment: .bottom) { if let e = model.error { Text(e).foregroundStyle(.red).padding() } }
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .principal) {
            Button { model.togglePlay() } label: {
                Label(player.isPlaying ? "정지" : "재생", systemImage: player.isPlaying ? "stop.fill" : "play.fill")
                    .labelStyle(.iconOnly)
                    .frame(width: 22)
            }
            .buttonStyle(.borderedProminent)
            .help(player.isPlaying ? "정지 (스페이스)" : "재생 (스페이스)")
            Button("엔딩") { player.endSong() }
                .help("이 마디를 마치고 엔딩 (E)")
                .disabled(!player.isPlaying)
            Toggle("구간 반복", isOn: Bindable(player).loop)
                .toggleStyle(.button)
                .help("지금 구간을 반복 (L)")
            Button("예약 취소") { player.cancelJump() }
                .help("예약한 이동을 취소 (Esc)")
                .disabled(player.conductor?.pending == nil)
        }
        ToolbarItem(placement: .primaryAction) { DynamicsControl(model: model) }
        ToolbarItem(placement: .primaryAction) { TempoControl(model: model) }
        ToolbarItem(placement: .primaryAction) {
            Button { showInspector.toggle() } label: { Label("인스펙터", systemImage: "sidebar.trailing") }
                .help(showInspector ? "오른쪽 패널 접기" : "오른쪽 패널 펼치기")
        }
    }
}

/// 툴바의 반주 세기: ▼ 풀 ▲ (↑↓ 키). 소프트·보통·풀 3단계, 다음 마디부터 적용
struct DynamicsControl: View {
    @Bindable var model: AppModel

    var body: some View {
        let d = model.player.dynamics
        HStack(spacing: 4) {
            Button { model.stepDynamics(-1) } label: { Image(systemName: "chevron.down") }
                .keyboardShortcut(.downArrow, modifiers: [])
                .help("반주 여리게 (↓)\n\n" + Dynamics.allExplained)
                .disabled(d == .soft)
            VStack(spacing: 0) {
                Text("반주").font(.caption2).foregroundStyle(.secondary)
                Text(d.shortName).font(.callout.weight(.semibold))
            }
            .frame(minWidth: 40)
            .help(d.explanation)
            Button { model.stepDynamics(1) } label: { Image(systemName: "chevron.up") }
                .keyboardShortcut(.upArrow, modifiers: [])
                .help("반주 세게 (↑)\n\n" + Dynamics.allExplained)
                .disabled(d == .full)
        }
        .disabled(model.song == nil)
    }
}

/// 툴바의 템포: − 77 BPM + 저장
struct TempoControl: View {
    @Bindable var model: AppModel

    var body: some View {
        HStack(spacing: 4) {
            Button { model.nudgeTempo(-1) } label: { Image(systemName: "minus") }
                .help("템포 1 내리기")
                .disabled(model.player.tempo <= AppModel.tempoRange.lowerBound)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("\(Int(model.player.tempo))").font(.body.weight(.semibold)).monospacedDigit()
                Text("BPM").font(.caption).foregroundStyle(.secondary)
            }
            .frame(minWidth: 58)
            Button { model.nudgeTempo(1) } label: { Image(systemName: "plus") }
                .help("템포 1 올리기")
                .disabled(model.player.tempo >= AppModel.tempoRange.upperBound)
            Button("템포 저장") { model.saveTempo() }
                .help("지금 템포를 곡 파일(json)의 tempo에 씁니다 (⌘S)")
                .disabled(!model.tempoChanged)
        }
        .disabled(model.song == nil)
    }
}

// MARK: - 사이드바: 곡 폴더의 곡 목록

struct SongList: View {
    @Bindable var model: AppModel

    var body: some View {
        // 실행 인자·열기 창으로 연 경로는 목록의 경로와 표기(한글 정규화 등)가 다를 수 있어 정규화해 비교
        List(selection: Binding(get: { model.songFiles.first { AppModel.samePath($0, model.songURL) } },
                                set: { if let u = $0 { model.open(u) } })) {
            Section(model.songFolder?.lastPathComponent.precomposedStringWithCanonicalMapping ?? "곡 폴더") {
                ForEach(model.songFiles, id: \.self) { url in
                    Text(AppModel.displayName(url)).lineLimit(1).tag(url)
                }
            }
        }
        .listStyle(.sidebar)
        .overlay {
            if model.songFolder == nil {
                ContentUnavailableView("곡 폴더 없음", systemImage: "folder", description: Text("아래 버튼으로 곡 폴더를 고르세요"))
            } else if model.songFiles.isEmpty {
                ContentUnavailableView("곡이 없습니다", systemImage: "music.note", description: Text("이 폴더에 곡 파일(.json)이 없습니다"))
            }
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Button { model.chooseSongFolder() } label: { Label("곡 폴더…", systemImage: "folder") }
                Spacer()
                Button { model.reloadSongList() } label: { Image(systemName: "arrow.clockwise") }
                    .help("곡 목록 새로 고침")
            }
            .buttonStyle(.borderless)
            .padding(10)
        }
    }
}

// MARK: - 악보 위: 구간 버튼과 이동 시점

struct SectionBar: View {
    @Bindable var model: AppModel
    let song: Song

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(song.sections.enumerated()), id: \.offset) { i, section in
                let label = Text(section.name)
                Group {
                    if model.currentSection == i {
                        Button { model.player.tap(section: i) } label: { label }.buttonStyle(.borderedProminent)
                    } else {
                        Button { model.player.tap(section: i) } label: { label }.buttonStyle(.bordered)
                    }
                }
                .buttonBorderShape(.capsule)
                .help(i < 9 ? "\(section.name) 구간으로 이동 (\(i + 1))" : "\(section.name) 구간으로 이동")
            }
            Spacer(minLength: 12)
            Text("이동 시점").font(.caption).foregroundStyle(.secondary)
            Picker("이동 시점", selection: Bindable(model.player).switchAtPhraseEnd) {
                Text("마디 끝").tag(false)
                Text("프레이즈 끝").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
        .controlSize(.small)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}

// MARK: - 악보 아래: 지금 위치 · 예약된 이동 · 알림

struct StatusBar: View {
    @Bindable var model: AppModel

    var body: some View {
        HStack(spacing: 14) {
            Text(model.positionText).font(.callout.weight(.semibold)).monospacedDigit()
            if let p = model.pendingText {
                Label(p, systemImage: "arrow.turn.down.right").foregroundStyle(.orange)
            }
            Spacer()
            if let e = model.error {
                Text(e).foregroundStyle(.red)
            } else if !model.notice.isEmpty {
                Text(model.notice).foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .lineLimit(1)
        .padding(.horizontal, 14)
        .frame(height: 28)
        .background(.bar)
    }
}

// MARK: - 인스펙터: 반주·템포·멜로디·곡·악기·화면

struct InspectorView: View {
    @Bindable var model: AppModel
    @Environment(\.openWindow) private var openWindow
    private var player: Player { model.player }

    var body: some View {
        @Bindable var player = model.player
        Form {
            Section("반주법") {
                Picker("반주법", selection: $player.dynamics) {
                    ForEach(Dynamics.allCases, id: \.self) { Text($0.shortName).tag($0).help($0.explanation) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .help(Dynamics.allExplained)
                Text(player.dynamics.explanation).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text("볼륨이 아니라 반주 방식 · ↑↓ 키").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    HelpLink { openWindow(id: "dynamics-help") }
                        .controlSize(.small)
                        .help("반주 세기 설명 열기")
                }
            }
            Section("템포") {
                HStack {
                    Slider(value: $player.tempo, in: AppModel.tempoRange, step: 1)
                    Text("\(Int(player.tempo))").monospacedDigit().frame(width: 32, alignment: .trailing)
                }
                HStack {
                    Text(model.song.map { "곡 파일: \(Int($0.tempo))" } ?? "").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("템포 저장") { model.saveTempo() }.disabled(!model.tempoChanged)
                }
            }
            Section("가이드 멜로디") {
                Toggle("가이드 멜로디 (M)", isOn: $player.melodyOn)
                Toggle("멜로디만 듣기", isOn: $player.melodyOnly)
                HStack {
                    Text("크기")
                    Slider(value: $model.melodyVolume, in: 0...1)
                    Text("\(Int(model.melodyVolume * 100))%").monospacedDigit().frame(width: 40, alignment: .trailing)
                }
            }
            .disabled(model.song?.melody == nil)
            Section("곡") {
                LabeledContent("조옮김") {
                    HStack(spacing: 8) {
                        Button { model.transpose(-1) } label: { Image(systemName: "minus") }
                        Text(transposeText).monospacedDigit().frame(minWidth: 64)
                        Button { model.transpose(1) } label: { Image(systemName: "plus") }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(player.isPlaying) // 재생 중 바꾸면 이미 예약된 마디와 섞임
                }
                Toggle("카운트인", isOn: $player.countIn)
                Toggle("인트로", isOn: $player.introOn)
                    .onChange(of: player.introOn) { model.save() }
            }
            // 찬양팀 악기 순서. "없음"이면 그 악기를 빼고 연주(건반은 반주의 중심이라 없음 없음)
            Section {
                ForEach(AppModel.Part.allCases, id: \.self) { part in
                    Picker(part.title, selection: Binding(get: { model.sound(part) }, set: { model.setSound(part, $0) })) {
                        ForEach(part.list, id: \.name) { Text($0.available ? $0.name : "\($0.name) (음원 없음)").tag($0.name) }
                    }
                }
            } header: {
                Text("악기")
            } footer: {
                Text("드럼은 소프트 반주에서 쉼. 음원 폴더는 설정(⌘,)에서 바꿉니다.").font(.caption).foregroundStyle(.secondary)
            }
            .disabled(player.isPlaying) // 재생 중 음원 교체는 소리가 끊길 수 있음
            Section("화면") {
                Picker("마디 칸 모양", selection: $model.boxStyle) {
                    ForEach(BoxStyle.allCases) { Text($0.name).tag($0) }
                }
                HStack {
                    Text("악보 배경")
                    Slider(value: $model.scoreOpacity, in: 0...1)
                    Text("\(Int(model.scoreOpacity * 100))%").monospacedDigit().frame(width: 40, alignment: .trailing)
                }
                .disabled(model.score == nil)
            }
        }
        .formStyle(.grouped)
        .toggleStyle(.switch)
        .disabled(model.song == nil)
    }

    private var transposeText: String {
        guard let song = model.song else { return "0" }
        let n = player.transpose == 0 ? "0" : String(format: "%+d", player.transpose)
        return "\(n) · \(model.keyName(song.key, player.transpose))"
    }

}

// MARK: - 메뉴(단축키). 단축키는 메뉴에만 두어 패널을 접어도 동작

struct PlayCommands: Commands {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("곡 폴더 열기…") { model.chooseSongFolder() }.keyboardShortcut("o")
            Button("곡 파일 열기…") { model.chooseSongFile() }.keyboardShortcut("o", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .saveItem) {
            Button("템포 저장") { model.saveTempo() }.keyboardShortcut("s").disabled(!model.tempoChanged)
        }
        CommandGroup(before: .sidebar) {
            Picker("마디 칸 모양", selection: Bindable(model).boxStyle) {
                ForEach(BoxStyle.allCases) { Text($0.name).tag($0) }
            }
            Divider()
        }
        CommandGroup(replacing: .help) {
            Button("반주 세기 설명 (소프트 · 보통 · 풀)") { openWindow(id: "dynamics-help") }
        }
        CommandMenu("연주") {
            Button(model.player.isPlaying ? "정지" : "재생") { model.togglePlay() }
                .keyboardShortcut(.space, modifiers: [])
                .disabled(model.song == nil)
            Button("엔딩") { model.player.endSong() }
                .keyboardShortcut("e", modifiers: [])
                .disabled(!model.player.isPlaying)
            Toggle("구간 반복", isOn: Bindable(model.player).loop)
                .keyboardShortcut("l", modifiers: [])
            Button("예약 취소") { model.player.cancelJump() }
                .keyboardShortcut(.escape, modifiers: [])
                .disabled(model.player.conductor?.pending == nil)
            Divider()
            Toggle("가이드 멜로디", isOn: Bindable(model.player).melodyOn)
                .keyboardShortcut("m", modifiers: [])
                .disabled(model.song?.melody == nil)
            Button("템포 올리기") { model.nudgeTempo(1) }.keyboardShortcut("]", modifiers: [])
            Button("템포 내리기") { model.nudgeTempo(-1) }.keyboardShortcut("[", modifiers: [])
            Divider()
            // 숫자 키 1~9 = 구간 첫 마디로 이동
            ForEach(Array((model.song?.sections ?? []).prefix(9).enumerated()), id: \.offset) { i, section in
                Button("\(section.name) 구간으로 이동") { model.player.tap(section: i) }
                    .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: [])
            }
        }
    }
}

// MARK: - 설정 창(⌘,): 준비할 때만 쓰는 것

struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section("곡 폴더") {
                LabeledContent("폴더") { Text(path(model.songFolder?.path)).lineLimit(1).truncationMode(.middle).textSelection(.enabled) }
                HStack {
                    Spacer()
                    Button("폴더 선택…") { model.chooseSongFolder() }
                }
            }
            Section {
                LabeledContent("폴더") {
                    Text(path(model.soundBankFolder.isEmpty ? Player.defaultSoundBankFolder.path : model.soundBankFolder))
                        .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                }
                HStack {
                    Spacer()
                    Button("기본 폴더") { model.setSoundBankFolder(nil) }.disabled(model.soundBankFolder.isEmpty)
                    Button("폴더 선택…") { model.chooseSoundBankFolder() }
                }
            } header: {
                Text("악기 라이브러리")
            } footer: {
                Text("sf2 음원 파일이 들어 있는 폴더. 고른 음원이 없으면 기본 음원으로 연주합니다.").font(.caption).foregroundStyle(.secondary)
            }
            .disabled(model.player.isPlaying)
            Section {
                HStack {
                    Button("설정 초기화") { model.resetSettings() }
                        .help("가이드 멜로디 피아노(YDP), 반주법 풀, 가이드 멜로디·카운트인 켬, 나머지 기본 음원")
                    Spacer()
                    Button("현재 설정 저장") { model.saveCurrentSettings() }
                    Button("저장한 설정 불러오기") { model.loadSavedSettings() }.disabled(model.savedSettings.isEmpty)
                }
                if !model.notice.isEmpty { Text(model.notice).font(.caption).foregroundStyle(.secondary) }
            } header: {
                Text("설정 한 벌")
            } footer: {
                Text("악기 5개·반주법·가이드 멜로디·멜로디 크기·카운트인·이동 시점·악보 배경·마디 칸 모양. 템포·조옮김·인트로는 곡 파일에 저장되어 빠집니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .disabled(model.player.isPlaying)
        }
        .formStyle(.grouped)
        .frame(width: 560)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func path(_ p: String?) -> String {
        guard let p, !p.isEmpty else { return "선택 안 됨" }
        return p.replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }
}
