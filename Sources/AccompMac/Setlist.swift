import AccompCore
import AppKit
import SwiftUI

/// 세트리스트의 한 줄. 같은 곡을 두 번 넣을 수 있어 id를 따로 둠. 곡 폴더 안의 파일 이름만 기억함
struct SetItem: Codable, Identifiable, Hashable {
    var id = UUID()
    var file: String
}

/// 곡 목록에서 고른 줄: 세트리스트의 줄 또는 곡 폴더의 파일
enum SongRow: Hashable {
    case set(UUID)
    case file(URL)
}

/// 점검 결과 한 곡
struct SongCheck: Identifiable {
    let id = UUID()
    let name: String
    let problems: [String]
}

extension AppModel {
    func url(of item: SetItem) -> URL? {
        let name = item.file.precomposedStringWithCanonicalMapping
        return songFiles.first { $0.lastPathComponent.precomposedStringWithCanonicalMapping == name }
    }

    func addToSetlist(_ url: URL) { setlist.append(SetItem(file: url.lastPathComponent)) }

    var selectedRow: SongRow? {
        if let id = setItem, setlist.contains(where: { $0.id == id }) { return .set(id) }
        return songFiles.first { Self.samePath($0, songURL) }.map { .file($0) }
    }

    func select(_ row: SongRow) {
        switch row {
        case .file(let url): open(url)
        case .set(let id):
            guard let item = setlist.first(where: { $0.id == id }) else { return }
            guard let url = url(of: item) else { error = "세트리스트의 「\(item.file)」을(를) 곡 폴더에서 찾지 못했습니다"; return }
            open(url, setItem: id)
        }
    }

    /// 세트리스트에서 지금 곡의 앞(-1)·뒤(+1) 곡. 세트리스트에서 연 곡이 아니면 +1은 첫 곡
    func neighbor(_ step: Int) -> SetItem? {
        guard let i = setlist.firstIndex(where: { $0.id == setItem }) else { return step > 0 ? setlist.first : nil }
        return setlist.indices.contains(i + step) ? setlist[i + step] : nil
    }

    func openNeighbor(_ step: Int) { if let item = neighbor(step) { select(.set(item.id)) } }

    /// 예배 전 점검: 곡 파일이 열리는지, 악보 그림과 마디 칸이 있는지, 고른 음원 파일이 있는지. 세트리스트가 비었으면 곡 폴더 전체
    func runCheck() {
        let targets: [(String, URL?)] = setlist.isEmpty
            ? songFiles.map { (Self.displayName($0), $0) }
            : setlist.map { (Self.displayName(URL(fileURLWithPath: $0.file)), url(of: $0)) }
        var out = [SongCheck(name: "악기 음원", problems: selectedSounds.filter { !$0.available }.map { "\($0.name) 파일이 없어 기본 음원으로 연주합니다" })]
        for (name, url) in targets { out.append(SongCheck(name: name, problems: Self.problems(url))) }
        checks = out
    }

    static func problems(_ url: URL?) -> [String] {
        guard let url else { return ["곡 폴더에 파일이 없습니다"] }
        do {
            let s = try Song.load(from: url)
            var p: [String] = []
            if let source = s.source {
                if NSImage(contentsOf: url.deletingLastPathComponent().appendingPathComponent(source)) == nil { p.append("악보 그림(\(source))을 열 수 없습니다") }
            } else { p.append("악보 그림이 없습니다(마디 칸 목록으로 보임)") }
            if s.source != nil, s.barBoxes?.count != s.bars.count { p.append("악보에 마디 칸 위치가 없어 마디를 누를 수 없습니다") }
            let unknown = Set(s.bars.flatMap { $0.split(separator: " ").map(String.init) }.filter { $0 != "." && Chord($0) == nil })
            if !unknown.isEmpty { p.append("읽지 못하는 코드: \(unknown.sorted().joined(separator: ", "))") }
            return p
        } catch { return ["열 수 없습니다: \(error.localizedDescription)"] }
    }
}

/// 점검 결과 창
struct CheckView: View {
    let checks: [SongCheck]
    let close: () -> Void

    var body: some View {
        let bad = checks.filter { !$0.problems.isEmpty }.count
        VStack(alignment: .leading, spacing: 12) {
            Label(bad == 0 ? "모두 문제없습니다" : "확인할 것이 \(bad)개 있습니다", systemImage: bad == 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.headline).foregroundStyle(bad == 0 ? .green : .orange)
            List(checks) { c in
                VStack(alignment: .leading, spacing: 2) {
                    Label(c.name, systemImage: c.problems.isEmpty ? "checkmark" : "exclamationmark.triangle")
                    ForEach(c.problems, id: \.self) { Text($0).font(.caption).foregroundStyle(.orange).padding(.leading, 24) }
                }
            }
            HStack { Spacer(); Button("닫기", action: close).keyboardShortcut(.defaultAction) }
        }
        .padding(16)
        .frame(width: 460, height: 440)
    }
}

// MARK: - 페달

/// 페달(또는 ← → · Page Up/Down 키)에 줄 수 있는 동작. 책장 넘김용 블루투스 페달은 이 키들을 보냄
enum PedalAction: String, CaseIterable, Identifiable {
    case none, playPause, nextSection, repeatSection, cue, ending, keyUp, nextSong, previousSong
    var id: String { rawValue }
    var name: String {
        switch self {
        case .none: "쓰지 않음"
        case .playPause: "재생 / 일시 정지"
        case .nextSection: "다음 구간으로"
        case .repeatSection: "지금 구간 한 번 더"
        case .cue: "시작 지점(▶)으로"
        case .ending: "엔딩"
        case .keyUp: "다음 구간부터 반음 올리기"
        case .nextSong: "세트리스트 다음 곡"
        case .previousSong: "세트리스트 이전 곡"
        }
    }
}

extension AppModel {
    func perform(_ action: PedalAction) {
        guard let song else { return }
        switch action {
        case .none: break
        case .playPause: togglePlay()
        case .nextSection:
            // 멈춰 있으면 시작(이어 가기), 연주 중이면 연주 순서에서 다음에 나올 다른 구간으로
            if !player.isPlaying || player.isPaused { togglePlay() } else if let bar = player.conductor?.nextSectionBar { player.tap(bar: bar) }
        case .repeatSection:
            if player.isPlaying, !player.isPaused, let i = currentSection { player.tap(section: i) }
        case .cue: if let cue = song.cues?.first { player.hold(bar: cue.bar) }
        case .ending: if player.isPlaying { player.endSong() }
        case .keyUp: player.raiseKey(by: 1)
        case .nextSong: openNeighbor(1)
        case .previousSong: openNeighbor(-1)
        }
    }
}

// MARK: - 연주 중 끄기·화면 잠자기 막기

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// 연주 중 ⌘Q는 한 번 더 물어봄
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard AppModel.shared.player.isPlaying else { return .terminateNow }
        let a = NSAlert()
        a.messageText = "연주 중입니다. 앱을 끝낼까요?"
        a.addButton(withTitle: "계속 연주")
        a.addButton(withTitle: "앱 끝내기")
        return a.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }
}

extension AppModel {
    static var mainWindow: NSWindow? { NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true } }

    /// 연주 중이거나 예배 모드면 화면이 꺼지지 않게 하고, 연주 중에는 창 닫기(⌘W)를 막음
    func updateGuards() {
        let awake = player.isPlaying || worship
        if awake, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "반주 연주")
        } else if !awake, let a = activity {
            ProcessInfo.processInfo.endActivity(a)
            activity = nil
        }
        if player.isPlaying { Self.mainWindow?.styleMask.remove(.closable) } else { Self.mainWindow?.styleMask.insert(.closable) }
    }

    /// 예배 모드: 전체 화면으로 악보만 크게(양쪽 패널 숨김), 곡은 아래 세트리스트 버튼으로만 바꿈
    func setWorship(_ on: Bool) {
        guard worship != on else { return }
        worship = on
        if let w = Self.mainWindow, w.styleMask.contains(.fullScreen) != on { w.toggleFullScreen(nil) }
        updateGuards()
    }
}
