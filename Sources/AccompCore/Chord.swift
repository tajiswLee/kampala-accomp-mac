import Foundation

/// 코드 기호 하나. 음 높이는 피치 클래스(C=0 … B=11).
public struct Chord: Equatable, Sendable {
    public var name: String
    public var root: Int
    public var bass: Int
    /// 근음 기준 반음 간격(근음 0 포함).
    public var intervals: [Int]

    public init?(_ name: String) {
        let parts = name.split(separator: "/", maxSplits: 1).map(String.init)
        guard let first = parts.first, let (root, rest) = Chord.note(prefixOf: first) else { return nil }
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

    /// 코드 종류 → 근음 기준 간격. 괄호는 무시: "7(b9)" = "7b9". 큰 M은 maj: "M7" = "maj7"
    static func intervals(quality q: String) -> [Int] {
        var s = q.filter { !"() ,".contains($0) }.replacingOccurrences(of: "maj", with: "M").replacingOccurrences(of: "min", with: "m")
        if s == "5" { return [0, 7] }
        let dim = s.contains("dim")
        s = s.replacingOccurrences(of: "dim", with: "o").replacingOccurrences(of: "aug", with: "+")
        var third = 4, fifth = 7
        if s.hasPrefix("m") || s.hasPrefix("-") || dim { third = 3 }
        if dim || s.contains("b5") { fifth = 6 }
        if s.contains("+") || s.contains("#5") { fifth = 8 }
        if s.contains("sus2") { third = 2 } else if s.contains("sus") { third = 5 }
        var tones = [0, third, fifth]
        // 7음. 9·11·13은 add가 없으면 7음을 품음
        let added = s.contains("add")
        let has6 = s.contains("6"), high = ["9", "11", "13"].contains { s.contains($0) }
        if s.contains("M7") || s.contains("M9") || s.contains("M11") || s.contains("M13") { tones.append(11) }
        else if s.contains("o7") { tones.append(9) }
        else if s.contains("7") || (high && !added && !has6) { tones.append(10) }
        else if has6 { tones.append(9) }
        // 덧붙는 음
        if s.contains("b9") { tones.append(13) } else if s.contains("#9") { tones.append(15) } else if s.contains("9") { tones.append(14) }
        else if s.contains("2") && !s.contains("sus2") { tones.append(14) }                       // C2 = Cadd2
        if s.contains("#11") { tones.append(18) } else if s.contains("11") || s == "4" || s.contains("add4") { tones.append(17) }
        if s.contains("b13") { tones.append(20) } else if s.contains("13") { tones.append(21) }
        return tones
    }

    /// 오른손이 잡을 음(넷까지). 음이 많으면 5음, 그다음 근음(왼손·베이스가 침)을 뺌. 바뀐 5음(b5·#5)은 남김
    var handIntervals: [Int] {
        var t = intervals
        if t.count > 4, let i = t.firstIndex(of: 7) { t.remove(at: i) }
        if t.count > 4 { t.removeFirst() }
        return t
    }
}
