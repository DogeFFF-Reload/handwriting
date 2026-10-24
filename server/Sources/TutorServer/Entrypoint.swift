#if canImport(Vapor)
import Vapor
import ServerCore

@main
enum Entrypoint {
    static func main() async throws {
        var env = try Environment.detect()
        try LoggingSystem.bootstrap(from: &env)
        let app = try await Application.make(env)
        do {
            try configure(app)
            try await app.execute()
        } catch {
            app.logger.report(error: error)
            try? await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }
}

func configure(_ app: Application) throws {
    let config = ServerConfig.fromEnvironment()
    // iPad 连同一个热点，监听所有网卡。
    app.http.server.configuration.hostname = "0.0.0.0"
    app.http.server.configuration.port = config.port
    // 整行截图是 base64，放宽请求体上限。
    app.routes.defaultMaxBodySize = "20mb"

    let llm: CompletionClient? = config.apiKey.map {
        DashScopeHTTPClient(client: app.http.client.shared, baseURL: config.baseURL, apiKey: $0,
                            timeout: config.requestTimeout)
    }
    let backend = TutorBackend(config: config, llm: llm)
    registerRoutes(app, backend: backend)

    app.logger.notice("""
    TutorServer :\(config.port)  replay=\(config.replayMode.rawValue)  feedback=\(config.feedbackMode.rawValue)  \
    model=\(config.hasModel ? "\(config.flashModel) / \(config.maxModel)" : "未配置（只走假数据和回放）")
    """)
}
#else
// Vapor 不支持 Windows：这里只编译 ServerCore 和它的单测。在 Mac（或 Linux）上 `swift run TutorServer`。
@main
enum Entrypoint {
    static func main() {
        print("TutorServer 需要在 macOS 或 Linux 上运行。")
    }
}
#endif
