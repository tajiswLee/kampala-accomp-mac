/// 코드 기호 하나. 음 높이는 피치 클래스(C=0 … B=11).
public struct Chord: Equatable, Sendable {
    public var name: String
    public var root: Int
    public var bass: Int
    /// 근음 기준 반음 간격(근음 0 포함).
    public var intervals: [Int]

    public init?(_ name: String) {
        let parts = name.split(separator: "/", maxSplits: 1).map(String.init)
        guard let (root, rest) = Chord.note(prefixOf: parts[0]) else { return nil }
        var bass = root
        if parts.count == 2 {
            guard let (b, tail) = Chord.note(prefixOf: parts[1]), tail.isEmpty else { return nil }
            bass = b
        }
        self.name = name
        self.root = root
        self.bass = bass
        self.intervals = Chord.intervals(quality: rest)
    }

    static func note(prefixOf s: String) -> (Int, String)? {
        let letters: [Character: Int] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
        guard let first = s.first, let base = letters[first] else { return nil }
        var rest = s.dropFirst()
        var pc = base
        if rest.first == "#" { pc += 1; rest = rest.dropFirst() }
        else if rest.first == "b" { pc -= 1; rest = rest.dropFirst() }
        return ((pc + 12) % 12, String(rest))
    }

    static func intervals(quality q: String) -> [Int] {
        let isMaj = q.hasPrefix("maj")
        var third = 4, fifth = 7
        if q.hasPrefix("m") && !isMaj { third = 3 }
        if q.contains("dim") { third = 3; fifth = 6 }
        if q.contains("aug") || q.contains("+") { fifth = 8 }
        if q.contains("b5") { fifth = 6 }
        if q.contains("sus4") { third = 5 } else if q.contains("sus2") { third = 2 }
        var tones = [0, third, fifth]
        if q.contains("maj7") || q.contains("maj9") { tones.append(11) }
        else if q.contains("dim7") { tones.append(9) }
        else if q.contains("7") || (q.contains("9") && !q.contains("add")) { tones.append(10) }
        else if q.contains("6") { tones.append(9) }
        if q.contains("9") { tones.append(14) }
        return tones
    }
}
