import Foundation
import TutorCore

/// 回放文件：识别结果沿用 App 端的 `ReplayScript` 格式（lines），另外记批注和提示文字（按归一化后的 LaTeX 取）。
/// replay/golden.replay.json 可以同时给 App 的回放识别器和 Server 用。
public struct ServerReplayFile: Codable, Sendable {
    public var lines: [String: [ReplayScript.Pass]]
    public var checks: [String: Annotation]?
    public var hints: [String: String]?

    public init(lines: [String: [ReplayScript.Pass]] = [:], checks: [String: Annotation]? = nil,
                hints: [String: String]? = nil) {
        self.lines = lines
        self.checks = checks
        self.hints = hints
    }
}

public actor ReplayStore {
    public private(set) var mode: ReplayMode
    private let fileURL: URL?
    private var file: ServerReplayFile
    /// Server 看不到 InkModel，只能从 removed_stroke_ids 推出每行擦过几轮（连续带擦除的请求算一轮）。
    private var erasePasses: [String: Int] = [:]
    private var lastHadRemovals: [String: Bool] = [:]

    public init(mode: ReplayMode, fileURL: URL?) {
        self.mode = mode
        self.fileURL = fileURL
        if let fileURL, let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(ServerReplayFile.self, from: data) {
            file = decoded
        } else {
            file = ServerReplayFile()
        }
    }

    public func setMode(_ mode: ReplayMode) { self.mode = mode }

    /// 演示从头开始时调用（行号会从 L1 重新数）。
    public func resetSession() {
        erasePasses = [:]
        lastHadRemovals = [:]
    }

    /// 每个识别请求先过一遍，更新并返回该行擦过几轮。
    public func observe(_ upload: UploadPayload) -> Int {
        let hasRemovals = !upload.removedStrokeIDs.isEmpty
        if hasRemovals && !(lastHadRemovals[upload.lineID] ?? false) {
            erasePasses[upload.lineID, default: 0] += 1
        }
        lastHadRemovals[upload.lineID] = hasRemovals
        return erasePasses[upload.lineID] ?? 0
    }

    public func recognition(lineID: String, erasePasses: Int, strokeCount: Int) -> String? {
        ReplayScript(lines: file.lines).latex(lineID: lineID, erasePasses: erasePasses, strokeCount: strokeCount)
    }

    public func recordRecognition(lineID: String, erasePasses: Int, strokeCount: Int, latex: String) {
        var script = ReplayScript(lines: file.lines)
        script.record(lineID: lineID, erasePasses: erasePasses, strokeCount: strokeCount, latex: latex)
        file.lines = script.lines
        save()
    }

    public func annotation(forLatex latex: String) -> Annotation? {
        file.checks?[LatexNormalizer.normalize(latex)]
    }

    public func recordAnnotation(_ annotation: Annotation, latex: String) {
        file.checks = file.checks ?? [:]
        file.checks?[LatexNormalizer.normalize(latex)] = annotation
        save()
    }

    public func hint(forLatex latex: String) -> String? {
        file.hints?[LatexNormalizer.normalize(latex)]
    }

    public func recordHint(_ text: String, latex: String) {
        file.hints = file.hints ?? [:]
        file.hints?[LatexNormalizer.normalize(latex)] = text
        save()
    }

    private func save() {
        guard let fileURL else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        if let data = try? encoder.encode(file) { try? data.write(to: fileURL, options: .atomic) }
    }
}

/// /check 发出的一条提示任务，/hint/{id} 按它生成润色说明或反问。
public struct HintJob: Sendable, Equatable {
    public var id: String
    public var latex: String
    public var functionLatex: String?
    public var wrongLatex: String?
    public var expectedLatex: String?
    public var feedbackMode: FeedbackMode
    /// 模型没到或出错时逐字推送的文字。
    public var template: String
}

public actor HintStore {
    private var jobs: [String: HintJob] = [:]
    private var order: [String] = []
    private let capacity: Int

    public init(capacity: Int = 200) {
        self.capacity = capacity
    }

    /// 登记一条批注，返回 hint_url。批改通过时不需要提示，返回 nil。
    public func register(_ annotation: Annotation, upload: UploadPayload) -> String? {
        guard !annotation.ok, let first = annotation.errors.first else { return nil }
        let id = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8)).lowercased()
        let template = annotation.feedbackMode == .direct
            ? (annotation.explanation ?? ExplanationTemplates.explanation(for: first))
            : "这一项再想一想：求导的规则用对了吗？"
        jobs[id] = HintJob(id: id, latex: upload.latex ?? "", functionLatex: upload.context.functionLatex,
                           wrongLatex: first.wrongLatex, expectedLatex: first.expectedLatex,
                           feedbackMode: annotation.feedbackMode, template: template)
        order.append(id)
        if order.count > capacity { jobs[order.removeFirst()] = nil }
        return "/hint/\(id)"
    }

    public func job(_ id: String) -> HintJob? { jobs[id] }
}
