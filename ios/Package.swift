// swift-tools-version:5.9
import PackageDescription

// P2 / P3 的模块，交给 P1 的 App 工程以本地包方式引用（Xcode › Add Package Dependencies › Add Local…）。
// TutorCore 只依赖 Foundation，可以在 Mac、Linux、Windows 上跑单测；TutorUI / TutorPencilKit 只在 iOS、macOS 上有内容。
let package = Package(
    name: "HandwritingKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "TutorCore", targets: ["TutorCore"]),
        .library(name: "TutorUI", targets: ["TutorUI"]),
        .library(name: "TutorPencilKit", targets: ["TutorPencilKit"]),
    ],
    dependencies: [
        .package(url: "https://github.com/mgriebling/SwiftMath.git", from: "1.0.0"),
    ],
    targets: [
        .target(name: "TutorCore"),
        .target(
            name: "TutorUI",
            dependencies: [
                "TutorCore",
                .product(name: "SwiftMath", package: "SwiftMath", condition: .when(platforms: [.iOS, .macOS])),
            ]
        ),
        .target(name: "TutorPencilKit", dependencies: ["TutorCore"]),
        .testTarget(name: "TutorCoreTests", dependencies: ["TutorCore"]),
    ]
)
