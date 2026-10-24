import Foundation
import TutorCore

/// 调模型的最小接口。TutorServer 用 AsyncHTTPClient 实现；单测用假的。
public protocol CompletionClient: Sendable {
    /// 非流式：POST 请求体，返回响应体。
    func complete(body: Data) async throws -> Data
    /// 流式：POST 请求体，逐个返回 SSE 的 `data:` 内容（不含 `[DONE]`）。
    func stream(body: Data) -> AsyncThrowingStream<String, Error>
}

public enum BackendError: Error, Equatable {
    case notRecognizable(String)
    case noEngine
}

/// Server 的全部业务逻辑。Vapor 路由只负责解码请求、调这里、编码返回。
public final class TutorBackend: Sendable {
    public let config: ServerConfig
    public let replay: ReplayStore
    public let hints: HintStore
    private let llm: CompletionClient?
    private let checker: Checking
    private let scenes: SceneMaking

    public init(config: ServerConfig, llm: CompletionClient?, checker: Checking = FakeChecker(),
                scenes: SceneMaking = FakeScenes()) {
        self.config = config
        self.llm = llm
        self.checker = checker
        self.scenes = scenes
        self.replay = ReplayStore(mode: config.replayMode, fileURL: config.replayFile.map { URL(fileURLWithPath: $0) })
        self.hints = HintStore()
    }

    // MARK: /recognize

    /// Flash 后备识别。auto 模式先真跑，超时或失败切回放；没配模型时直接回放。
    public func recognize(_ upload: UploadPayload) async throws -> RecognitionResult {
        let passes = await replay.observe(upload)
        let mode = await replay.mode
        let strokeCount = upload.strokes.count

        func replayed() async -> RecognitionResult? {
            guard let latex = await replay.recognition(lineID: upload.lineID, erasePasses: passes,
                                                       strokeCount: strokeCount) else { return nil }
            return RecognitionResult(lineID: upload.lineID, revision: upload.revision, latex: latex,
                                     engine: "replay", latencyMs: 0)
        }

        guard mode != .always, let llm, let image = upload.image else {
            if let result = await replayed() { return result }
            // 没有模型也没有录音：原样带回客户端给的 latex（MyScript 已在设备上认过时就是它）。
            return RecognitionResult(lineID: upload.lineID, revision: upload.revision, latex: upload.latex ?? "",
                                     engine: "fake", latencyMs: 0)
        }

        let started = Date()
        let body = try DashScope.chatBody(model: config.flashModel,
                                          messages: DashScope.recognitionMessages(imageBase64: image, mode: upload.mode),
                                          stream: false, temperature: 0, maxTokens: 300)
        let timeout = mode == .auto ? config.recognizeTimeout : config.requestTimeout
        do {
            let data = try await withTimeout(timeout) { try await llm.complete(body: body) }
            let latex = DashScope.cleanLatex(try DashScope.completionText(from: data))
            if mode == .record {
                await replay.recordRecognition(lineID: upload.lineID, erasePasses: passes,
                                               strokeCount: strokeCount, latex: latex)
            }
            return RecognitionResult(lineID: upload.lineID, revision: upload.revision, latex: latex, engine: "flash",
                                     latencyMs: Int(Date().timeIntervalSince(started) * 1000))
        } catch {
            if mode == .auto, let result = await replayed() { return result }
            throw error
        }
    }

    // MARK: /check、/function、/geometry

    public func check(_ upload: UploadPayload) async -> Annotation {
        let mode = await replay.mode
        if mode == .always, let latex = upload.latex, var recorded = await replay.annotation(forLatex: latex) {
            recorded.lineID = upload.lineID
            recorded.revision = upload.revision
            return recorded
        }
        var annotation = checker.check(upload, feedbackMode: config.feedbackMode)
        annotation.hintURL = await hints.register(annotation, upload: upload)
        if mode == .record, let latex = upload.latex {
            await replay.recordAnnotation(annotation, latex: latex)
        }
        return annotation
    }

    public func functionScene(_ upload: UploadPayload) throws -> FunctionScene {
        guard let scene = scenes.functionScene(upload) else {
            throw BackendError.notRecognizable(upload.latex ?? "")
        }
        return scene
    }

    public func geometryScene(_ upload: UploadPayload) -> GeometryScene {
        scenes.geometryScene(upload)
    }

    // MARK: /hint/{id}

    /// direct 模式是 Max 的润色说明，socratic 模式是反问；没有模型、回放模式或出错时逐字推送模板。
    public func hintStream(id: String) -> AsyncThrowingStream<String, Error> {
        let config = self.config
        let llm = self.llm
        let replay = self.replay
        let hints = self.hints
        return AsyncThrowingStream { continuation in
            let task = Task {
                guard let job = await hints.job(id) else {
                    continuation.yield("这条提示已经过期了。")
                    continuation.finish()
                    return
                }
                let mode = await replay.mode
                if mode == .always || llm == nil {
                    let text = await replay.hint(forLatex: job.latex) ?? job.template
                    await Self.typeOut(text, delay: config.charDelay, into: continuation)
                    continuation.finish()
                    return
                }
                var full = ""
                do {
                    let messages = job.feedbackMode == .direct ? DashScope.polishMessages(job) : DashScope.socraticMessages(job)
                    let body = try DashScope.chatBody(model: config.maxModel, messages: messages, stream: true, maxTokens: 120)
                    for try await data in llm!.stream(body: body) {
                        guard let delta = DashScope.streamDelta(fromData: data) else { continue }
                        full += delta
                        continuation.yield(delta)
                    }
                    if mode == .record, !full.isEmpty { await replay.recordHint(full, latex: job.latex) }
                } catch {
                    if full.isEmpty { await Self.typeOut(job.template, delay: config.charDelay, into: continuation) }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    static func typeOut(_ text: String, delay: Double,
                        into continuation: AsyncThrowingStream<String, Error>.Continuation) async {
        for ch in text {
            if Task.isCancelled { return }
            continuation.yield(String(ch))
            if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
        }
    }
}
