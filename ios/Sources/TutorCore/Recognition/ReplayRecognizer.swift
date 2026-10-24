import Foundation

/// 录好的识别结果（replay/golden.replay.json）。按行号取行，按「擦过几轮」取轮次，按笔画数取这一轮里的哪一步。
public struct ReplayScript: Codable, Equatable, Sendable {
    public struct Step: Codable, Equatable, Sendable {
        public var minStrokes: Int
        public var latex: String

        public init(minStrokes: Int, latex: String) {
            self.minStrokes = minStrokes
            self.latex = latex
        }

        enum CodingKeys: String, CodingKey {
            case minStrokes = "min_strokes"
            case latex
        }
    }

    public struct Pass: Codable, Equatable, Sendable {
        public var erasePasses: Int
        public var steps: [Step]

        public init(erasePasses: Int, steps: [Step]) {
            self.erasePasses = erasePasses
            self.steps = steps
        }

        enum CodingKeys: String, CodingKey {
            case erasePasses = "erase_passes"
            case steps
        }
    }

    public var lines: [String: [Pass]]

    public init(lines: [String: [Pass]]) {
        self.lines = lines
    }

    public static func load(from url: URL) throws -> ReplayScript {
        try JSONDecoder().decode(ReplayScript.self, from: Data(contentsOf: url))
    }

    /// 该行在这个状态下应回放的 LaTeX；笔画还不够第一步时返回空串（按「不能解析」处理）。行不在脚本里时返回 nil。
    public func latex(lineID: String, erasePasses: Int, strokeCount: Int) -> String? {
        guard let passes = lines[lineID], !passes.isEmpty else { return nil }
        let pass = passes.filter { $0.erasePasses <= erasePasses }.max { $0.erasePasses < $1.erasePasses } ?? passes[0]
        let step = pass.steps.filter { $0.minStrokes <= strokeCount }.max { $0.minStrokes < $1.minStrokes }
        return step?.latex ?? ""
    }

    /// 录制模式：把一次真实识别结果记进脚本。同一行、同一轮、同一笔画数只留最后一次。
    public mutating func record(lineID: String, erasePasses: Int, strokeCount: Int, latex: String) {
        var passes = lines[lineID] ?? []
        if let p = passes.firstIndex(where: { $0.erasePasses == erasePasses }) {
            passes[p].steps.removeAll { $0.minStrokes == strokeCount }
            passes[p].steps.append(Step(minStrokes: strokeCount, latex: latex))
            passes[p].steps.sort { $0.minStrokes < $1.minStrokes }
        } else {
            passes.append(Pass(erasePasses: erasePasses, steps: [Step(minStrokes: strokeCount, latex: latex)]))
            passes.sort { $0.erasePasses < $1.erasePasses }
        }
        lines[lineID] = passes
    }
}

/// 回放识别器：不联网、结果确定。两边引擎都不达标时演示走它，同时把黄金行的写法练熟。
public final class ReplayRecognizer: InkRecognizer {
    public var script: ReplayScript
    /// 模拟识别耗时，方便在真机上看回显的节奏。
    public var simulatedLatency: Double

    public init(script: ReplayScript, simulatedLatency: Double = 0) {
        self.script = script
        self.simulatedLatency = simulatedLatency
    }

    public var engineName: String { "replay" }
    public var needsImage: Bool { false }

    public func recognize(_ request: RecognitionRequest) async throws -> RecognitionResult {
        if simulatedLatency > 0 {
            try await Task.sleep(nanoseconds: UInt64(simulatedLatency * 1_000_000_000))
        }
        guard let latex = script.latex(lineID: request.upload.lineID, erasePasses: request.line.erasePasses,
                                       strokeCount: request.upload.strokes.count) else {
            throw RecognizerError.noRecording(lineID: request.upload.lineID)
        }
        return RecognitionResult(lineID: request.upload.lineID, revision: request.upload.revision, latex: latex,
                                 engine: engineName, latencyMs: Int(simulatedLatency * 1000))
    }
}
