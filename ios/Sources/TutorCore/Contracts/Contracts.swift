import Foundation

// contracts/ 目录里三份 JSON（上传、识别结果、批注）的 Swift 类型。
// 字段名一律用显式 CodingKeys，不依赖编解码器的 snake_case 策略，App 和 Server 怎么配 JSONEncoder 都不会错。

/// 界面顶部的模式按钮。几何和矩阵整块区域算一行，不按 y 分行。
public enum InkMode: String, Codable, CaseIterable, Sendable {
    case function
    case derivative
    case geometry
    case matrix
    case integral

    /// 整块区域算一行（报告「按 y 带状分行」第 5 条）。
    public var isBlock: Bool { self == .geometry || self == .matrix }
}

/// 上传里的 `trigger`。
public enum CheckTrigger: String, Codable, Sendable {
    /// 抬笔停顿 700 ms，只识别和回显。
    case pause
    /// 条件 a：能解析 + 项数达到预期 + 1.5 s 无新笔画。
    case autoCheck = "auto_check"
    /// 条件 b：Pencil 双击。
    case doubleTap = "double_tap"
}

/// 批注里的 `feedback_mode`。第一版只用 `direct`。
public enum FeedbackMode: String, Codable, Sendable {
    case direct
    case socratic
}

public struct UploadRegion: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var w: Double
    public var h: Double
    /// 截图相对画布坐标的倍数；后端用它把图片像素换算回 pt。
    public var scale: Double

    public init(x: Double, y: Double, w: Double, h: Double, scale: Double) {
        self.x = x
        self.y = y
        self.w = w
        self.h = h
        self.scale = scale
    }

    public init(rect: InkRect, scale: Double) {
        self.init(x: rect.minX, y: rect.minY, w: rect.width, h: rect.height, scale: scale)
    }

    public var rect: InkRect { InkRect(x: x, y: y, width: w, height: h) }
}

public struct StrokePayload: Codable, Equatable, Sendable {
    public var id: String
    /// 每项是 `[x, y, 时间秒, 压感]`。
    public var points: [[Double]]

    public init(id: String, points: [[Double]]) {
        self.id = id
        self.points = points
    }
}

public struct UploadContext: Codable, Equatable, Sendable {
    /// 第二幕批改用：第一幕函数的右侧，如 `x^3-3x`。
    public var functionLatex: String?

    public init(functionLatex: String? = nil) {
        self.functionLatex = functionLatex
    }

    enum CodingKeys: String, CodingKey {
        case functionLatex = "function_latex"
    }
}

/// 上传（`/recognize`、`/check`、`/function`、`/geometry` 共用）。`strokes` 是这一行现存的全部笔画，不是增量。
public struct UploadPayload: Codable, Equatable, Sendable {
    public var mode: InkMode
    public var lineID: String
    public var revision: Int
    public var trigger: CheckTrigger
    public var region: UploadRegion
    /// 整行截图 PNG 的 base64，只有走 Flash 时才附。
    public var image: String?
    /// 识别结果；发给 `/recognize` 时为空。
    public var latex: String?
    public var strokes: [StrokePayload]
    public var removedStrokeIDs: [String]
    public var context: UploadContext

    public init(mode: InkMode, lineID: String, revision: Int, trigger: CheckTrigger, region: UploadRegion,
                image: String? = nil, latex: String? = nil, strokes: [StrokePayload],
                removedStrokeIDs: [String], context: UploadContext = UploadContext()) {
        self.mode = mode
        self.lineID = lineID
        self.revision = revision
        self.trigger = trigger
        self.region = region
        self.image = image
        self.latex = latex
        self.strokes = strokes
        self.removedStrokeIDs = removedStrokeIDs
        self.context = context
    }

    enum CodingKeys: String, CodingKey {
        case mode
        case lineID = "line_id"
        case revision, trigger, region, image, latex, strokes
        case removedStrokeIDs = "removed_stroke_ids"
        case context
    }
}

/// 识别结果。客户端收到 `revision` 比该行当前版本小的结果就丢弃。
public struct RecognitionResult: Codable, Equatable, Sendable {
    public var lineID: String
    public var revision: Int
    /// 空串表示没认出来，按「不能解析」处理。
    public var latex: String
    /// `myscript`、`flash`、`replay`，只用于调试和实测记录。
    public var engine: String?
    public var latencyMs: Int?

    public init(lineID: String, revision: Int, latex: String, engine: String? = nil, latencyMs: Int? = nil) {
        self.lineID = lineID
        self.revision = revision
        self.latex = latex
        self.engine = engine
        self.latencyMs = latencyMs
    }

    enum CodingKeys: String, CodingKey {
        case lineID = "line_id"
        case revision, latex, engine
        case latencyMs = "latency_ms"
    }
}

/// `errors[].kind`。用开放的字符串类型，P4 加了新码时旧客户端也能解码。全部取值见 contracts/error_codes.json。
public struct ErrorKind: RawRepresentable, Codable, Hashable, Sendable, ExpressibleByStringLiteral {
    public var rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { self.rawValue = value }

    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static let wrongTerm: ErrorKind = "wrong_term"
    public static let wrongCoefficient: ErrorKind = "wrong_coefficient"
    public static let wrongPower: ErrorKind = "wrong_power"
    public static let wrongSign: ErrorKind = "wrong_sign"
    public static let missingTerm: ErrorKind = "missing_term"
    public static let extraTerm: ErrorKind = "extra_term"
    public static let wrongEntry: ErrorKind = "wrong_entry"
    public static let missingConstant: ErrorKind = "missing_constant"
    public static let wrongAntiderivative: ErrorKind = "wrong_antiderivative"

    public static let all: [ErrorKind] = [
        .wrongTerm, .wrongCoefficient, .wrongPower, .wrongSign, .missingTerm,
        .extraTerm, .wrongEntry, .missingConstant, .wrongAntiderivative,
    ]
}

public struct AnnotationError: Codable, Equatable, Sendable {
    public var kind: ErrorKind
    public var wrongLatex: String?
    /// 正确项，只在 direct 模式下下发。
    public var expectedLatex: String?
    /// `[x1, y1, x2, y2]`，画布坐标。MathEngine 只知道错的是哪一项、不知道它在纸上哪里时可以不填，由客户端用 `TermLocator` 补。
    public var bbox: [Double]?

    public init(kind: ErrorKind, wrongLatex: String? = nil, expectedLatex: String? = nil, bbox: [Double]? = nil) {
        self.kind = kind
        self.wrongLatex = wrongLatex
        self.expectedLatex = expectedLatex
        self.bbox = bbox
    }

    public var rect: InkRect? { bbox.flatMap(InkRect.init(bbox:)) }

    enum CodingKeys: String, CodingKey {
        case kind
        case wrongLatex = "wrong_latex"
        case expectedLatex = "expected_latex"
        case bbox
    }
}

/// 批注。
public struct Annotation: Codable, Equatable, Sendable {
    public var lineID: String
    public var revision: Int
    public var ok: Bool
    public var feedbackMode: FeedbackMode
    public var errors: [AnnotationError]
    /// 按错误码套模板生成的一句说明。
    public var explanation: String?
    /// direct 模式下是可选的 Max 润色说明流，socratic 模式下是反问流。
    public var hintURL: String?

    public init(lineID: String, revision: Int, ok: Bool, feedbackMode: FeedbackMode = .direct,
                errors: [AnnotationError] = [], explanation: String? = nil, hintURL: String? = nil) {
        self.lineID = lineID
        self.revision = revision
        self.ok = ok
        self.feedbackMode = feedbackMode
        self.errors = errors
        self.explanation = explanation
        self.hintURL = hintURL
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lineID = try c.decode(String.self, forKey: .lineID)
        revision = try c.decode(Int.self, forKey: .revision)
        ok = try c.decode(Bool.self, forKey: .ok)
        feedbackMode = try c.decodeIfPresent(FeedbackMode.self, forKey: .feedbackMode) ?? .direct
        errors = try c.decodeIfPresent([AnnotationError].self, forKey: .errors) ?? []
        explanation = try c.decodeIfPresent(String.self, forKey: .explanation)
        hintURL = try c.decodeIfPresent(String.self, forKey: .hintURL)
    }

    enum CodingKeys: String, CodingKey {
        case lineID = "line_id"
        case revision, ok
        case feedbackMode = "feedback_mode"
        case errors, explanation
        case hintURL = "hint_url"
    }
}
