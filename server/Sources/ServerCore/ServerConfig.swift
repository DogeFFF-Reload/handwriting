import Foundation
import TutorCore

/// 回放开关。
public enum ReplayMode: String, Codable, Sendable, CaseIterable {
    /// 只真跑。
    case off
    /// 先真跑，超时（默认 3 秒）或失败就切回放。演示时用这个。
    case auto
    /// 只走回放，不联网。断网彩排、会场网络不行时用。
    case always
    /// 真跑并把结果录进回放文件。彩排黄金路径时用。
    case record
}

/// 全部从环境变量读，笔记本上 `export` 一下就能改，不用重新编译。
public struct ServerConfig: Sendable {
    public var port: Int
    public var apiKey: String?
    /// 新加坡区域是唯一有免费额度的区域；中国大陆区域是 https://dashscope.aliyuncs.com/compatible-mode/v1
    public var baseURL: String
    /// Flash 的模型名以百炼控制台为准。
    public var flashModel: String
    public var maxModel: String
    public var replayMode: ReplayMode
    public var replayFile: String?
    public var feedbackMode: FeedbackMode
    /// auto 模式下真跑多久没结果就切回放。
    public var recognizeTimeout: Double
    /// 其余调用模型的超时。
    public var requestTimeout: Double
    /// /hint 在没有模型时逐字推送模板的间隔。
    public var charDelay: Double

    public init(port: Int = 8080, apiKey: String? = nil,
                baseURL: String = "https://dashscope-intl.aliyuncs.com/compatible-mode/v1",
                flashModel: String = "qwen3.8-flash", maxModel: String = "qwen3.8-max",
                replayMode: ReplayMode = .auto, replayFile: String? = nil, feedbackMode: FeedbackMode = .direct,
                recognizeTimeout: Double = 3, requestTimeout: Double = 20, charDelay: Double = 0.03) {
        self.port = port
        self.apiKey = apiKey
        self.baseURL = baseURL
        self.flashModel = flashModel
        self.maxModel = maxModel
        self.replayMode = replayMode
        self.replayFile = replayFile
        self.feedbackMode = feedbackMode
        self.recognizeTimeout = recognizeTimeout
        self.requestTimeout = requestTimeout
        self.charDelay = charDelay
    }

    public static func fromEnvironment(_ env: [String: String] = ProcessInfo.processInfo.environment) -> ServerConfig {
        var c = ServerConfig()
        if let v = env["PORT"].flatMap(Int.init) { c.port = v }
        if let v = env["DASHSCOPE_API_KEY"], !v.isEmpty { c.apiKey = v }
        if let v = env["DASHSCOPE_BASE_URL"], !v.isEmpty { c.baseURL = v }
        if let v = env["FLASH_MODEL"], !v.isEmpty { c.flashModel = v }
        if let v = env["MAX_MODEL"], !v.isEmpty { c.maxModel = v }
        if let v = env["REPLAY_MODE"].flatMap(ReplayMode.init(rawValue:)) { c.replayMode = v }
        if let v = env["REPLAY_FILE"], !v.isEmpty { c.replayFile = v }
        if let v = env["FEEDBACK_MODE"].flatMap(FeedbackMode.init(rawValue:)) { c.feedbackMode = v }
        if let v = env["RECOGNIZE_TIMEOUT"].flatMap(Double.init) { c.recognizeTimeout = v }
        if let v = env["REQUEST_TIMEOUT"].flatMap(Double.init) { c.requestTimeout = v }
        return c
    }

    public var hasModel: Bool { apiKey != nil }
}
