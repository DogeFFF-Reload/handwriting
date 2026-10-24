#if canImport(SwiftUI)
import SwiftUI
#if canImport(SwiftMath)
import SwiftMath
#endif

/// SwiftMath 的封装。P1 的识别回显、direct 模式的正确项、右侧公式共用这一个组件。
/// SwiftMath 解析失败时退回等宽字体显示原始 LaTeX，回显永远不会消失。
public struct MathLabel: View {
    public enum Style {
        /// 行间公式（分数、积分号按大号排）。
        case display
        /// 行内公式。
        case text
    }

    public var latex: String
    public var fontSize: CGFloat
    public var color: Color
    public var style: Style

    @State private var failed = false

    public init(_ latex: String, fontSize: CGFloat = 22, color: Color = .primary, style: Style = .display) {
        self.latex = latex
        self.fontSize = fontSize
        self.color = color
        self.style = style
    }

    public var body: some View {
        Group {
            #if canImport(SwiftMath)
            if failed {
                fallback
            } else {
                MathLabelRepresentable(latex: latex, fontSize: fontSize, color: color, style: style,
                                       onError: { failed = $0 })
                    .fixedSize()
            }
            #else
            fallback
            #endif
        }
        .onChange(of: latex) { failed = false }
        .accessibilityLabel(Text(latex))
    }

    private var fallback: some View {
        Text(latex)
            .font(.system(size: fontSize * 0.8, design: .monospaced))
            .foregroundStyle(color)
    }
}

#if canImport(SwiftMath)
private func configure(_ label: MTMathUILabel, latex: String, fontSize: CGFloat, color: MTColor,
                       style: MathLabel.Style) -> Bool {
    label.displayErrorInline = false
    label.fontSize = fontSize
    label.textColor = color
    label.labelMode = style == .display ? .display : .text
    label.textAlignment = .left
    label.latex = latex
    return label.error != nil
}

#if canImport(UIKit)
private struct MathLabelRepresentable: UIViewRepresentable {
    var latex: String
    var fontSize: CGFloat
    var color: Color
    var style: MathLabel.Style
    var onError: (Bool) -> Void

    func makeUIView(context: Context) -> MTMathUILabel {
        let label = MTMathUILabel()
        label.backgroundColor = .clear
        label.setContentHuggingPriority(.required, for: .horizontal)
        label.setContentHuggingPriority(.required, for: .vertical)
        return label
    }

    func updateUIView(_ label: MTMathUILabel, context: Context) {
        let failed = configure(label, latex: latex, fontSize: fontSize, color: UIColor(color), style: style)
        label.invalidateIntrinsicContentSize()
        if failed { DispatchQueue.main.async { onError(true) } }
    }

    /// SwiftMath 在 iOS 上只实现了 intrinsicContentSize（没有覆写 sizeThatFits）。
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: MTMathUILabel, context: Context) -> CGSize? {
        uiView.intrinsicContentSize
    }
}
#elseif canImport(AppKit)
private struct MathLabelRepresentable: NSViewRepresentable {
    var latex: String
    var fontSize: CGFloat
    var color: Color
    var style: MathLabel.Style
    var onError: (Bool) -> Void

    func makeNSView(context: Context) -> MTMathUILabel {
        MTMathUILabel()
    }

    func updateNSView(_ label: MTMathUILabel, context: Context) {
        let failed = configure(label, latex: latex, fontSize: fontSize, color: NSColor(color), style: style)
        label.invalidateIntrinsicContentSize()
        if failed { DispatchQueue.main.async { onError(true) } }
    }

    /// SwiftMath 在 macOS 上只实现了 fittingSize。
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: MTMathUILabel, context: Context) -> CGSize? {
        nsView.fittingSize
    }
}
#endif
#endif
#endif
