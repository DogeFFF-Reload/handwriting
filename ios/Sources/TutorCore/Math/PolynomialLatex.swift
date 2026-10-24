import Foundation

/// 一项 `coef · x^pow`。
public struct Monomial: Equatable, Hashable, Sendable {
    public var coef: Double
    public var pow: Int

    public init(coef: Double, pow: Int) {
        self.coef = coef
        self.pow = pow
    }
}

/// 只认 x 的多项式 LaTeX：`f(x)=2x^3+x^2-4x`、`\frac{1}{2}x^2`、`3x^2\cdot 2`。
///
/// 这不是 MathEngine（那是 P4 的），只服务于 P3 / P2 自己的几处需要：CheckGate 的替身分析器在 MathEngine 接入前数项数、
/// 说明模板从正确项反推原来那一项、假数据 Server 生成函数场景。认不出的式子一律返回 nil，不猜。
public enum PolynomialLatex {
    /// 等号右边；没有等号就是整串。
    public static func rightHandSide(_ latex: String) -> String {
        guard let eq = latex.lastIndex(of: "=") else { return latex }
        return String(latex[latex.index(after: eq)...])
    }

    /// 解析等号右边，按书写的样子逐项返回（不合并同类项）。
    public static func parse(_ latex: String) -> [Monomial]? {
        parseExpression(Array(normalize(rightHandSide(latex))))
    }

    /// 解析单独一项（可以带符号），如 `-3x`、`+5`、`\frac{x^3}{3}`。
    public static func parseMonomial(_ latex: String) -> Monomial? {
        guard let terms = parseExpression(Array(normalize(latex))), terms.count == 1 else { return nil }
        return terms[0]
    }

    /// 合并同类项，去掉系数为 0 的项，按次数从高到低。
    public static func combine(_ terms: [Monomial]) -> [Monomial] {
        var byPow: [Int: Double] = [:]
        for t in terms { byPow[t.pow, default: 0] += t.coef }
        return byPow.filter { abs($0.value) > 1e-12 }
            .map { Monomial(coef: $0.value, pow: $0.key) }
            .sorted { $0.pow > $1.pow }
    }

    public static func derivative(_ terms: [Monomial]) -> [Monomial] {
        combine(terms.compactMap { $0.pow == 0 ? nil : Monomial(coef: $0.coef * Double($0.pow), pow: $0.pow - 1) })
    }

    /// 单项转回 LaTeX。`leading` 为 false 时正数前面带 `+`。
    public static func format(_ m: Monomial, leading: Bool = true) -> String {
        let negative = m.coef < 0
        let magnitude = abs(m.coef)
        var body: String
        switch m.pow {
        case 0: body = formatNumber(magnitude)
        default:
            let x = m.pow == 1 ? "x" : "x^\(m.pow)"
            body = abs(magnitude - 1) < 1e-12 ? x : formatNumber(magnitude) + x
        }
        if negative { body = "-" + body } else if !leading { body = "+" + body }
        return body
    }

    /// 多项式转回 LaTeX；空多项式写成 `0`。
    public static func format(_ terms: [Monomial]) -> String {
        guard !terms.isEmpty else { return "0" }
        return terms.enumerated().map { format($0.element, leading: $0.offset == 0) }.joined()
    }

    /// 整数不带小数点；能写成分母不超过 12 的分数就写 `\frac`。
    public static func formatNumber(_ value: Double) -> String {
        if abs(value - value.rounded()) < 1e-9 { return String(Int(value.rounded())) }
        for den in 2...12 {
            let num = value * Double(den)
            if abs(num - num.rounded()) < 1e-9 {
                let n = Int(num.rounded())
                return n < 0 ? "-\\frac{\(-n)}{\(den)}" : "\\frac{\(n)}{\(den)}"
            }
        }
        return String(format: "%g", value)
    }

    // MARK: 解析

    static func normalize(_ s: String) -> String {
        var t = s
        for (from, to) in [("\\left", ""), ("\\right", ""), ("\\cdot", "*"), ("\\times", "*"),
                           ("\\,", ""), ("\\;", ""), ("\\:", ""), ("\\!", ""), ("\\dfrac", "\\frac"),
                           ("\u{2212}", "-"), ("\u{FF0D}", "-"), ("\u{00D7}", "*"), ("\u{00B7}", "*")] {
            t = t.replacingOccurrences(of: from, with: to)
        }
        return t.filter { !$0.isWhitespace }
    }

    private static func parseExpression(_ chars: [Character]) -> [Monomial]? {
        var i = 0
        var terms: [Monomial] = []
        while i < chars.count {
            var sign = 1.0
            if chars[i] == "+" || chars[i] == "-" {
                if chars[i] == "-" { sign = -1 }
                i += 1
            } else if !terms.isEmpty {
                return nil
            }
            guard let term = parseProduct(chars, &i) else { return nil }
            terms.append(Monomial(coef: sign * term.coef, pow: term.pow))
        }
        return terms.isEmpty ? nil : terms
    }

    /// 因子连乘：数字、`\frac{..}{..}`、`x^n`，中间可以有 `*`。
    private static func parseProduct(_ chars: [Character], _ i: inout Int) -> Monomial? {
        var coef = 1.0
        var pow = 0
        var sawFactor = false
        var expectFactor = false
        while i < chars.count {
            let c = chars[i]
            if c.isNumber || c == "." {
                var j = i
                while j < chars.count, chars[j].isNumber || chars[j] == "." { j += 1 }
                guard let n = Double(String(chars[i..<j])) else { return nil }
                coef *= n
                i = j
            } else if c == "x" {
                i += 1
                var p = 1
                if i < chars.count, chars[i] == "^" {
                    i += 1
                    guard let e = parseExponent(chars, &i) else { return nil }
                    p = e
                }
                pow += p
            } else if hasPrefix(chars, i, "\\frac{") {
                i += 5
                guard let num = parseGroup(chars, &i), let den = parseGroup(chars, &i),
                      let n = parseExpression(num), n.count == 1,
                      let d = parseExpression(den), d.count == 1, d[0].pow == 0, d[0].coef != 0
                else { return nil }
                coef *= n[0].coef / d[0].coef
                pow += n[0].pow
            } else if c == "{" {
                guard let inner = parseGroup(chars, &i), let t = parseExpression(inner), t.count == 1 else { return nil }
                coef *= t[0].coef
                pow += t[0].pow
            } else if c == "*" {
                guard sawFactor else { return nil }
                i += 1
                expectFactor = true
                continue
            } else {
                break
            }
            sawFactor = true
            expectFactor = false
        }
        return sawFactor && !expectFactor ? Monomial(coef: coef, pow: pow) : nil
    }

    private static func parseExponent(_ chars: [Character], _ i: inout Int) -> Int? {
        if i < chars.count, chars[i] == "{" {
            guard let inner = parseGroup(chars, &i) else { return nil }
            return Int(String(inner))
        }
        guard i < chars.count, let d = chars[i].wholeNumberValue else { return nil }
        i += 1
        return d
    }

    /// `{...}`，返回括号内的字符，`i` 移到右括号之后。
    private static func parseGroup(_ chars: [Character], _ i: inout Int) -> [Character]? {
        guard i < chars.count, chars[i] == "{" else { return nil }
        var depth = 0
        var j = i
        while j < chars.count {
            if chars[j] == "{" { depth += 1 }
            if chars[j] == "}" {
                depth -= 1
                if depth == 0 {
                    let inner = Array(chars[(i + 1)..<j])
                    i = j + 1
                    return inner
                }
            }
            j += 1
        }
        return nil
    }

    private static func hasPrefix(_ chars: [Character], _ i: Int, _ prefix: String) -> Bool {
        let p = Array(prefix)
        guard i + p.count <= chars.count else { return false }
        return Array(chars[i..<(i + p.count)]) == p
    }
}
