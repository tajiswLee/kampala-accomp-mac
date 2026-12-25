import Foundation
import Testing
@testable import AccompCore

@Test func chordParsing() {
    #expect(Chord("A")!.intervals == [0, 4, 7])
    let fsm7 = Chord("F#m7")!
    #expect(fsm7.root == 6 && fsm7.intervals == [0, 3, 7, 10])
    let slash = Chord("E/G#")!
    #expect(slash.root == 4 && slash.bass == 8)
    #expect(Chord("Bbmaj7")!.root == 10 && Chord("Bbmaj7")!.intervals == [0, 4, 7, 11])
    #expect(Chord("Bm7b5")!.intervals == [0, 3, 6, 10])
    #expect(Chord("H") == nil)
    #expect(Chord("A/X") == nil)
}

@Test func barParsing() {
    let bar = Bar(parsing: "A . E/G# F#m7")
    #expect(bar.beats == 4)
    #expect(bar.segments.map(\.startBeat) == [0, 2, 3])
    #expect(bar.segments.map(\.beats) == [2, 1, 1])
    #expect(Bar(parsing: "D .").beats == 2)
}

@Test func arrangerFillsBar() {
    var arranger = Arranger()
    let notes = arranger.notes(for: Bar(parsing: "A . E/G# ."), transpose: 0)
    #expect(notes.allSatisfy { $0.start >= 0 && $0.start + $0.length <= 4 })
    // 왼손 8분음 8개 (오른손 화음은 3음씩 2번)
    let piano = notes.filter { $0.part == .piano }
    #expect(piano.count == 8 + 3 * 2)
    // 슬래시 코드 → 베이스는 G#
    #expect(notes.filter { $0.part == .bass }.map(\.note) == [33, 44])
    #expect(notes.contains { $0.part == .pad })
    // 조옮김 +2 → A가 B로
    var a2 = Arranger()
    #expect(a2.notes(for: Bar(parsing: "A . . ."), transpose: 2).filter { $0.part == .bass }.map(\.note) == [35, 35])
}

@Test func voiceLeadingMovesLittle() {
    // A → E/G# → F#m7 → D: 화음마다 구성음을 모두 담고, 범위 안이며, 한 번에 크게 뛰지 않음
    var prev: [Int] = []
    for name in ["A", "E/G#", "F#m7", "D", "E", "A"] {
        let c = Chord(name)!
        let v = Arranger.voice(pitchClasses: c.intervals.map { (c.root + $0) % 12 }, near: prev)
        #expect(Set(v.map { $0 % 12 }) == Set(c.intervals.map { (c.root + $0) % 12 }), "\(name) \(v)")
        #expect(v.allSatisfy { (55...76).contains($0) }, "\(name) \(v)")
        if !prev.isEmpty {
            let move = v.map { n in prev.map { abs($0 - n) }.min()! }.max()!
            #expect(move <= 4, "\(name): \(prev) → \(v)")
        }
        prev = v
    }
}

/// 곡 폴더: 환경 변수 ACCOMP_SONGS_DIR, 없으면 홈의 「내 드라이브…」 폴더 아래 @AI_Works/@261127_악보반주/songs
func songFolder() -> URL? {
    if let p = ProcessInfo.processInfo.environment["ACCOMP_SONGS_DIR"] { return URL(fileURLWithPath: p) }
    let home = FileManager.default.homeDirectoryForCurrentUser
    let names = (try? FileManager.default.contentsOfDirectory(atPath: home.path)) ?? []
    for n in names where n.precomposedStringWithCanonicalMapping.hasPrefix("내 드라이브") {
        let d = home.appendingPathComponent(n).appendingPathComponent("@AI_Works/@261127_악보반주/songs")
        if FileManager.default.fileExists(atPath: d.path) { return d }
    }
    return nil
}

/// 곡 폴더(Google Drive)의 곡 파일이 모두 열리고 기본 규칙을 지키는지. 곡 내용은 사용자가 바꾸므로 곡별 값은 보지 않음
@Test func songFolderLoads() throws {
    guard let dir = songFolder() else { return }
    guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
    for url in files where url.pathExtension == "json" {
        let name = url.lastPathComponent
        let song = try Song.load(from: url)
        #expect(!song.bars.isEmpty, "\(name)")
        #expect((1...song.bars.count).allSatisfy { !song.bar($0).segments.isEmpty && song.bar($0).segments[0].startBeat == 0 }, "\(name): 마디 첫 칸은 코드")
        #expect(song.barBoxes.map { $0.count == song.bars.count } ?? true, "\(name): 칸 수")
        #expect(song.melody.map { $0.count == song.bars.count } ?? true, "\(name): 멜로디 마디 수")
        #expect(song.playOrder.allSatisfy { (1...song.bars.count).contains($0) }, "\(name): 연주 순서")
    }
}

@Test func saveChangesOnlyThatValue() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("song-\(UUID()).json")
    let rest = "\"title\": \"t\",\r\n  \"key\": \"A\", \"sections\": [], \"order\": [[1, 1]],\r\n  \"bars\": [\"A . . .\"]\r\n}"
    try "{\r\n  \"format\": 1, \"tempo\": 63,\r\n  \"transpose\": 0,\r\n  \(rest)".write(to: url, atomically: true, encoding: .utf8)
    try Song.save("tempo", "70", to: url)
    try Song.save("transpose", "-2", to: url)
    #expect(try String(contentsOf: url, encoding: .utf8) == "{\r\n  \"format\": 1, \"tempo\": 70,\r\n  \"transpose\": -2,\r\n  \(rest)")
    try Song.save("introOn", "true", to: url) // 없던 항목은 새로 넣음
    let s = try Song.load(from: url)
    #expect(s.introOn == true && s.tempo == 70 && s.transpose == -2)
    let before = try String(contentsOf: url, encoding: .utf8)
    #expect(throws: (any Error).self) { try Song.save("tempo", "0", to: url) } // 열 수 없게 될 값은 쓰지 않음
    #expect(try String(contentsOf: url, encoding: .utf8) == before)
}

@Test func chordQualities() {
    let want: [String: [Int]] = [
        "": [0, 4, 7], "m": [0, 3, 7], "7": [0, 4, 7, 10], "m7": [0, 3, 7, 10], "maj7": [0, 4, 7, 11], "M7": [0, 4, 7, 11], "mM7": [0, 3, 7, 11],
        "2": [0, 4, 7, 14], "add2": [0, 4, 7, 14], "add9": [0, 4, 7, 14], "sus2": [0, 2, 7], "sus4": [0, 5, 7], "sus": [0, 5, 7], "7sus4": [0, 5, 7, 10],
        "6": [0, 4, 7, 9], "m6": [0, 3, 7, 9], "dim": [0, 3, 6], "dim7": [0, 3, 6, 9], "aug": [0, 4, 8], "m7(b5)": [0, 3, 6, 10], "5": [0, 7],
        "7(b9)": [0, 4, 7, 10, 13], "9": [0, 4, 7, 10, 14], "m9": [0, 3, 7, 10, 14], "maj9": [0, 4, 7, 11, 14], "7#11": [0, 4, 7, 10, 18],
        "m11": [0, 3, 7, 10, 17], "m7(11)": [0, 3, 7, 10, 17], "9(13)": [0, 4, 7, 10, 14, 21], "min7": [0, 3, 7, 10],
    ]
    for (q, tones) in want {
        #expect(Chord("C" + q)!.intervals == tones, "C\(q)")
        // 어느 조에서도 오른손이 소리를 냄
        for root in ["C", "Db", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"] {
            let c = Chord(root + q)!
            let v = Arranger.voice(pitchClasses: c.handIntervals.map { (c.root + $0) % 12 }, near: [])
            #expect(Set(v.map { $0 % 12 }) == Set(c.handIntervals.map { (c.root + $0) % 12 }) && v.count <= 4, "\(root)\(q) \(v)")
        }
    }
    #expect(Chord("B7(b9)")!.handIntervals == [0, 4, 10, 13] && Chord("G9(13)")!.handIntervals == [4, 10, 14, 21])
}

@Test func countInFollowsMeter() {
    func song(_ bars: [String]) -> Song { Song(format: 1, title: "t", key: "C", tempo: 60, transpose: 0, sections: [], bars: bars, order: [[1, bars.count]]) }
    let four = "C . . .", three = "C . ."
    #expect(song([four, four]).countInBeats(from: 1) == 4)
    #expect(song([three, three]).countInBeats(from: 1) == 3)
    #expect(song(["C", four, four]).countInBeats(from: 1) == 3)            // 못갖춘마디: 남은 박만
    #expect(song(["C", four, four]).countInBeats(from: 2) == 4)
    #expect(song([four, four, "C .", four]).countInBeats(from: 3) == 4)    // 중간의 2/4 마디는 못갖춘마디가 아님
    #expect(song(["C", three, "C .", "C", three]).countInBeats(from: 4) == 2) // 앞 마디(2박)와 합쳐 한 마디
}

@Test func tapTempo() {
    var t = TapTempo()
    #expect(t.tap(at: 0) == nil && t.tap(at: 0.5) == nil)
    #expect(abs(t.tap(at: 1.0)! - 120) < 0.01)
    #expect(abs(t.tap(at: 1.5)! - 120) < 0.01 && abs(t.tap(at: 2.1)! - 120) < 0.01) // 한 번 늦어도 그대로
    #expect(t.tap(at: 10) == nil)                                                   // 쉬었다 두드리면 새로 셈
}

@Test func soundBankIsBundled() throws {
    let url = try #require(Player.soundBank)
    #expect(try url.resourceValues(forKeys: [.fileSizeKey]).fileSize == 32_319_396)
}

@Test func melodyParsing() {
    #expect(MelodyNote.parse("C#4:8.~")! == (61, 0.75, true))
    #expect(MelodyNote.parse("r:4")!.pitch == nil)
    #expect(MelodyNote.parse("Bb3:8t")!.pitch == 58)
    #expect(MelodyNote.parse("H4:4") == nil)
    // 마디 안 붙임줄은 한 음으로 합침, 마지막 음은 다음 마디로 이어짐
    let song = Song(format: 1, title: "t", key: "A", tempo: 60, transpose: 0, sections: [], bars: ["A . . .", "A . . ."],
                    order: [[1, 2]], melody: ["r:2 r:8 A3:16 A3:16~ A3:16 C#4:8 C#4:16~", "C#4:4 r:2."])
    let bar1 = song.melodyNotes(1)
    #expect(bar1.map(\.pitch) == [57, 57, 61, 61]) // 해(C#4 8분)와 요(C#4 16분)는 다른 음절
    #expect(bar1[1].length == 0.5)                // A3 16 + 16 이음
    #expect(bar1.last!.tieOut && bar1.last!.length == 0.25)
    // 마디를 넘는 붙임줄: 다음 마디 첫 음을 다시 누르지 않음
    var a = Arranger()
    let e1 = a.melody(bar1, transpose: 0)
    #expect(e1.last!.release == false && a.heldMelody == 73)
    let e2 = a.melody(song.melodyNotes(2), transpose: 0)
    #expect(e2.count == 1 && e2[0].attack == false && e2[0].release && e2[0].length == 1)
    #expect(a.heldMelody == nil)
    // 이동해서 다른 음이 오면 이어진 음은 마디 시작에서 뗀다
    var b = Arranger()
    _ = b.melody(bar1, transpose: 0)
    let jumped = b.melody([MelodyNote(pitch: 69, start: 0, length: 1)], transpose: 0)
    #expect(jumped.map(\.attack) == [false, true] && jumped[0].note == 73 && jumped[0].length == 0)
}

// 주님의 선하심 구조: 1절 1-10, 후렴 11-18, 2절 19-28, 브리지 29-36, 순서 1-28 → 11-18 → 29-36
private func structureSong() -> Song {
    Song(format: 1, title: "t", key: "A", tempo: 60, transpose: 0,
         sections: [.init(name: "1절", start: 1), .init(name: "후렴", start: 11), .init(name: "2절", start: 19), .init(name: "브리지", start: 29)],
         bars: Array(repeating: "A . . .", count: 36), order: [[1, 28], [11, 18], [29, 36]], introBars: [33, 36])
}

private func play(_ c: inout Conductor, _ n: Int) -> [Int] {
    (0..<n).compactMap { _ in if case .bar(let b)? = c.next() { b } else { nil } }
}

@Test func conductorFollowsOrder() {
    var c = Conductor(song: structureSong())
    #expect(play(&c, 44) == Array(1...28) + Array(11...18) + Array(29...36))
    #expect(c.next() == nil)
}

@Test func conductorJumpAtBarEnd() {
    var c = Conductor(song: structureSong())
    _ = play(&c, 5)                              // 1~5마디
    c.request(bar: 11, atPhraseEnd: false)       // 1절 중 후렴 누름 → 첫 번째 후렴
    #expect(play(&c, 3) == [11, 12, 13])
    #expect(c.after(Conductor.Jump(index: 10, atPhraseEnd: false)) == "2절")
}

@Test func conductorJumpAtPhraseEnd() {
    var c = Conductor(song: structureSong())
    _ = play(&c, 2)                              // 1, 2마디 (프레이즈 1~4)
    c.request(bar: 11, atPhraseEnd: true)
    #expect(play(&c, 4) == [3, 4, 11, 12])       // 4마디 끝에서 넘어감
    var d = Conductor(song: structureSong())
    _ = play(&d, 9)                              // 9마디: 1절은 10마디로 끝나므로 10마디가 프레이즈 끝
    d.request(bar: 29, atPhraseEnd: true)
    #expect(play(&d, 2) == [10, 29])
}

@Test func conductorOccurrenceRule() {
    // Q14-1: 2절(22마디)에서 후렴 → 두 번째 후렴 → 이후 브리지
    var c = Conductor(song: structureSong())
    _ = play(&c, 22)
    c.request(bar: 11, atPhraseEnd: false)
    #expect(c.pending?.index == 28)
    #expect(c.after(c.pending!) == "브리지")
    #expect(play(&c, 9) == Array(11...18) + [29])
    // 브리지(33마디)에서 후렴 → 뒤에 없으니 마지막 후렴 → 다시 브리지
    var d = Conductor(song: structureSong())
    _ = play(&d, 41)
    d.request(bar: 11, atPhraseEnd: false)
    #expect(play(&d, 9) == Array(11...18) + [29])
    // 같은 곳을 다시 누르면 취소
    d.request(bar: 15, atPhraseEnd: false); d.request(bar: 15, atPhraseEnd: false)
    #expect(d.pending == nil)
}

@Test func conductorLoopEndingIntro() {
    var c = Conductor(song: structureSong())
    _ = play(&c, 12)                             // 후렴 11, 12마디
    c.loop = true
    #expect(play(&c, 8) == [13, 14, 15, 16, 17, 18, 11, 12]) // 후렴 끝에서 후렴 처음으로
    c.loop = false
    c.requestEnding()
    #expect(c.next() == .ending)
    #expect(c.next() == nil)
    var i = Conductor(song: structureSong(), intro: true)
    #expect(play(&i, 6) == [33, 34, 35, 36, 1, 2])
    var j = Conductor(song: structureSong())     // 정지 상태에서 마디를 누르면 그 마디부터 시작
    j.request(bar: 29, atPhraseEnd: true)
    #expect(play(&j, 2) == [29, 30])
}

@Test func dynamicsChangeDensity() {
    let bar = Bar(parsing: "A . . .")
    var a = Arranger(), b = Arranger(), c = Arranger()
    let soft = a.notes(for: bar, transpose: 0, dynamics: .soft)
    let normal = b.notes(for: bar, transpose: 0, dynamics: .normal)
    let full = c.notes(for: bar, transpose: 0, dynamics: .full)
    #expect(!soft.contains { $0.part == .bass })                         // 소프트: 베이스 쉼
    #expect(soft.filter { $0.part == .piano }.count == 4)                 // 화음 3음 + 왼손 1음
    #expect(full.filter { $0.part == .piano }.count > normal.filter { $0.part == .piano }.count)
    #expect(full.filter { $0.part == .piano }.map(\.velocity).max()! > normal.filter { $0.part == .piano }.map(\.velocity).max()!)
    var e = Arranger()
    let end = e.ending(key: "A", transpose: 2)                            // B로 조옮김한 엔딩
    #expect(end.contains { $0.part == .bass && $0.note == 35 && $0.length == 4 })
    #expect(end.allSatisfy { $0.start + $0.length <= 4 })
}

@Test func transposeMovesChordsAndMelody() {
    // A → B(+2): 반주 화음과 멜로디가 함께 2반음 올라감
    var a = Arranger(), b = Arranger()
    let bar = Bar(parsing: "A . . .")
    let up = Set(b.notes(for: bar, transpose: 2).filter { $0.part == .piano }.map { Int($0.note) % 12 })
    let base = Set(a.notes(for: bar, transpose: 0).filter { $0.part == .piano }.map { (Int($0.note) + 2) % 12 })
    #expect(up == base)
    var m = Arranger()
    let mel = m.melody([MelodyNote(pitch: 61, start: 0, length: 1)], transpose: 2)
    #expect(mel[0].note == 61 + 12 + 2)
}

@Test func cueStartsAtPickup() throws {
    // 주가 일하시네 10마디: "Bb3:2 r:4 Bb4:8 A4:8" → 마지막 쉼표 다음 음(B♭4)은 넷째 박(0부터 3)
    var song = Song(format: 1, title: "t", key: "Bb", tempo: 76, transpose: 0, sections: [.init(name: "절", start: 1)],
                    bars: ["Bb . . .", "Bb . Bb/D ."], order: [[1, 2]],
                    melody: ["Bb3:1", "Bb3:2 r:4 Bb4:8 A4:8"])
    song.cues = [Song.Cue(bar: 2, beat: nil, name: "후렴")]
    #expect(song.startBeat(of: song.cue(atBar: 2)!) == 3)
    #expect(song.startBeat(of: Song.Cue(bar: 2, beat: 2, name: nil)) == 1)   // beat를 적으면 그대로(1부터 → 0부터)
    #expect(song.cue(atBar: 1) == nil)
    // 진행: 정지 상태에서 시작 지점 → 2마디를 3박부터, 그다음은 정상 진행
    var c = Conductor(song: song)
    c.request(bar: 2, atPhraseEnd: false, fromBeat: 3)
    #expect(c.next() == .partial(2, from: 3))
    #expect(c.next() == nil)
}

@Test func cueSkipsRests() throws {
    // 그가 오신 이유: 37마디 "G4:2. r:4"에서 17마디(1박) "r:8 D4:8 G4:8 B4:8"로 → 37마디 끝 1박, 17마디 앞 반 박을 건너뜀
    var song = Song(format: 1, title: "t", key: "G", tempo: 72, transpose: 0, sections: [.init(name: "후렴", start: 1)],
                    bars: ["D .", "G . . ."], order: [[1, 2]],
                    melody: ["r:8 D4:8 G4:8 B4:8", "G4:2. r:4"])
    song.cues = [Song.Cue(bar: 1, beat: 1, name: "후렴")]
    #expect(song.leadingRest(bar: 1, from: 0) == 0.5)
    #expect(song.leadingRest(bar: 1, from: 1) == 0)        // 그 박에 음이 있으면 0
    #expect(song.leadingRest(bar: 2, from: 1) == 0)        // 앞에서 울리던 음이 이어지면 0
    #expect(song.leadingRest(bar: 2, from: 3) == 0)        // 뒤에 음이 없으면 0
    #expect(song.trailingRest(bar: 2) == 1)
    #expect(song.trailingRest(bar: 1) == 0)
    // 1박 시작 지점도 시작 지점(partial)으로 → 재생기가 앞 쉼표를 건너뜀. 보통 이동은 그대로 마디
    var c = Conductor(song: song)
    c.request(bar: 2, atPhraseEnd: false)
    #expect(c.next() == .bar(2))
    #expect(!c.willJumpToCueAfterCurrent)
    c.request(bar: 1, atPhraseEnd: false, fromBeat: song.startBeat(of: song.cues![0]))
    #expect(c.willJumpToCueAfterCurrent)                   // 재생기가 2마디 끝 쉼표를 잘라 냄
    #expect(c.next() == .partial(1, from: 0))
    c.request(bar: 2, atPhraseEnd: false)
    #expect(!c.willJumpToCueAfterCurrent)
}

@Test func drumPattern() {
    // 소프트는 드럼 없음
    #expect(Arranger.drums(beats: 4, dynamics: .soft, fill: true, crash: true).isEmpty)
    // 보통 4박: 킥 1·3박(0·2), 사이드 스틱 2·4박(1·3), 하이햇 8분 8개
    let normal = Arranger.drums(beats: 4, dynamics: .normal, fill: false, crash: false)
    #expect(normal.filter { $0.note == 36 }.map(\.start) == [0, 2])
    #expect(normal.filter { $0.note == 37 }.map(\.start) == [1, 3])
    #expect(normal.filter { $0.note == 42 }.count == 8)
    #expect(normal.allSatisfy { $0.part == .drums })
    // 필인: 마지막 박(3~4)은 하이햇·스네어 대신 16분 4개, 크래시는 첫 박
    let fill = Arranger.drums(beats: 4, dynamics: .full, fill: true, crash: true)
    #expect(fill.filter { $0.start >= 3 }.map(\.start) == [3, 3.25, 3.5, 3.75])
    #expect(fill.contains { $0.note == 49 && $0.start == 0 })
    // 3박: 킥 1, 스네어 3(0부터 2)
    #expect(Arranger.drums(beats: 3, dynamics: .normal, fill: false, crash: false).filter { $0.note == 37 }.map(\.start) == [2])
}

@Test @MainActor func soundMenusHaveNone() {
    // 베이스·패드·드럼은 "없음"으로 뺄 수 있고, 건반·멜로디는 항상 연주
    #expect(Player.basses.last!.off && Player.pads.last!.off && Player.drumKits.last!.off)
    #expect(!Player.pianos.contains(where: \.off) && !Player.leads.contains(where: \.off))
}

@Test @MainActor func soundFolderMissingFallsBack() throws {
    // 악기 라이브러리 폴더에 파일이 없으면 available이 false → 재생기는 기본 음원(맥 내장·GeneralUser)으로 대신함
    let empty = FileManager.default.temporaryDirectory.appendingPathComponent("accomp-empty-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
    defer { Player.soundBankFolder = Player.defaultSoundBankFolder; try? FileManager.default.removeItem(at: empty) }
    Player.soundBankFolder = empty
    let ydp = Player.pianos.first { $0.name == "YDP 그랜드" }!
    #expect(!ydp.available)
    #expect(Player.pianos[0].available && Player.basses[0].available && Player.drumKits[0].available) // 기본 음원은 폴더와 무관
}

@Test func measuresFormat() throws {
    // 마디 묶음(measures)은 읽을 때 bars·melody·barBoxes로 풀린다. 목록 셋 형식과 같은 곡이 됨
    let head = #""format": 1, "title": "t", "key": "A", "tempo": 72, "transpose": 0, "sections": [{"name": "절", "start": 1}], "order": [[1, 2]]"#
    func song(_ rest: String) throws -> Song { try Song.decode(Data(("{" + head + ", " + rest + "}").utf8)) }
    let grouped = try song(#""measures": [{"n": 1, "bar": "A . . .", "melody": "A4:1", "box": [0.1, 0.1, 0.5, 0.2]}, {"n": 2, "bar": "D . E .", "melody": "B4:2 C#5:2", "box": [0.5, 0.1, 0.9, 0.2]}]"#)
    let lists = try song(#""bars": ["A . . .", "D . E ."], "melody": ["A4:1", "B4:2 C#5:2"], "barBoxes": [[0.1, 0.1, 0.5, 0.2], [0.5, 0.1, 0.9, 0.2]]"#)
    #expect(grouped.bars == lists.bars && grouped.melody == lists.melody && grouped.barBoxes == lists.barBoxes)
    // 멜로디가 모두 비면 멜로디 없는 곡, 칸이 하나라도 없으면 barBoxes 없음
    let bare = try song(#""measures": [{"n": 1, "bar": "A . . ."}, {"n": 2, "bar": "D .", "melody": "", "box": [0, 0, 1, 1]}]"#)
    #expect(bare.melody == nil && bare.barBoxes == nil && bare.bars == ["A . . .", "D ."])
    // 번호가 어긋나면 읽지 않음(사람이 고치다 빠뜨린 마디를 알리려고)
    #expect(throws: Song.FileError.self) { try song(#""measures": [{"n": 1, "bar": "A . . ."}, {"n": 3, "bar": "D ."}]"#) }
}

@Test func badSongIsRejected() throws {
    // 연주 중에 앱이 멈출 내용은 열 때 거부하고 이유를 알림
    func open(_ change: (inout [String: Any]) -> Void) throws {
        var o: [String: Any] = ["format": 1, "title": "t", "key": "C", "tempo": 72, "transpose": 0, "bars": ["C . . .", "F . . ."],
                                "sections": [["name": "절", "start": 1]], "order": [[1, 2]], "introBars": [1, 2]]
        change(&o)
        _ = try Song.decode(JSONSerialization.data(withJSONObject: o))
    }
    try open { _ in }
    for (key, value) in [("order", [[1, 3]]), ("order", [[2, 1]]), ("order", [[1]]), ("order", [[Int]]()), ("introBars", [0, 2]), ("bars", ["C . . .", ""]),
                         ("bars", [String]()), ("tempo", 0), ("sections", [["name": "a", "start": 2], ["name": "b", "start": 1]]),
                         ("sections", [["name": "a", "start": 9]]), ("barBoxes", [[0.1], [0.2]])] as [(String, Any)] {
        #expect(throws: Song.FileError.self, "\(key): \(value)") { try open { $0[key] = value } }
    }
    #expect(Chord("") == nil && Chord("/") == nil)
}

@Test func fermataHoldsBeat() throws {
    // 찬108 15마디: 3박 마디의 2박(Eb5)에 페르마타. 2박을 1박 더 울리고 3박은 1박 뒤로
    let json = #"{"format":1,"title":"t","key":"Ab","tempo":72,"transpose":0,"sections":[{"name":"절","start":1}],"order":[[1,1]],"measures":[{"n":1,"bar":"Ab . Db","melody":"C5:4 Eb5:4 Db5:4"}],"fermatas":[{"bar":1,"beat":2}]}"#
    var song = try Song.decode(Data(json.utf8))
    #expect(song.holds(inBar: 1) == [Hold(from: 1, end: 2, extra: 1)])
    func play(_ d: Dynamics) -> [NoteEvent] {
        var a = Arranger()
        let bar = song.bar(1)
        let all = a.notes(for: bar, transpose: 0, dynamics: d) + Arranger.drums(beats: 3, dynamics: d, fill: false, crash: false)
            + a.melody(song.melodyNotes(1), transpose: 0)
        return song.holds(inBar: 1).reduce(all) { $1.apply(to: $0) }
    }
    for d in Dynamics.allCases {
        let e = play(d)
        #expect(e.filter { $0.part == .melody }.map(\.start) == [0, 1, 3] && e.filter { $0.part == .melody }.map(\.length) == [1, 2, 1])
        #expect(!e.contains { $0.start > 1.001 && $0.start < 2.999 }, "\(d): 멈춘 동안 새로 치는 음 없음")
        #expect(e.contains { $0.part == .piano && $0.start + $0.length == 3 } && e.contains { $0.part == .pad && $0.start + $0.length == 3 }, "\(d): 화음은 3박째까지 울림")
        #expect(e.allSatisfy { $0.start + $0.length <= 4.001 && $0.length >= 0 })
        #expect(e.contains { $0.part == .pad && $0.start == 3 }, "\(d): Db 화음은 늘인 뒤")
    }
    // 긴 음 중간 박에 적어도 그 음 끝에서 늘림, 음 안에서 코드가 바뀌면 바뀐 코드를 붙듦
    song.melody = ["C5:2."]; song.fermatas = [.init(bar: 1, beat: 2, extra: 2)]
    #expect(song.holds(inBar: 1) == [Hold(from: 2, end: 3, extra: 2)])
    // 쉼표에 붙으면 그 쉼표 전체를 붙듦(마지막 마디 온쉼표 등)
    song.melody = ["r:2."]; song.bars = ["C . ."]; song.fermatas = [.init(bar: 1, beat: 1)]
    #expect(song.holds(inBar: 1) == [Hold(from: 0, end: 3, extra: 1)])
    song.melody = ["C5:4 r:4 C5:4"]; song.fermatas = [.init(bar: 1, beat: 2)]
    #expect(song.holds(inBar: 1) == [Hold(from: 1, end: 2, extra: 1)])
    song.bars = ["Ab . Db"]
    // 멜로디 없는 곡은 그 박 하나. 잘못 적은 것은 무시, 두 개면 뒤엣것부터
    song.melody = nil; song.fermatas = [.init(bar: 1, beat: 1), .init(bar: 1, beat: 3), .init(bar: 1, beat: 9), .init(bar: 1, beat: 2, extra: 0), .init(bar: 7, beat: 1)]
    #expect(song.holds(inBar: 1) == [Hold(from: 2, end: 3, extra: 1), Hold(from: 0, end: 1, extra: 1)])
}

#if os(macOS)
import SfzEngine

private let accurateSalamander = Player.defaultSoundBankFolder
    .appendingPathComponent("AccurateSalamander-V6.3/sfz_live/Accurate-SalamanderGrandPiano_flat.Recommended.sfz")

/// 넣은 사건을 정한 샘플에서 치고, 정지하면 멈추는지(음원이 있는 맥에서만)
@Test(.enabled(if: FileManager.default.fileExists(atPath: accurateSalamander.path)))
func sfzPianoPlaysOnTime() {
    let e = sfz_create()!
    defer { sfz_destroy(e) }
    var left = [Float](repeating: 0, count: 480), right = left
    func peak(from: Double, blocks: Int) -> [Float] { // 10ms마다 최대값
        (0..<blocks).map { i in
            _ = sfz_render(e, from + Double(i) * 480, 480, &left, &right)
            return zip(left, right).reduce(0) { max($0, abs($1.0), abs($1.1)) }
        }
    }
    #expect(!sfz_load(e, "/없는/파일.sfz", 48000))
    #expect(!sfz_render(e, 0, 480, &left, &right)) // 음원이 없으면 무음
    #expect(sfz_load(e, accurateSalamander.path, 48000))
    sfz_push(e, 48000 * 1.2, 0x90, 60, 80)
    let p = peak(from: 48000, blocks: 60) // 1.0초부터 0.6초
    #expect(p[..<20].allSatisfy { $0 == 0 } && p[20...23].max()! > 0.01)
    // 정지: 예약은 버리고 울리던 음은 잦아듦. 정지 뒤에 넣은 음은 남음
    sfz_push(e, 48000 * 2, 0x90, 72, 100)
    sfz_silence(e)
    sfz_push(e, 48000 * 5, 0x90, 64, 80)
    let q = peak(from: 48000 * 1.6, blocks: 360)
    #expect(q[200..<339].allSatisfy { $0 < 0.001 } && q[340...345].max()! > 0.01)
}
#endif
