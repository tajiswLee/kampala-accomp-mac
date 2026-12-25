/// 음 하나. 시간은 마디 안의 박 단위.
public struct NoteEvent: Equatable, Sendable {
    public enum Part: Sendable { case piano, bass, pad, melody, drums }
    public var part: Part
    public var note: UInt8
    public var velocity: UInt8
    public var start: Double
    public var length: Double
    /// false면 누르지 않음(앞 마디에서 붙임줄로 이어진 음)
    public var attack = true
    /// false면 떼지 않음(다음 마디로 붙임줄로 이어짐)
    public var release = true
}

/// 반주 세기(Q11). 다음 마디부터 적용
public enum Dynamics: Int, CaseIterable, Sendable {
    case soft, normal, full
    public var name: String { ["소프트 · 길게, 베이스 쉼", "보통 · 기본 반주", "풀 · 매 박, 세게"][rawValue] }
}

/// 발라드 반주.
/// - 보통: 피아노 왼손 근음·5도·옥타브 8분음 펼침, 오른손 화음 2박마다, 베이스 근음, 패드
/// - 소프트: 피아노 화음을 코드 길이만큼 길게, 왼손 근음 한 번, 베이스 쉼, 패드 조금 크게
/// - 풀: 오른손 화음 매 박, 베이스 4박 마지막 8분에 옥타브 위로 밀어 줌, 모두 세게
/// 오른손 화음은 앞 화음에서 가장 가깝게 이어지는 자리(보이스 리딩)라 연주 순서대로 한 마디씩 부른다.
public struct Arranger: Sendable {
    /// 직전 오른손 화음(MIDI 음 번호, 낮은 음부터)
    public private(set) var voicing: [Int] = []
    /// 앞 마디에서 붙임줄로 이어져 아직 울리고 있는 멜로디 음
    public private(set) var heldMelody: UInt8?

    public init() {}

    public mutating func notes(for bar: Bar, transpose: Int, dynamics: Dynamics = .normal) -> [NoteEvent] {
        var out: [NoteEvent] = []
        let lift: Int = [-14, 0, 14][dynamics.rawValue]
        func add(_ part: NoteEvent.Part, _ note: Int, _ velocity: Int, _ start: Double, _ length: Double) {
            out.append(NoteEvent(part: part, note: UInt8(note), velocity: UInt8(clamping: velocity + (part == .pad ? 0 : lift)),
                                 start: start, length: length))
        }
        for seg in bar.segments {
            let c = seg.chord
            let root = (c.root + transpose + 120) % 12
            let bassPc = (c.bass + transpose + 120) % 12
            let start = Double(seg.startBeat), end = Double(seg.startBeat + seg.beats)
            voicing = Arranger.voice(pitchClasses: c.handIntervals.map { (root + $0) % 12 }, near: voicing)
            let lh = 45 + (root + 3) % 12             // 왼손 근음 A2~G#3

            // 패드: 소프트에서 조금 크게
            for n in voicing { add(.pad, n - 12, dynamics == .soft ? 66 : 56, start, end - start) }

            if dynamics == .soft {
                for n in voicing { add(.piano, n, 70, start, end - start) }
                add(.piano, lh, 66, start, end - start)
                continue
            }

            // 베이스(A1~G#2): 4박 이상이면 2박마다. 풀이면 마디 끝 8분에 옥타브 위
            let bassNote = 33 + (bassPc + 3) % 12
            var t = start
            while t < end {
                let len = min(end - t, seg.beats >= 4 ? 2 : end - t)
                add(.bass, bassNote, t == start ? 92 : 80, t, len)
                t += len
            }
            if dynamics == .full, seg.beats >= 2 { add(.bass, bassNote + 12, 78, end - 0.5, 0.5) }

            // 오른손 화음: 보통 2박마다, 풀 매 박
            let every = dynamics == .full ? 1.0 : 2.0
            var hit = start
            while hit < end {
                let len = min(every, end - hit)
                for n in voicing { add(.piano, n, hit == start ? 74 : 64, hit, len) }
                hit += len
            }

            // 왼손 8분음 펼침: 근음·5도·옥타브·5도
            let pattern = [lh, lh + 7, lh + 12, lh + 7]
            for k in 0..<(seg.beats * 2) {
                let pos = start + Double(k) / 2
                add(.piano, pattern[k % 4], k == 0 ? 66 : (k % 2 == 0 ? 56 : 48), pos, min(end - pos, 1))
            }
        }
        return out
    }

    /// 드럼 한 마디(일반 MIDI 드럼 음 번호). 소프트는 치지 않음.
    /// - 보통: 하이햇 8분, 킥 1·3박, 사이드 스틱 2·4박 (발라드)
    /// - 풀: 라이드 8분, 킥 1·3·3.5박, 스네어 2·4박, 모두 세게
    /// - 3박: 킥 1, 스네어 3 / 2박: 킥 1, 스네어 2 / 6박(6/8): 킥 1, 스네어 4, 하이햇 박마다
    /// - crash: 첫 박 크래시 심벌(구간이 바뀔 때) / fill: 마지막 박을 16분 필인(스네어·탐)으로
    public static func drums(beats: Int, dynamics: Dynamics, fill: Bool, crash: Bool) -> [NoteEvent] {
        guard dynamics != .soft, beats > 0 else { return [] }
        let full = dynamics == .full
        var out: [NoteEvent] = []
        func hit(_ note: Int, _ velocity: Int, _ at: Double) {
            out.append(NoteEvent(part: .drums, note: UInt8(note), velocity: UInt8(clamping: velocity + (full ? 14 : 0)), start: at, length: 0.25))
        }
        let b = Double(beats)
        let fillFrom = fill && beats >= 2 ? b - 1 : b
        let step = beats == 6 ? 1.0 : 0.5
        var at = 0.0
        while at < fillFrom - 1e-9 {
            hit(full ? 51 : 42, at.truncatingRemainder(dividingBy: 1) == 0 ? 60 : 44, at)
            at += step
        }
        let (kicks, snares): ([Double], [Double]) = switch beats {
        case 4: (full ? [0, 2, 2.5] : [0, 2], [1, 3])
        case 3: ([0], [2])
        case 2: ([0], [1])
        case 6: ([0], [3])
        default: ([0], [])
        }
        for k in kicks where k < fillFrom { hit(36, k == 0 ? 86 : 74, k) }
        for s in snares where s < fillFrom { hit(full ? 38 : 37, 76, s) }
        if crash { hit(49, 80, 0) }
        if fillFrom < b {
            let toms = full ? [50, 47, 45, 43] : [38, 38, 47, 43]  // 높은 탐 → 바닥 탐
            for (i, n) in toms.enumerated() { hit(n, 58 + i * 7, fillFrom + Double(i) * 0.25) }
        }
        return out
    }

    /// 엔딩 화음에 맞춰 킥과 크래시 한 번
    public static func drumEnding() -> [NoteEvent] {
        [NoteEvent(part: .drums, note: 36, velocity: 86, start: 0, length: 1),
         NoteEvent(part: .drums, note: 49, velocity: 84, start: 0, length: 2)]
    }

    /// 엔딩: 곡의 으뜸화음을 길게(4박) 울리고 끝낸다. 멜로디가 이어지고 있으면 뗀다.
    public mutating func ending(key: String, transpose: Int) -> [NoteEvent] {
        let chord = Chord(key) ?? Chord("C")!  // "A", "F#m" 모두 코드로 읽힘
        var out = notes(for: Bar(parsing: chord.name + " . . ."), transpose: transpose, dynamics: .soft)
        let bassNote = 33 + ((chord.root + transpose + 120) % 12 + 3) % 12
        out.append(NoteEvent(part: .bass, note: UInt8(bassNote), velocity: 84, start: 0, length: 4))
        if let held = heldMelody {
            out.append(NoteEvent(part: .melody, note: held, velocity: 0, start: 0, length: 0, attack: false))
            heldMelody = nil
        }
        return out
    }

    /// 가이드 멜로디(한 옥타브 위). 붙임줄이 마디를 넘으면 다시 누르지 않고 이어서 울린다.
    /// 이동(M3)으로 다음 마디 첫 음이 다르면 이어진 음은 그 마디 시작에서 뗀다.
    public mutating func melody(_ notes: [MelodyNote], transpose: Int) -> [NoteEvent] {
        var out: [NoteEvent] = []
        var notes = notes.map { n -> (UInt8, MelodyNote) in (UInt8(clamping: n.pitch + transpose + 12), n) }
        if let held = heldMelody {
            if let first = notes.first, first.1.start == 0, first.0 == held {
                out.append(NoteEvent(part: .melody, note: held, velocity: 0, start: 0, length: first.1.length,
                                     attack: false, release: !first.1.tieOut))
                if first.1.tieOut { return out } // 마디 전체를 이어서 울림
                notes.removeFirst()
            } else {
                out.append(NoteEvent(part: .melody, note: held, velocity: 0, start: 0, length: 0, attack: false))
            }
            heldMelody = nil
        }
        for (i, (note, n)) in notes.enumerated() {
            let tied = n.tieOut && i == notes.count - 1
            out.append(NoteEvent(part: .melody, note: note, velocity: 96, start: n.start, length: n.length, release: !tied))
            if tied { heldMelody = note }
        }
        return out
    }

    /// 피치 클래스들을 G3(55)~E5(76) 안의 밀집 화음으로 쌓되, 앞 화음에서 가장 적게 움직이는 자리를 고른다.
    /// 앞 화음이 없으면 가운데(E4 근처)에 둔다.
    static func voice(pitchClasses: [Int], near previous: [Int]) -> [Int] {
        var pcs: [Int] = []
        for pc in pitchClasses where !pcs.contains(pc) { pcs.append(pc) }
        if pcs.count > 4 { pcs.remove(at: 2) } // 9화음 등은 5음을 뺌
        var best: [Int] = [], bestScore = Int.max
        for inversion in 0..<pcs.count {
            let order = Array(pcs[inversion...] + pcs[..<inversion])
            for low in 55...66 where low % 12 == order[0] {
                var notes = [low]
                for pc in order.dropFirst() {
                    var n = notes.last! + 1
                    while n % 12 != pc { n += 1 }
                    notes.append(n)
                }
                guard notes.last! <= 76 else { continue }
                let score = previous.isEmpty
                    ? abs(notes.reduce(0, +) / notes.count - 64)
                    : notes.map { n in previous.map { abs($0 - n) }.min()! }.reduce(0, +)
                    + previous.map { p in notes.map { abs($0 - p) }.min()! }.reduce(0, +)
                if score < bestScore { best = notes; bestScore = score }
            }
        }
        // 9·13화음 등은 적힌 순서대로 쌓으면 음역을 넘을 수 있음 → 음 이름 순으로 촘촘히
        if best.isEmpty, pcs != pcs.sorted() { return voice(pitchClasses: pcs.sorted(), near: previous) }
        return best
    }
}
