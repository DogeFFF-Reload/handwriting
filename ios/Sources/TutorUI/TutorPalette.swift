#if canImport(SwiftUI)
import SwiftUI

/// P2 的配色。正确项要和学生的墨迹（黑 / 白）明显区分开。
public enum TutorPalette {
    /// direct 模式的正确项、改对后的提示。
    public static let correction = Color(red: 0.05, green: 0.55, blue: 0.45)
    /// 圈出错项。
    public static let errorMark = Color(red: 0.90, green: 0.30, blue: 0.20)
    /// 函数曲线。
    public static let curve = Color.accentColor
    /// 极值点和切线。
    public static let extremum = Color(red: 0.85, green: 0.45, blue: 0.05)
    /// 识别回显。
    public static let echo = Color.secondary
    public static let grid = Color.secondary.opacity(0.15)
    public static let axis = Color.secondary.opacity(0.7)
}

/// 坐标轴刻度、极值点标注里的数字：整数不带小数点，负号用 −。
enum PlotNumber {
    static func format(_ v: Double) -> String {
        let r = (v * 100).rounded() / 100
        let text: String
        if abs(r - r.rounded()) < 1e-9 {
            text = String(Int(r.rounded()))
        } else {
            text = String(format: "%.2f", r)
                .replacingOccurrences(of: "0+$", with: "", options: .regularExpression)
        }
        return text.replacingOccurrences(of: "-", with: "\u{2212}")
    }
}
#endif
