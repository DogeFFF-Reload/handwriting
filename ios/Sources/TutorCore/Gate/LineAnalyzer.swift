import Foundation

/// CheckGate 判断条件 a 需要的三样东西。
public struct LineAnalysis: Equatable, Sendable {
    /// 识别结果能解析成合法的式子。
    public var parseable: Bool
    /// 学生已经写出的项数。
    public var termCount: Int
    /// 按题目算出的预期项数；不知道时为 nil，此时只能双击批改。
    public var expectedTermCount: Int?

    public init(parseable: Bool, termCount: Int, expectedTermCount: Int?) {
        self.parseable = parseable
        self.termCount = termCount
        self.expectedTermCount = expectedTermCount
    }

    public static let unparseable = LineAnalysis(parseable: false, termCount: 0, expectedTermCount: nil)
}

/// 「能解析」「项数」「预期项数」由 App 内的 MathEngine（P4）给出。P4 交付前用 `PolynomialLineAnalyzer` 顶上。
public protocol LineAnalyzer {
    func analyze(latex: String, mode: InkMode, context: UploadContext) -> LineAnalysis
}

/// MathEngine 接入前的替身：只认 x 的多项式，够跑第一、二幕和单测。
public struct PolynomialLineAnalyzer: LineAnalyzer {
    public init() {}

    public func analyze(latex: String, mode: InkMode, context: UploadContext) -> LineAnalysis {
        switch mode {
        case .derivative:
            let expected = context.functionLatex
                .flatMap(PolynomialLatex.parse)
                .map { PolynomialLatex.derivative($0).count }
            guard let terms = PolynomialLatex.parse(latex) else {
                return LineAnalysis(parseable: false, termCount: 0, expectedTermCount: expected)
            }
            return LineAnalysis(parseable: true, termCount: terms.count, expectedTermCount: expected)
        case .function:
            guard let terms = PolynomialLatex.parse(latex) else { return .unparseable }
            return LineAnalysis(parseable: true, termCount: terms.count, expectedTermCount: nil)
        case .geometry, .matrix, .integral:
            let empty = latex.trimmingCharacters(in: .whitespaces).isEmpty
            return LineAnalysis(parseable: !empty, termCount: 0, expectedTermCount: nil)
        }
    }
}
