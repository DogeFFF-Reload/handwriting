import Foundation

/// 把短的 LaTeX 片段转成可以直接放进一句中文说明里的纯文本：`-3x` → `−3x`，`x^2` → `x²`，`\frac{x^3}{3}` → `x³/3`。
/// 说明是普通文字（不走 SwiftMath），所以要转一下。只处理说明模板里会出现的那几种写法。
public enum LatexText {
    public static func plain(_ latex: String) -> String {
        var s = latex.filter { !$0.isWhitespace }
        for (from, to) in [("\\cdot", "·"), ("\\times", "×"), ("\\int", "∫"), ("\\pi", "π"),
                           ("\\,", ""), ("\\;", ""), ("\\!", ""), ("\\left", ""), ("\\right", ""),
                           ("\\dfrac", "\\frac"), ("*", "·")] {
            s = s.replacingOccurrences(of: from, with: to)
        }
        s = replaceFractions(s)
        s = replaceSuperscripts(s)
        s = s.replacingOccurrences(of: "{", with: "").replacingOccurrences(of: "}", with: "")
        return s.replacingOccurrences(of: "-", with: "\u{2212}")
    }

    private static let superscriptDigits: [Character: Character] = [
        "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹", "-": "⁻",
    ]

    /// `^2`、`^{12}`、`^{-1}` 转上标；其他上标内容保留成 `^(...)`。
    private static func replaceSuperscripts(_ s: String) -> String {
        let chars = Array(s)
        var out = ""
        var i = 0
        while i < chars.count {
            guard chars[i] == "^", i + 1 < chars.count else {
                out.append(chars[i])
                i += 1
                continue
            }
            var exponent: [Character]
            if chars[i + 1] == "{", let close = chars[(i + 1)...].firstIndex(of: "}") {
                exponent = Array(chars[(i + 2)..<close])
                i = close + 1
            } else {
                exponent = [chars[i + 1]]
                i += 2
            }
            let mapped = exponent.compactMap { superscriptDigits[$0] }
            if mapped.count == exponent.count {
                out.append(contentsOf: mapped)
            } else {
                out += "^(" + String(exponent) + ")"
            }
        }
        return out
    }

    /// `\frac{a}{b}` → `a/b`，分子分母不止一个符号时加括号。
    private static func replaceFractions(_ s: String) -> String {
        var result = s
        while let range = result.range(of: "\\frac{") {
            let chars = Array(result)
            let start = result.distance(from: result.startIndex, to: range.lowerBound)
            var i = start + 5
            guard let num = group(chars, &i), let den = group(chars, &i) else { break }
            let n = replaceFractions(String(num))
            let d = replaceFractions(String(den))
            let text = wrap(n) + "/" + wrap(d)
            result = String(chars[..<start]) + text + String(chars[i...])
        }
        return result
    }

    private static func wrap(_ s: String) -> String {
        let plainish = s.allSatisfy { $0.isLetter || $0.isNumber || $0 == "^" || $0 == "{" || $0 == "}" }
        return plainish ? s : "(" + s + ")"
    }

    private static func group(_ chars: [Character], _ i: inout Int) -> [Character]? {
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
}
