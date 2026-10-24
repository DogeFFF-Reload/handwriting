import Foundation

/// MathEngine 只知道错的是哪一项（`-3x`），不知道它在纸上哪里。这里按「这一项在整行 LaTeX 里的横向位置」
/// 估一个区间，再吸附到落在区间内的实际笔画上，返回这些笔画的包围盒。
///
/// 只是兜底：引擎能给出符号到笔画的对应关系时（如 MyScript JIIX，待定建议 A4）应优先用引擎的结果。
/// 黄金路径的错项都在行尾，这个估法在行尾最准。
public enum TermLocator {
    /// - Parameters:
    ///   - term: 错项的 LaTeX，如 `-3x`；带符号时符号也算在内。
    ///   - latex: 整行识别结果，如 `f'(x)=3x^2-3x`。
    ///   - strokes: 该行现存笔画。
    /// - Returns: 画布坐标的包围盒，找不到这一项时返回 nil。
    public static func locate(term: String, in latex: String, strokes: [InkStroke], padding: Double = 4) -> InkRect? {
        guard !strokes.isEmpty, let span = fractionSpan(of: term, in: latex) else { return nil }
        let lineMinX = strokes.map(\.bounds.minX).min()!
        let lineMaxX = strokes.map(\.bounds.maxX).max()!
        let width = max(lineMaxX - lineMinX, 1)
        let from = lineMinX + span.lowerBound * width
        let to = lineMinX + span.upperBound * width

        var picked = strokes.filter { $0.bounds.midX >= from && $0.bounds.midX <= to }
        if picked.isEmpty {
            let center = (from + to) / 2
            if let nearest = strokes.min(by: { abs($0.bounds.midX - center) < abs($1.bounds.midX - center) }) {
                picked = [nearest]
            }
        }
        return InkRect.union(of: picked.map(\.bounds))?.insetBy(dx: -padding, dy: -padding)
    }

    /// 漏写一项时圈在行尾。
    public static func endOfLine(strokes: [InkStroke], width: Double = 56) -> InkRect? {
        guard let line = InkRect.union(of: strokes.map(\.bounds)) else { return nil }
        return InkRect(minX: line.maxX + 6, minY: line.minY, maxX: line.maxX + 6 + width, maxY: line.maxY)
    }

    /// 这一项在整行里横向所占的比例区间 [0, 1]。
    static func fractionSpan(of term: String, in latex: String) -> ClosedRange<Double>? {
        let line = glyphs(PolynomialLatex.normalize(latex))
        let target = glyphs(PolynomialLatex.normalize(term))
        guard !target.isEmpty, target.count <= line.count else { return nil }
        let lineKeys = line.map(\.key)
        let targetKeys = target.map(\.key)
        let rhsStart = (lineKeys.lastIndex(of: "=") ?? -1) + 1

        // 只认落在项边界上的匹配：前面是行首 / 等号 / 正负号（或匹配本身以正负号开头），后面是行尾或正负号。
        var match: Int?
        var i = line.count - target.count
        while i >= 0 {
            if Array(lineKeys[i..<(i + target.count)]) == targetKeys {
                let before = i == 0 ? "=" : lineKeys[i - 1]
                let after = i + target.count == line.count ? "+" : lineKeys[i + target.count]
                let startsAtBoundary = ["=", "+", "-"].contains(before) || ["+", "-"].contains(targetKeys[0])
                let endsAtBoundary = ["+", "-"].contains(after)
                if startsAtBoundary && endsAtBoundary && (i >= rhsStart || rhsStart == 0) {
                    match = i
                    break
                }
            }
            i -= 1
        }
        guard let start = match else { return nil }

        let total = line.reduce(0) { $0 + $1.width }
        let before = line[..<start].reduce(0) { $0 + $1.width }
        let inside = line[start..<(start + target.count)].reduce(0) { $0 + $1.width }
        return (before / total)...((before + inside) / total)
    }

    private struct Glyph {
        var key: String
        var width: Double
    }

    /// 粗略的字形宽度：普通字符 1，上标 0.6，乘点 0.5，分数取分子分母里较宽的一个。
    private static func glyphs(_ s: String) -> [Glyph] {
        let chars = Array(s)
        var out: [Glyph] = []
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "^" {
                i += 1
                if i < chars.count, chars[i] == "{", let close = chars[i...].firstIndex(of: "}") {
                    out.append(Glyph(key: "^" + String(chars[(i + 1)..<close]), width: 0.6 * Double(close - i - 1)))
                    i = close + 1
                } else if i < chars.count {
                    out.append(Glyph(key: "^" + String(chars[i]), width: 0.6))
                    i += 1
                }
            } else if c == "\\" {
                var j = i + 1
                while j < chars.count, chars[j].isLetter { j += 1 }
                let name = String(chars[i..<j])
                if name == "\\frac", j < chars.count, chars[j] == "{",
                   let numEnd = matchingBrace(chars, j), numEnd + 1 < chars.count, chars[numEnd + 1] == "{",
                   let denEnd = matchingBrace(chars, numEnd + 1) {
                    let numWidth = Double(numEnd - j - 1)
                    let denWidth = Double(denEnd - numEnd - 2)
                    out.append(Glyph(key: String(chars[i...denEnd]), width: max(numWidth, denWidth, 1)))
                    i = denEnd + 1
                } else {
                    out.append(Glyph(key: name, width: 1))
                    i = max(j, i + 1)
                }
            } else if c == "*" {
                out.append(Glyph(key: "*", width: 0.5))
                i += 1
            } else {
                out.append(Glyph(key: String(c), width: 1))
                i += 1
            }
        }
        return out
    }

    private static func matchingBrace(_ chars: [Character], _ open: Int) -> Int? {
        var depth = 0
        var j = open
        while j < chars.count {
            if chars[j] == "{" { depth += 1 }
            if chars[j] == "}" {
                depth -= 1
                if depth == 0 { return j }
            }
            j += 1
        }
        return nil
    }
}
