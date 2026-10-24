import Foundation

/// 按错误码套模板生成一句说明。不调模型，没有延迟；Max 的润色到了再替换（见 `ExplanationPolisher`）。
///
/// 错误码与 P4 的 MathEngine 对齐，全部取值和样例在 contracts/error_codes.json，单测逐条核对样例文字。
/// 批注只带 wrong_latex / expected_latex，原函数里对应的那一项由正确项反推（导数 c·x^k 来自 c/(k+1)·x^(k+1)）。
public enum ExplanationTemplates {
    /// 第一处错误的说明；批改通过或没有错误时返回 nil。socratic 模式的反问由 Max 生成，这里不出。
    public static func explanation(for annotation: Annotation) -> String? {
        guard !annotation.ok, annotation.feedbackMode == .direct, let first = annotation.errors.first else { return nil }
        return explanation(for: first)
    }

    public static func explanation(for error: AnnotationError) -> String {
        let wrong = error.wrongLatex ?? ""
        let expected = error.expectedLatex ?? ""
        let expectedTerm = PolynomialLatex.parseMonomial(expected)
        let source = expectedTerm.flatMap(sourceTerm(ofDerivative:))

        switch error.kind {
        case .wrongTerm:
            if let e = expectedTerm, e.coef == 0 { return "常数求导得 0，这一项应该去掉。" }
            if let s = source {
                return "\(powerRule(s.pow))，所以 \(text(s)) 求导后是 \(LatexText.plain(expected))。"
            }
        case .wrongCoefficient:
            if let s = source {
                return "\(powerRule(s.pow))，系数要乘上原来的次数 \(s.pow)，所以 \(text(s)) 求导后是 \(LatexText.plain(expected))。"
            }
        case .wrongPower:
            if let s = source {
                return "求导后 x 的次数要减 1，所以 \(text(s)) 求导后是 \(LatexText.plain(expected))。"
            }
        case .wrongSign:
            if !expected.isEmpty { return "符号要跟着原来的项走，这一项应为 \(LatexText.plain(expected))。" }
        case .missingTerm:
            if let s = source { return "还少一项：\(text(s)) 求导后是 \(LatexText.plain(expected))。" }
            if !expected.isEmpty { return "还少一项：\(LatexText.plain(expected))。" }
        case .extraTerm:
            if let w = PolynomialLatex.parseMonomial(wrong), w.pow == 0 {
                return "常数求导得 0，所以 \(LatexText.plain(wrong)) 这一项应该去掉。"
            }
            if !wrong.isEmpty { return "\(LatexText.plain(wrong)) 这一项是多出来的，应该去掉。" }
        case .wrongEntry:
            if !expected.isEmpty { return "这个位置是对应行乘对应列再相加，应为 \(LatexText.plain(expected))。" }
        case .missingConstant:
            return "不定积分最后要加上常数 C。"
        case .wrongAntiderivative:
            if let w = PolynomialLatex.parseMonomial(wrong), !expected.isEmpty {
                let d = PolynomialLatex.format(PolynomialLatex.derivative([w]))
                return "把 \(LatexText.plain(wrong)) 求导得 \(LatexText.plain(d))，回不到被积函数，应为 \(LatexText.plain(expected))。"
            }
            if !expected.isEmpty { return "\(LatexText.plain(wrong)) 求导回不到被积函数，应为 \(LatexText.plain(expected))。" }
        default:
            break
        }
        return expected.isEmpty ? "这一项再检查一下。" : "这一项应为 \(LatexText.plain(expected))。"
    }

    /// 导数里的一项 c·x^k 对应原函数里的 c/(k+1)·x^(k+1)。
    static func sourceTerm(ofDerivative term: Monomial) -> Monomial? {
        guard term.coef != 0, term.pow >= 0 else { return nil }
        let pow = term.pow + 1
        return Monomial(coef: term.coef / Double(pow), pow: pow)
    }

    /// 「x 求导得 1」「x² 求导得 2x」「x³ 求导得 3x²」
    static func powerRule(_ n: Int) -> String {
        switch n {
        case 1: return "x 求导得 1"
        case 2: return "x² 求导得 2x"
        default:
            let from = LatexText.plain("x^{\(n)}")
            let to = LatexText.plain(n - 1 == 1 ? "\(n)x" : "\(n)x^{\(n - 1)}")
            return "\(from) 求导得 \(to)"
        }
    }

    private static func text(_ m: Monomial) -> String {
        LatexText.plain(PolynomialLatex.format(m))
    }
}
