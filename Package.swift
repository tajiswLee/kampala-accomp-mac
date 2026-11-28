// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Accomp",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "AccompCore", targets: ["AccompCore"])],
    targets: [
        .target(name: "AccompCore", resources: [.copy("Resources")]),
        // shortcut: M2는 SwiftPM 실행 파일로 맥에서만 실행, M5에서 아이패드용 Xcode 앱 프로젝트로 감쌈
        .executableTarget(name: "AccompMac", dependencies: ["AccompCore"]),
        .testTarget(name: "AccompCoreTests", dependencies: ["AccompCore"]),
    ]
)
