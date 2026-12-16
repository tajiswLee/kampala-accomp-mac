// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Accomp",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "AccompCore", targets: ["AccompCore"])],
    targets: [
        // sfz 피아노 재생: sfizz(scripts/build_sfizz.sh로 만든 맥용 정적 라이브러리). 맥에서만 씀
        .binaryTarget(name: "CSfizz", path: "Vendor/sfizz.xcframework"),
        .target(name: "SfzEngine", dependencies: [.target(name: "CSfizz", condition: .when(platforms: [.macOS]))],
                linkerSettings: [.linkedLibrary("c++")]),
        .target(name: "AccompCore", dependencies: [.target(name: "SfzEngine", condition: .when(platforms: [.macOS]))], resources: [.copy("Resources")]),
        // shortcut: M2는 SwiftPM 실행 파일로 맥에서만 실행, M5에서 아이패드용 Xcode 앱 프로젝트로 감쌈
        .executableTarget(name: "AccompMac", dependencies: ["AccompCore"]),
        .testTarget(name: "AccompCoreTests", dependencies: ["AccompCore", .target(name: "SfzEngine", condition: .when(platforms: [.macOS]))]),
    ]
)
