// swift-tools-version:5.9
import PackageDescription

// P3 的 Server（Vapor）：/recognize（Flash 后备）、/hint（direct 模式下的润色流）、回放开关，
// 以及 P4 接入前的 /check、/function、/geometry 假数据。
// 业务逻辑都在 ServerCore（只依赖 Foundation 和 TutorCore，能在任何平台跑单测）；TutorServer 只是 Vapor 路由。
let package = Package(
    name: "TutorServer",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(path: "../ios"),
        .package(url: "https://github.com/vapor/vapor.git", from: "4.100.0"),
        .package(url: "https://github.com/swift-server/async-http-client.git", from: "1.21.0"),
    ],
    targets: [
        .target(name: "ServerCore", dependencies: [.product(name: "TutorCore", package: "ios")]),
        .executableTarget(
            name: "TutorServer",
            dependencies: [
                "ServerCore",
                .product(name: "Vapor", package: "vapor", condition: .when(platforms: [.macOS, .linux])),
                .product(name: "AsyncHTTPClient", package: "async-http-client", condition: .when(platforms: [.macOS, .linux])),
            ]
        ),
        .testTarget(name: "ServerCoreTests", dependencies: ["ServerCore"]),
    ]
)
