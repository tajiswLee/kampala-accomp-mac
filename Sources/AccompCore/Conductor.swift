/// 연주 순서를 따라가며 다음 마디를 정한다. 리더의 이동·구간 반복·엔딩 요청을 마디 경계에서 반영한다.
/// 재생기는 마디가 시작되기 조금 전에 `next()`를 부른다. 그 뒤에 들어온 요청은 다음 경계에 반영된다.
public struct Conductor: Sendable {
    public enum Step: Equatable, Sendable {
        case bar(Int)                 // 마디 번호
        case partial(Int, from: Int)  // 시작 지점: 마디를 그 박(0부터)부터만 ("주가" 등). 1박(0)이어도 이것(재생기가 앞 쉼표를 건너뜀)
        case ending                   // 으뜸화음으로 마무리
        /// 마디 번호(엔딩이면 nil)
        var bar: Int? {
            switch self { case .bar(let n), .partial(let n, _): n; case .ending: nil }
        }
    }

    public struct Jump: Equatable, Sendable {
        public var index: Int          // 연주 순서(order) 안의 위치
        public var atPhraseEnd: Bool   // false: 현재 마디 끝에서, true: 현재 프레이즈 끝에서
        public var fromBeat: Int? = nil // 시작 지점이면 그 마디를 이 박(0부터)부터
    }

    public let song: Song
    public let order: [Int]
    /// 마지막으로 내준 마디의 연주 순서 위치. 시작 전 -1
    public private(set) var index = -1
    public private(set) var pending: Jump?
    public var loop = false
    public private(set) var endingRequested = false
    private var intro: [Int]
    private var finished = false

    public init(song: Song, intro: Bool = false) {
        self.song = song
        order = song.playOrder
        if intro, let r = song.introBars, r.count == 2 { self.intro = Array(r[0]...r[1]) } else { self.intro = [] }
    }

    /// 다음에 연주할 것. 곡이 끝났으면 nil
    public mutating func next() -> Step? {
        if finished { return nil }
        if endingRequested { finished = true; return .ending }
        if let p = pending, !intro.isEmpty || index < 0 || !p.atPhraseEnd || isPhraseEnd(order[index]) {
            intro = []
            pending = nil
            index = p.index
            return p.fromBeat.map { .partial(order[index], from: $0) } ?? .bar(order[index])
        }
        if !intro.isEmpty { return .bar(intro.removeFirst()) }
        if loop, index >= 0, isSectionEnd(order[index]) {
            index = sectionRunStart(index)
            return .bar(order[index])
        }
        index += 1
        if index >= order.count { finished = true; return nil }
        return .bar(order[index])
    }

    /// 마디로 이동 예약. 같은 마디가 순서에 여러 번 있으면 지금보다 뒤에 나오는 가장 가까운 것, 없으면 마지막 것.
    /// 이미 같은 곳으로 예약돼 있으면 취소한다.
    public mutating func request(bar: Int, atPhraseEnd: Bool, fromBeat: Int? = nil) {
        let hits = order.indices.filter { order[$0] == bar }
        guard let target = hits.first(where: { $0 > index }) ?? hits.last else { return }
        if pending?.index == target && pending?.fromBeat == fromBeat { pending = nil; return }
        pending = Jump(index: target, atPhraseEnd: atPhraseEnd, fromBeat: fromBeat)
    }

    /// 지금 마디(마지막으로 내준 마디)가 끝나면 이동·엔딩이 일어나는지 (드럼 필인용)
    public var willJumpAfterCurrent: Bool {
        if endingRequested { return true }
        guard let p = pending, index >= 0 else { return false }
        return !p.atPhraseEnd || isPhraseEnd(order[index])
    }

    /// 지금 마디가 끝나면 시작 지점으로 넘어가는지 (재생기가 지금 마디 끝 쉼표를 잘라 냄)
    public var willJumpToCueAfterCurrent: Bool { !endingRequested && pending?.fromBeat != nil && willJumpAfterCurrent }

    public mutating func cancel() { pending = nil }
    public mutating func requestEnding() { endingRequested = true; pending = nil }

    /// 예약된 이동 뒤에 이어질 구간 이름(예: 후렴으로 가면 "2절" 또는 "브리지"). 끝이면 "끝"
    public func after(_ jump: Jump) -> String {
        var i = jump.index
        let section = song.sectionName(ofBar: order[i])
        while i + 1 < order.count, order[i + 1] == order[i] + 1, song.sectionName(ofBar: order[i + 1]) == section { i += 1 }
        return i + 1 < order.count ? song.sectionName(ofBar: order[i + 1]) : "끝"
    }

    /// 연주 순서에서 지금 마디 뒤에 처음 나오는 다른 구간의 마디(없으면 nil). 페달 "다음 구간으로"
    public var nextSectionBar: Int? {
        guard index >= 0 else { return order.first }
        let now = song.sectionName(ofBar: order[index])
        return order[(index + 1)...].first { song.sectionName(ofBar: $0) != now }
    }

    // MARK: 구간·프레이즈

    func sectionRange(of bar: Int) -> ClosedRange<Int> {
        let starts = song.sections.map(\.start)
        let start = starts.last { $0 <= bar } ?? 1
        let end = (starts.first { $0 > bar } ?? song.bars.count + 1) - 1
        return start...end
    }

    func isSectionEnd(_ bar: Int) -> Bool { sectionRange(of: bar).upperBound == bar }

    /// 프레이즈 = 구간 안에서 4마디씩. 구간의 마지막 마디도 프레이즈 끝.
    func isPhraseEnd(_ bar: Int) -> Bool {
        let r = sectionRange(of: bar)
        return (bar - r.lowerBound + 1) % 4 == 0 || bar == r.upperBound
    }

    /// 연주 순서에서 지금 구간이 시작된 위치(구간 반복용)
    func sectionRunStart(_ i: Int) -> Int {
        var j = i
        let r = sectionRange(of: order[i])
        while j > 0, order[j - 1] == order[j] - 1, r.contains(order[j - 1]) { j -= 1 }
        return j
    }
}
