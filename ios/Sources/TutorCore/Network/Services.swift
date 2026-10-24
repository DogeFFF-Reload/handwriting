import Foundation

/// 批改：推导行 → 批注。现在走 Server 的 `/check`；若待定建议 A2 通过，P4 在 App 内用 MathEngine 实现这个协议即可，调用方不用改。
public protocol LineChecker: AnyObject {
    func check(_ upload: UploadPayload) async throws -> Annotation
}

/// 函数行 → 函数场景，几何草图 → 几何场景。
public protocol SceneProvider: AnyObject {
    func functionScene(for upload: UploadPayload) async throws -> FunctionScene
    func geometryScene(for upload: UploadPayload) async throws -> GeometryScene
}

public final class ServerChecker: LineChecker {
    private let client: TutorClient

    public init(client: TutorClient) {
        self.client = client
    }

    public func check(_ upload: UploadPayload) async throws -> Annotation {
        try await client.post("/check", body: upload)
    }
}

public final class ServerSceneProvider: SceneProvider {
    private let client: TutorClient

    public init(client: TutorClient) {
        self.client = client
    }

    public func functionScene(for upload: UploadPayload) async throws -> FunctionScene {
        try await client.post("/function", body: upload)
    }

    public func geometryScene(for upload: UploadPayload) async throws -> GeometryScene {
        try await client.post("/geometry", body: upload)
    }
}

/// 不联网的函数场景：直接从识别出的多项式生成。Server 连不上时 P2 也能出图；几何没有离线实现。
public final class LocalSceneProvider: SceneProvider {
    public init() {}

    public func functionScene(for upload: UploadPayload) async throws -> FunctionScene {
        guard let latex = upload.latex,
              let scene = FunctionSceneBuilder.scene(latex: latex, lineID: upload.lineID, revision: upload.revision)
        else { throw RecognizerError.engineUnavailable("无法从 \(upload.latex ?? "") 生成函数场景") }
        return scene
    }

    public func geometryScene(for upload: UploadPayload) async throws -> GeometryScene {
        throw RecognizerError.engineUnavailable("几何场景需要 Server")
    }
}

/// direct 模式下可选的润色：先显示模板，Max 的结果在期限内完整到达就替换，没到就保留模板。
public final class ExplanationPolisher {
    private let client: TutorClient
    public var deadline: Double

    public init(client: TutorClient, deadline: Double = 3) {
        self.client = client
        self.deadline = deadline
    }

    /// 期限内拿到完整的润色文字就返回它，否则返回 nil。
    public func polish(hintURL: String) async -> String? {
        let client = self.client
        let text = try? await withTimeout(deadline) {
            var text = ""
            for try await chunk in client.streamText(hintURL) { text += chunk }
            return text
        }
        guard let text, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return text
    }
}
