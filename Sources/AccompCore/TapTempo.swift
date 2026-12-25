/// 탭 템포: 박에 맞춰 두드린 시각으로 템포를 셈. 2초 넘게 쉬면 새로 셈
public struct TapTempo: Sendable {
    private var taps: [Double] = []

    public init() {}

    /// 두드린 시각(초)을 넣음. 세 번째부터 템포(BPM)를 돌려줌. 최근 8번의 간격 가운데값이라 한 번 어긋나도 크게 안 튐
    public mutating func tap(at time: Double) -> Double? {
        if let last = taps.last, time - last > 2 || time <= last { taps = [] }
        taps.append(time)
        if taps.count > 9 { taps.removeFirst() }
        guard taps.count >= 3 else { return nil }
        let gaps = zip(taps.dropFirst(), taps).map { $0 - $1 }.sorted()
        let mid = gaps.count / 2
        return 60 / (gaps.count % 2 == 1 ? gaps[mid] : (gaps[mid - 1] + gaps[mid]) / 2)
    }
}
