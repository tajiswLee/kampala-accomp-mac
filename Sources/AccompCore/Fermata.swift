/// 페르마타(늘임표). 곡 파일 fermatas에 적은 박의 음을 extra 박만큼 더 울린 뒤 원래 템포로 이어 간다.
extension Song {
    public struct Fermata: Codable, Sendable, Equatable {
        public var bar: Int          // 앱의 마디 번호
        public var beat: Double      // 1부터. 반 박 자리면 2.5처럼
        public var extra: Double?    // 더 울릴 박 수. 없으면 1

        public init(bar: Int, beat: Double, extra: Double? = nil) { self.bar = bar; self.beat = beat; self.extra = extra }
    }

    /// 그 마디의 늘임(박은 0부터, 뒤에 있는 것부터). 범위 밖이나 0 이하로 적힌 것은 무시
    func holds(inBar number: Int) -> [Hold] {
        let marks = (fermatas ?? []).filter { $0.bar == number }
        guard !marks.isEmpty else { return [] }
        let bar = bar(number), beats = Double(bar.beats), melody = melodyNotes(number)
        return marks.compactMap { m in
            let at = m.beat - 1, extra = m.extra ?? 1
            guard at >= 0, at < beats, extra > 0 else { return nil }
            // 늘이는 자리: 그 박에 울리는 멜로디 음. 쉼표면 그 쉼표 전체, 멜로디 없는 곡은 그 박 하나
            var start = at, end = at + 1
            if let note = melody.first(where: { $0.start <= at + 1e-9 && at < $0.end - 1e-9 }) {
                (start, end) = (note.start, note.end)
            } else if self.melody != nil {
                start = melody.last { $0.end <= at + 1e-9 }?.end ?? 0
                end = melody.first { $0.start > at }?.start ?? beats
            }
            end = min(end, beats)
            // 늘이는 음 안에서 코드가 바뀌면 바뀐 코드부터 멈춤
            let chord = bar.segments.map { Double($0.startBeat) }.last { $0 < end - 1e-9 } ?? 0
            return Hold(from: max(start, chord), end: end, extra: extra)
        }.sorted { $0.end > $1.end }
    }
}

/// 늘임 하나: from 박에 울리는 소리를 end 박에서 extra 박만큼 더 끎(박은 마디 안, 0부터)
struct Hold: Equatable, Sendable {
    var from, end, extra: Double

    /// from에 울리고 있는 반주는 그대로 붙들고, from 뒤 end 전에 새로 칠 음(드럼 포함)은 쉬고, end부터는 extra만큼 뒤로 민다.
    /// 멜로디는 빼지 않고 end까지 울리던 음만 늘인다.
    func apply(to events: [NoteEvent]) -> [NoteEvent] {
        events.compactMap { event in
            var e = event
            let stop = e.start + e.length
            if e.start >= end - 1e-6 { e.start += extra; return e }
            if e.part != .melody, e.start > from + 1e-6 { return nil }
            if e.part == .drums { return e }
            if stop > end - 1e-6 { e.length += extra } else if e.part != .melody, stop > from + 1e-6 { e.length = end + extra - e.start }
            return e
        }
    }
}
