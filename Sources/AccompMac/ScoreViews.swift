import AccompCore
import AppKit
import SwiftUI

/// 구간별 마디 칸(악보 그림의 마디 위치가 없는 곡용). 누르면 이동 예약(정지 중이면 그 마디부터 재생).
struct BarGrid: View {
    let song: Song
    let player: Player

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(song.sections.enumerated()), id: \.offset) { i, section in
                    HStack(alignment: .top, spacing: 10) {
                        Text(section.name).frame(width: 70, alignment: .leading)
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(150), spacing: 6), count: 4), alignment: .leading, spacing: 6) {
                            ForEach(range(of: i), id: \.self) { bar in cell(bar) }
                        }
                    }
                }
            }
        }
    }

    private func range(of i: Int) -> [Int] {
        let start = song.sections[i].start
        let end = i + 1 < song.sections.count ? song.sections[i + 1].start - 1 : song.bars.count
        return Array(start...end)
    }

    private func cell(_ bar: Int) -> some View {
        let current = player.currentBar == bar
        let target = player.conductor?.pending.map { player.conductor!.order[$0.index] == bar } ?? false
        let chords = song.bars[bar - 1].split(separator: " ").filter { $0 != "." }.joined(separator: " ")
        return Button { player.tap(bar: bar) } label: {
            HStack {
                Text("\(bar)").font(.caption).foregroundStyle(.secondary).frame(width: 22, alignment: .leading)
                Text(chords).font(.body.weight(.medium)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(current ? Color.accentColor.opacity(0.35) : Color.secondary.opacity(0.08), in: .rect(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(target ? Color.orange : .clear, lineWidth: 3))
        }
        .buttonStyle(.plain)
    }
}

/// 악보 위 마디 칸 모양(12/12 사용자 요청: 테마 메뉴로 고름). 기능(누르기·길게 누르기·예약·시작 지점)은 모두 같음
enum BoxStyle: String, CaseIterable, Identifiable {
    case classic, thin, corner, strip, tile
    var id: String { rawValue }
    var name: String {
        switch self {
        case .classic: "기존 (진한 테두리)"
        case .thin: "얇은 선"
        case .corner: "모서리 표시"
        case .strip: "아래 띠"
        case .tile: "교대 바탕"
        }
    }
}

/// 칸 네 모서리의 꺾쇠
struct CornerBrackets: Shape {
    var length: CGFloat = 10
    func path(in r: CGRect) -> Path {
        var p = Path()
        let l = min(length, r.width / 2, r.height / 2)
        for (c, dx, dy) in [(CGPoint(x: r.minX, y: r.minY), 1.0, 1.0), (CGPoint(x: r.maxX, y: r.minY), -1.0, 1.0),
                            (CGPoint(x: r.minX, y: r.maxY), 1.0, -1.0), (CGPoint(x: r.maxX, y: r.maxY), -1.0, -1.0)] {
            p.move(to: CGPoint(x: c.x + dx * l, y: c.y))
            p.addLine(to: c)
            p.addLine(to: CGPoint(x: c.x, y: c.y + dy * l))
        }
        return p
    }
}

/// 원본 악보 위의 마디를 눌러 이동. 창 너비에 맞춰 키우고 휠로 위아래를 넘긴다.
struct ScoreView: View {
    let image: NSImage
    let boxes: [[Double]]
    let player: Player
    let opacity: Double
    /// 시작 지점이 있는 마디 → 이름 (곡 파일 cues)
    let cues: [Int: String]
    var style: BoxStyle = .thin
    @State private var hovered: Int?

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = w * image.size.height / max(1, image.size.width)
            ScrollView(.vertical) {  // 위아래 위치는 사용자가 휠로 정한 대로 둠(자동 이동 없음)
                    ZStack(alignment: .topLeading) {
                        Image(nsImage: image).resizable().frame(width: w, height: h).opacity(opacity)
                        ForEach(boxes.indices, id: \.self) { i in
                            cell(bar: i + 1, rect: CGRect(x: boxes[i][0] * w, y: boxes[i][1] * h,
                                                          width: (boxes[i][2] - boxes[i][0]) * w,
                                                          height: (boxes[i][3] - boxes[i][1]) * h))
                        }
                    }
                    .frame(width: w, height: h)
            }
        }
    }

    private static let blue = Color(red: 0.22, green: 0.54, blue: 0.87)
    private static let orange = Color(red: 0.94, green: 0.62, blue: 0.15)
    private static let gray = Color(red: 0.53, green: 0.53, blue: 0.50)

    /// 마디 칸. 왼쪽 위 칸 번호(앱이 인식한 순서 = 곡 파일 마디 번호, 악보에 인쇄된 번호와 다를 수 있음),
    /// 시작 지점(cues) 마디는 초록 ▶ 표시, 0.7초 이상 누르면 녹색으로 칠해지고 그 지점부터 시작.
    private func cell(bar: Int, rect: CGRect) -> some View {
        let state = CellState(current: player.currentBar == bar,
                              target: player.conductor?.pending.map { player.conductor!.order[$0.index] == bar } ?? false,
                              cueChosen: player.cueBar == bar, hovered: hovered == bar, odd: bar % 2 == 1)
        let cueName = cues[bar]
        let tap = TapGesture().onEnded { player.tap(bar: bar) }
        let hold = LongPressGesture(minimumDuration: 0.7).onEnded { _ in player.hold(bar: bar) }
        return decoration(state)
            .overlay(alignment: style == .strip ? .bottomLeading : .topLeading) { labels(bar: bar, cueName: cueName, state) }
            .contentShape(Rectangle())
            .onHover { hovered = $0 ? bar : (hovered == bar ? nil : hovered) }
            .gesture(cueName != nil ? AnyGesture(hold.exclusively(before: tap).map { _ in () }) : AnyGesture(tap.map { _ in () }))
            .animation(.easeOut(duration: 0.15), value: state)
            .frame(width: rect.width, height: rect.height)
            .id(bar)  // padding 안쪽에 둬야 스크롤 위치가 칸 자리를 가리킴(offset은 배치 위치를 안 바꿈)
            .padding(.leading, rect.minX)
            .padding(.top, rect.minY)
    }

    private struct CellState: Equatable { var current, target, cueChosen, hovered, odd: Bool }

    /// 칸 바탕 칠(모양 공통): 길게 눌러 고름 초록 > 예약 주황 > 지금 파랑
    private func tint(_ s: CellState, current: Double, target: Double) -> Color {
        s.cueChosen ? .green.opacity(0.3) : s.target ? Self.orange.opacity(target) : s.current ? Self.blue.opacity(current) : .clear
    }

    @ViewBuilder private func decoration(_ s: CellState) -> some View {
        switch style {
        case .classic: // 예전 모양: 파란 테두리(2), 예약 붉은 테두리(6), 지금 마디 옅게
            Rectangle()
                .fill(s.cueChosen ? .green.opacity(0.35) : s.current ? Color.accentColor.opacity(0.22) : .clear)
                .overlay(Rectangle().strokeBorder(s.target ? Color.red : Color.blue.opacity(0.7), lineWidth: s.target ? 6 : 2))
        case .thin: // 옅은 1px 둥근 테두리
            let shape = RoundedRectangle(cornerRadius: 6)
            shape.fill(tint(s, current: 0.12, target: 0.10))
                .overlay(shape.strokeBorder(s.target ? Self.orange : s.current ? Self.blue : Self.blue.opacity(s.hovered ? 0.65 : 0.38),
                                            lineWidth: s.target ? 2.5 : s.current ? 1.5 : 1))
                .padding(2)
        case .corner: // 네 모서리 꺾쇠만
            Rectangle().fill(tint(s, current: 0.10, target: 0.10))
                .overlay(CornerBrackets().stroke(s.target ? Self.orange : s.current ? Self.blue : Self.gray.opacity(s.hovered ? 0.8 : 0.45),
                                                 style: StrokeStyle(lineWidth: s.target || s.current ? 2.5 : 1.5, lineCap: .round)))
                .padding(2)
        case .strip: // 칸 아래 얇은 띠(진행 막대처럼)
            Rectangle().fill(s.cueChosen ? .green.opacity(0.25) : s.hovered ? Self.blue.opacity(0.05) : .clear)
                .overlay(alignment: .bottom) {
                    Capsule().fill(s.target ? Self.orange : s.current ? Self.blue : Self.gray.opacity(s.hovered ? 0.55 : 0.25))
                        .frame(height: s.target || s.current ? 7 : 5)
                        .padding(.horizontal, 4)
                }
        case .tile: // 테두리 없이 칸마다 옅은 바탕을 번갈아
            let shape = RoundedRectangle(cornerRadius: 4)
            let base = s.odd ? Self.blue.opacity(s.hovered ? 0.14 : 0.08) : Self.gray.opacity(s.hovered ? 0.13 : 0.06)
            shape.fill(s.cueChosen || s.target || s.current ? tint(s, current: 0.16, target: 0.18) : base)
                .overlay(shape.strokeBorder(s.target ? Self.orange : .clear, lineWidth: 2))
                .padding(2)
        }
    }

    @ViewBuilder private func labels(bar: Int, cueName: String?, _ s: CellState) -> some View {
        if style == .classic {
            HStack(spacing: 3) {
                Text("\(bar)").font(.caption2.bold()).monospacedDigit().foregroundStyle(.white)
                    .padding(.horizontal, 4).background(Color.blue.opacity(0.75), in: .rect(cornerRadius: 3))
                if let cueName {
                    Text("▶ \(cueName)").font(.caption2.bold()).foregroundStyle(.white)
                        .padding(.horizontal, 4).background(.green, in: .rect(cornerRadius: 3))
                }
            }
            .padding(3)
        } else {
            HStack(spacing: 4) {
                Text("\(bar)").font(.caption2.weight(.medium)).monospacedDigit()
                    .foregroundStyle(s.current ? Color(red: 0.09, green: 0.37, blue: 0.65) : Self.gray)
                if let cueName {
                    Text("▶ \(cueName)").font(.caption2.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Color(red: 0.11, green: 0.62, blue: 0.46), in: .capsule)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, style == .strip ? 9 : 4)
        }
    }
}
