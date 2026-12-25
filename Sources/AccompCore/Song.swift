import Foundation

/// 곡 파일(format 1, 마디 묶음 measures 또는 목록 셋). 형식 기준: Drive 프로젝트 폴더 score-to-song/SKILL.md
public struct Song: Codable, Sendable {
    public struct Section: Codable, Sendable {
        public var name: String
        public var start: Int
    }

    public var format: Int
    public var title: String
    public var subtitle: String?
    public var source: String?
    public var key: String
    public var tempo: Double
    public var transpose: Int
    public var sections: [Section]
    public var bars: [String]
    public var order: [[Int]]
    public var introBars: [Int]?
    public var introOn: Bool?
    public var melody: [String]?
    public var melodyOn: Bool?
    /// 마디마다 악보 그림 속 칸 [x0, y0, x1, y1] (그림 크기 대비 0~1)
    public var barBoxes: [[Double]]?
    /// 길게 눌러 시작할 수 있는 지점(사용자가 곡 파일에 적은 것만)
    public var cues: [Cue]?
    /// 페르마타(늘임표)가 붙은 박. 동작은 Fermata.swift
    public var fermatas: [Fermata]?

    public struct Cue: Codable, Sendable, Equatable {
        public var bar: Int          // 앱의 마디 번호
        public var beat: Int?        // 1부터. 없으면 그 마디 멜로디의 "마지막 쉼표 다음 음"이 든 박
        public var name: String?
    }

    /// 그 마디의 시작 지점(없으면 nil)
    public func cue(atBar bar: Int) -> Cue? { cues?.first { $0.bar == bar } }

    /// 시작 지점의 시작 박(0부터). beat가 있으면 그대로, 없으면 멜로디의 마지막 쉼표 다음 음이 든 박
    public func startBeat(of cue: Cue) -> Int {
        let beats = self.bar(cue.bar).beats
        if let b = cue.beat { return min(max(b - 1, 0), beats - 1) }
        guard let melody, cue.bar <= melody.count else { return 0 }
        var pos = 0.0, afterRest: Double?, sawRest = false
        for token in melody[cue.bar - 1].split(separator: " ") {
            guard let (pitch, len, _) = MelodyNote.parse(String(token)) else { continue }
            if pitch == nil { sawRest = true; afterRest = nil } else if sawRest && afterRest == nil { afterRest = pos }
            pos += len
        }
        return min(Int((afterRest ?? 0).rounded(.down)), beats - 1)
    }

    /// 시작 지점에서 건너뛸 박 수: 그 마디의 from 박(0부터)에서 멜로디가 쉬고 있으면 다음 음이 나올 때까지의 길이.
    /// 그 자리에 음이 울리고 있거나, 뒤에 음이 없거나, 멜로디가 없으면 0 (예: "r:8 D4:8 …"의 1박 → 0.5)
    public func leadingRest(bar number: Int, from: Double) -> Double {
        let notes = melodyNotes(number)
        if notes.contains(where: { $0.start <= from + 1e-9 && from < $0.end - 1e-9 }) { return 0 }
        guard let next = notes.first(where: { $0.start >= from - 1e-9 }) else { return 0 }
        return next.start - from
    }

    /// 시작 지점으로 넘어가기 전 마디에서 잘라 낼 박 수: 마지막 음이 끝난 뒤 마디 끝까지의 쉼표 (예: "G4:2. r:4" → 1).
    /// 음이 없는 마디·멜로디 없는 곡은 0
    public func trailingRest(bar number: Int) -> Double {
        guard let last = melodyNotes(number).last else { return 0 }
        return max(0, Double(bar(number).beats) - last.end)
    }

    public static func load(from url: URL) throws -> Song { try decode(Data(contentsOf: url)) }

    /// 곡 파일 읽기. 두 형식을 받는다.
    /// - 마디 묶음: "measures": [{ "n": 1, "bar": "A . . .", "melody": "…", "box": [x0, y0, x1, y1] }, …]
    ///   n은 화면의 칸 번호와 같고 1부터 빠짐없이 차례대로여야 함(사람이 고칠 때 확인용). 읽을 때 아래 세 목록으로 풂
    /// - 목록 셋: "bars", "melody", "barBoxes" (마디 순서대로)
    public static func decode(_ data: Data) throws -> Song {
        guard var obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let measures = obj["measures"] as? [[String: Any]] else {
            return try JSONDecoder().decode(Song.self, from: data).validated()
        }
        for (i, m) in measures.enumerated() where (m["n"] as? Int) != i + 1 {
            throw FileError.measureNumber(position: i + 1, found: m["n"].map { "\($0)" } ?? "없음")
        }
        obj["bars"] = measures.map { $0["bar"] as? String ?? "" }
        let melody = measures.map { $0["melody"] as? String ?? "" }
        if melody.contains(where: { !$0.isEmpty }) { obj["melody"] = melody }      // 전부 비면 멜로디 없는 곡
        let boxes = measures.compactMap { $0["box"] as? [Double] }
        if boxes.count == measures.count { obj["barBoxes"] = boxes }                  // 하나라도 없으면 칸 화면 대신 마디 칸 목록
        obj["measures"] = nil
        return try JSONDecoder().decode(Song.self, from: JSONSerialization.data(withJSONObject: obj)).validated()
    }

    /// 연주나 화면 표시 중에 앱이 멈출 수 있는 내용을 열 때 걸러 이유를 알림(자세한 검사는 check_song.py)
    private func validated() throws -> Song {
        func fail(_ why: String) -> FileError { .content(why) }
        let n = bars.count
        func inRange(_ r: [Int]) -> Bool { r.count == 2 && 1 <= r[0] && r[0] <= r[1] && r[1] <= n }
        guard n > 0 else { throw fail("마디가 없습니다.") }
        if let i = bars.firstIndex(where: { $0.split(separator: " ").isEmpty }) { throw fail("\(i + 1)마디가 비어 있습니다.") }
        guard !order.isEmpty else { throw fail("연주 순서(order)가 비어 있습니다.") }
        if let r = order.first(where: { !inRange($0) }) { throw fail("연주 순서(order)의 \(r)가 맞지 않습니다. 곡은 1~\(n)마디입니다.") }
        if let r = introBars, !inRange(r) { throw fail("인트로(introBars) \(r)가 맞지 않습니다. 곡은 1~\(n)마디입니다.") }
        let starts = sections.map(\.start)
        guard starts.allSatisfy({ (1...n).contains($0) }), zip(starts, starts.dropFirst()).allSatisfy({ $0 < $1 }) else {
            throw fail("구간(sections) 시작 마디 \(starts)가 순서대로가 아니거나 1~\(n)마디를 벗어납니다.")
        }
        if let i = barBoxes?.firstIndex(where: { $0.count != 4 }) { throw fail("\(i + 1)마디 칸(box)은 숫자 4개여야 합니다.") }
        guard (20...300).contains(tempo) else { throw fail("템포 \(tempo)가 20~300을 벗어납니다.") }
        return self
    }

    public enum FileError: LocalizedError {
        case measureNumber(position: Int, found: String)
        case content(String)
        public var errorDescription: String? {
            switch self {
            case .content(let why): why
            case .measureNumber(let p, let found): "곡 파일 measures의 \(p)번째 마디 번호(n)가 \(p)가 아니라 \(found)입니다. n은 1부터 빠짐없이 차례대로 적어야 합니다."
            }
        }
    }

    /// 사용자가 바꾼 값 하나(tempo·transpose·introOn)만 파일에 다시 쓴다. 다른 값은 파일에 적힌 그대로 둠(다른 곳에서 고쳤을 수 있음).
    /// shortcut: 값만 글자로 바꿔 사람이 쓴 파일 모양을 유지함, 앱이 다른 필드도 고치게 되면(M4) 전체 저장으로 교체
    public static func save(_ key: String, _ value: String, to url: URL) throws {
        var text = try String(contentsOf: url, encoding: .utf8)
        if let r = text.range(of: "\"\(key)\"\\s*:\\s*(-?[0-9.]+|true|false)", options: .regularExpression) {
            text.replaceSubrange(r, with: "\"\(key)\": \(value)")
        } else if let brace = text.firstIndex(of: "{") { // 없던 항목은 맨 앞에 넣음
            text.insert(contentsOf: "\n  \"\(key)\": \(value),", at: text.index(after: brace))
        }
        _ = try decode(Data(text.utf8)) // 잘못된 파일을 쓰지 않게 먼저 읽어 봄
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    /// 곡의 박자 = 가장 많은 마디 박 수
    public var meter: Int {
        let counts = Dictionary(grouping: bars.indices.map { bar($0 + 1).beats }) { $0 }.mapValues(\.count)
        return counts.max { ($0.value, $0.key) < ($1.value, $1.key) }?.key ?? 4
    }

    /// 그 마디부터 시작할 때 셀 카운트인 박 수: 박자만큼. 못갖춘마디는 남은 박만(4/4에서 1박짜리 첫 마디면 3).
    /// 못갖춘마디 = 첫 마디, 또는 바로 앞 마디와 합쳐 한 마디가 되는 짧은 마디(중간에 2/4로 바뀐 마디는 아님)
    public func countInBeats(from number: Int) -> Int {
        let n = bar(number).beats, m = meter
        if n < m, number == 1 || bar(number - 1).beats + n == m { return m - n }
        return max(n, m)
    }

    /// 마디 번호(1부터)의 박 수와 코드 구간.
    public func bar(_ number: Int) -> Bar { Bar(parsing: bars[number - 1]) }

    /// 마디 번호의 멜로디 음들. 마디 안의 붙임줄은 합치고, 마지막 음이 다음 마디로 이어지면 tieOut.
    public func melodyNotes(_ number: Int) -> [MelodyNote] {
        guard let melody, number <= melody.count else { return [] }
        var out: [MelodyNote] = []
        var pos = 0.0
        var tiePending = false
        for token in melody[number - 1].split(separator: " ") {
            guard let (pitch, beats, tie) = MelodyNote.parse(String(token)) else { continue }
            if let p = pitch {
                if tiePending, out.last?.pitch == p, out.last?.end == pos {
                    out[out.count - 1].length += beats
                } else {
                    out.append(MelodyNote(pitch: p, start: pos, length: beats))
                }
                out[out.count - 1].tieOut = tie
            }
            tiePending = tie
            pos += beats
        }
        return out
    }

    /// 기본 연주 순서를 마디 번호 목록으로 펼친다.
    public var playOrder: [Int] { order.flatMap { $0[0]...$0[1] } }

    /// 그 마디가 속한 구간 이름.
    public func sectionName(ofBar number: Int) -> String {
        sections.last { $0.start <= number }?.name ?? ""
    }
}

/// 멜로디 음 하나(쉼표는 담지 않음). 시간은 마디 안의 박 단위.
public struct MelodyNote: Equatable, Sendable {
    public var pitch: Int      // MIDI 음 번호
    public var start: Double
    public var length: Double
    public var tieOut = false  // 다음 마디 첫 음으로 이어짐
    var end: Double { start + length }

    /// "C#4:8.~" → (61, 0.75, true), "r:4" → (nil, 1, false)
    static func parse(_ token: String) -> (pitch: Int?, beats: Double, tie: Bool)? {
        let parts = token.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        var dur = parts[1]
        let tie = dur.hasSuffix("~"); if tie { dur.removeLast() }
        let triplet = dur.hasSuffix("t"); if triplet { dur.removeLast() }
        let dotted = dur.hasSuffix("."); if dotted { dur.removeLast() }
        guard let den = Double(dur), den > 0 else { return nil }
        let beats = 4 / den * (dotted ? 1.5 : 1) * (triplet ? 2.0 / 3 : 1)
        if parts[0] == "r" { return (nil, beats, tie) }
        guard let octave = parts[0].last?.wholeNumberValue,
              let (pc, rest) = Chord.note(prefixOf: String(parts[0].dropLast())), rest.isEmpty else { return nil }
        // B#·Cb처럼 옥타브 경계를 넘는 표기는 쓰지 않음
        return ((octave + 1) * 12 + pc, beats, tie)
    }
}

/// 마디 하나: 박 수와 코드 구간 목록.
public struct Bar: Equatable, Sendable {
    public struct Segment: Equatable, Sendable {
        public var startBeat: Int
        public var beats: Int
        public var chord: Chord
    }

    public var beats: Int
    public var segments: [Segment]

    /// "A . E/G# F#m7" → 4박, [A 0~2, E/G# 2~3, F#m7 3~4]
    public init(parsing text: String) {
        let cells = text.split(separator: " ").map(String.init)
        beats = cells.count
        segments = []
        for (i, cell) in cells.enumerated() where cell != "." {
            guard let chord = Chord(cell) else { continue }
            segments.append(Segment(startBeat: i, beats: 0, chord: chord))
        }
        for i in segments.indices {
            let end = i + 1 < segments.count ? segments[i + 1].startBeat : beats
            segments[i].beats = end - segments[i].startBeat
        }
    }
}
