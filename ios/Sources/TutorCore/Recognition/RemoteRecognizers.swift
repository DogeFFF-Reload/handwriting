import Foundation

/// Flash（经 Server）：上传整行笔画和整行截图，Server 调 Qwen Flash 视觉模型转 LaTeX。
public final class FlashRecognizer: InkRecognizer {
    private let client: TutorClient

    public init(client: TutorClient) {
        self.client = client
    }

    public var engineName: String { "flash" }
    public var needsImage: Bool { true }

    public func recognize(_ request: RecognitionRequest) async throws -> RecognitionResult {
        let started = Date()
        var result: RecognitionResult = try await client.post("/recognize", body: request.upload)
        if result.latencyMs == nil { result.latencyMs = Int(Date().timeIntervalSince(started) * 1000) }
        return result
    }
}

/// MyScript iink 的接缝。iink SDK 是 Objective-C 框架，要证书、要真机，所以不直接写进 TutorCore：
/// 实测选定 MyScript 后，P3 在 App 工程里实现这个协议（离屏识别整行笔画、导出 LaTeX），交给 `MyScriptRecognizer`。
/// 报告第 0–4 小时先用官方示例 App 实测，不先集成。
public protocol MyScriptBridge: AnyObject {
    /// 用该行现存的全部笔画重新识别，返回导出的 LaTeX。
    func recognizeLatex(strokes: [InkStroke]) async throws -> String
}

/// MyScript（设备上）：不联网，目标耗时低于 500 ms。
public final class MyScriptRecognizer: InkRecognizer {
    private let bridge: MyScriptBridge
    private let strokes: (String) -> [InkStroke]

    /// - Parameter strokes: 按行号取该行现存笔画，一般传 `{ model.strokes(in: $0) }`。
    public init(bridge: MyScriptBridge, strokes: @escaping (String) -> [InkStroke]) {
        self.bridge = bridge
        self.strokes = strokes
    }

    public var engineName: String { "myscript" }
    public var needsImage: Bool { false }

    public func recognize(_ request: RecognitionRequest) async throws -> RecognitionResult {
        let started = Date()
        let latex = try await bridge.recognizeLatex(strokes: strokes(request.upload.lineID))
        return RecognitionResult(lineID: request.upload.lineID, revision: request.upload.revision, latex: latex,
                                 engine: engineName, latencyMs: Int(Date().timeIntervalSince(started) * 1000))
    }
}
