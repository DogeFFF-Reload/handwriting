#if canImport(SwiftUI)
import SwiftUI
import TutorCore

/// direct 模式下圈旁边的内容：正确项（SwiftMath 排版、换色）+ 一句说明。socratic 模式下不传正确项。
public struct CorrectionCallout: View {
    public var expectedLatex: String?
    public var explanation: String?

    public init(expectedLatex: String?, explanation: String?) {
        self.expectedLatex = expectedLatex
        self.explanation = explanation
    }

    /// 从批注取第一处错误。socratic 模式自动不显示正确项。
    public init(annotation: Annotation) {
        let first = annotation.errors.first
        self.expectedLatex = annotation.feedbackMode == .direct ? first?.expectedLatex : nil
        self.explanation = annotation.explanation
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let expectedLatex, !expectedLatex.isEmpty {
                MathLabel(expectedLatex, fontSize: 26, color: TutorPalette.correction)
            }
            if let explanation, !explanation.isEmpty {
                Text(explanation)
                    .font(.callout)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(TutorPalette.correction.opacity(0.4), lineWidth: 1))
        .animation(.easeInOut(duration: 0.25), value: explanation)
    }
}

/// 圈错项的手绘感椭圆，出现时用描边动画「画」出来。P1 把它放在批注 bbox 上（画布坐标）。
public struct ErrorMark: View {
    public var rect: CGRect
    @State private var progress: CGFloat = 0

    public init(rect: CGRect) {
        self.rect = rect
    }

    public init?(error: AnnotationError) {
        guard let r = error.rect else { return nil }
        self.rect = CGRect(x: r.minX, y: r.minY, width: r.width, height: r.height)
    }

    public var body: some View {
        HandDrawnEllipse()
            .trim(from: 0, to: progress)
            .stroke(TutorPalette.errorMark, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
            .frame(width: rect.width + 16, height: rect.height + 12)
            .position(x: rect.midX, y: rect.midY)
            .allowsHitTesting(false)
            .onAppear { withAnimation(.easeOut(duration: 0.45)) { progress = 1 } }
            .onChange(of: rect) { progress = 0; withAnimation(.easeOut(duration: 0.45)) { progress = 1 } }
    }
}

/// 起笔和收笔略微错开的椭圆，比正圆更像手画。
struct HandDrawnEllipse: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let rx = rect.width / 2, ry = rect.height / 2
        let steps = 72
        for i in 0...steps + 8 {
            let t = Double(i) / Double(steps) * 2 * .pi - 0.9
            let wobble = 1 + 0.06 * Double(i) / Double(steps)
            let p = CGPoint(x: c.x + rx * CGFloat(cos(t) * wobble), y: c.y + ry * CGFloat(sin(t) * wobble))
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        return path
    }
}

/// 识别回显：笔迹下方的小号公式，点一下进入手动修改（由 P1 接 `onTap`）。
public struct RecognitionEcho: View {
    public var latex: String
    public var onTap: (() -> Void)?

    public init(latex: String, onTap: (() -> Void)? = nil) {
        self.latex = latex
        self.onTap = onTap
    }

    public var body: some View {
        MathLabel(latex.isEmpty ? "?" : latex, fontSize: 18, color: TutorPalette.echo, style: .text)
            .padding(.horizontal, 6)
            .contentShape(Rectangle())
            .onTapGesture { onTap?() }
    }
}
#endif
