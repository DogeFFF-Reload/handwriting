import Foundation

/// 一次识别请求：整行现存笔画（不是新笔画所在的局部）。
public struct RecognitionRequest: Sendable {
    public var upload: UploadPayload
    /// 该行的状态（擦过几轮等），回放识别器要用。
    public var line: InkLine

    public init(upload: UploadPayload, line: InkLine) {
        self.upload = upload
        self.line = line
    }
}

public enum RecognizerError: Error, Equatable {
    case timeout
    case noRecording(lineID: String)
    case engineUnavailable(String)
}

/// 一个协议，三个实现：MyScript（设备上）、Flash（经 Server）、回放。实测（第 0–4 小时）后选定主路径。
public protocol InkRecognizer: AnyObject {
    var engineName: String { get }
    /// 是否需要整行截图。只有 Flash 需要，其余引擎不截图，省一次渲染。
    var needsImage: Bool { get }
    func recognize(_ request: RecognitionRequest) async throws -> RecognitionResult
}

/// 先走主引擎，超时或失败就走后备（通常是回放）。报告：演示时先真跑，超时 3 秒才切回放。
public final class FallbackRecognizer: InkRecognizer {
    public let primary: InkRecognizer
    public let fallback: InkRecognizer
    public var timeout: Double

    public init(primary: InkRecognizer, fallback: InkRecognizer, timeout: Double = 3) {
        self.primary = primary
        self.fallback = fallback
        self.timeout = timeout
    }

    public var engineName: String { "\(primary.engineName)+\(fallback.engineName)" }
    public var needsImage: Bool { primary.needsImage || fallback.needsImage }

    public func recognize(_ request: RecognitionRequest) async throws -> RecognitionResult {
        let primary = self.primary
        do {
            return try await withTimeout(timeout) { try await primary.recognize(request) }
        } catch {
            return try await fallback.recognize(request)
        }
    }
}

/// 在 `seconds` 内没做完就抛 `RecognizerError.timeout`，并取消原任务。
public func withTimeout<T: Sendable>(_ seconds: Double, _ operation: @escaping @Sendable () async throws -> T) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await operation() }
        group.addTask {
            try await Task.sleep(nanoseconds: UInt64(max(seconds, 0) * 1_000_000_000))
            throw RecognizerError.timeout
        }
        defer { group.cancelAll() }
        guard let first = try await group.next() else { throw RecognizerError.timeout }
        return first
    }
}
