import AccompCore
import SwiftUI

/// 반주 세기 3단계의 뜻(버튼 도움말·설명 창 공통). 기준: Arranger.notes·Arranger.drums
extension Dynamics {
    var shortName: String { name.components(separatedBy: " · ").first ?? name }

    /// 한 줄 설명(버튼에 마우스를 올리면 보임)
    var explanation: String {
        switch self {
        case .soft: "소프트: 건반은 화음을 길게 한 번, 베이스·드럼은 쉼, 패드는 조금 크게. 누르는 세기 −14"
        case .normal: "보통(기준): 건반 오른손 2박마다·왼손 8분음 펼침, 베이스 근음, 드럼 하이햇·킥·사이드 스틱"
        case .full: "풀: 건반 오른손 매 박, 베이스가 마디 끝에서 옥타브 위로 밀어 줌, 드럼 라이드·킥·스네어. 누르는 세기 +14"
        }
    }

    /// 버튼 도움말에 붙일 세 단계 전체 설명
    static var allExplained: String {
        "반주 세기는 볼륨이 아니라 반주 방식입니다(다음 마디부터 적용).\n" + allCases.map(\.explanation).joined(separator: "\n")
    }
}

/// 도움말 메뉴 › 반주 세기 설명
struct DynamicsHelpView: View {
    private let rows: [(String, String, String, String)] = [
        ("건반 오른손", "화음을 길게 한 번", "2박마다", "매 박"),
        ("건반 왼손", "근음 한 번", "8분음 펼침", "8분음 펼침"),
        ("베이스", "쉼", "근음", "근음 + 마디 끝 옥타브 밀어 줌"),
        ("드럼", "쉼", "하이햇·킥·사이드 스틱", "라이드·킥·스네어"),
        ("패드", "조금 크게", "기본", "기본"),
        ("누르는 세기", "−14", "기준(0)", "+14"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("반주 세기: 소프트 · 보통 · 풀").font(.title2.bold())
            Text("볼륨(소리 크기)이 아니라 반주를 어떻게 치는지 정하는 3단계입니다. 가운데 「보통」이 기준이고, 바꾸면 다음 마디부터 적용됩니다.")
                .fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                GridRow {
                    Text("")
                    ForEach(Dynamics.allCases, id: \.self) { Text($0 == .normal ? "보통 (기준)" : $0.shortName).font(.headline) }
                }
                Divider()
                ForEach(rows, id: \.0) { r in
                    GridRow {
                        Text(r.0).foregroundStyle(.secondary)
                        Text(r.1)
                        Text(r.2)
                        Text(r.3)
                    }
                }
            }
            Text("「누르는 세기」는 건반·베이스·드럼을 누르는 힘(MIDI 세기 0~127)의 차이입니다. 패드에는 적용되지 않습니다.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Text("바꾸는 법: 툴바의 ∨ ∧ 버튼, 키보드 ↓ ↑, 오른쪽 패널의 「반주법」").font(.callout)
        }
        .padding(24)
        .frame(width: 640)
    }
}
