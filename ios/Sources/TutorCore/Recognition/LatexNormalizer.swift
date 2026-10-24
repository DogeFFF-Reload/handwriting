import Foundation

/// 识别实测和回放比对用的归一化（报告「识别实测」第 4 条），tools/recog-bench/normalize.py 是同一套规则：
/// 去掉空格；`\cdot`、`\times` 和省略乘号视为相同；`^{2}` 和 `^2` 视为相同；全角的 − 和 - 视为相同。
/// 另外把 `\,` 这类 LaTeX 间距命令也当空格去掉。
public enum LatexNormalizer {
    public static func normalize(_ latex: String) -> String {
        var s = latex
        for space in ["\\,", "\\;", "\\:", "\\!", "\\ ", "\\quad", "\\qquad"] {
            s = s.replacingOccurrences(of: space, with: "")
        }
        s = s.filter { !$0.isWhitespace }
        for times in ["\\cdot", "\\times", "*", "\u{00D7}", "\u{00B7}"] {
            s = s.replacingOccurrences(of: times, with: "")
        }
        for minus in ["\u{2212}", "\u{FF0D}", "\u{2013}"] {
            s = s.replacingOccurrences(of: minus, with: "-")
        }
        return unbraceSingleExponents(s)
    }

    public static func equivalent(_ a: String, _ b: String) -> Bool {
        normalize(a) == normalize(b)
    }

    /// `^{2}` → `^2`；只拆单个字符的花括号，`^{12}` 保持原样。
    private static func unbraceSingleExponents(_ s: String) -> String {
        let chars = Array(s)
        var out: [Character] = []
        var i = 0
        while i < chars.count {
            if chars[i] == "^", i + 3 < chars.count, chars[i + 1] == "{", chars[i + 3] == "}" {
                out.append("^")
                out.append(chars[i + 2])
                i += 4
            } else {
                out.append(chars[i])
                i += 1
            }
        }
        return String(out)
    }
}
