#if canImport(SwiftUI)
import SwiftUI
import TutorCore

/// 20 条识别样本的排版检查（第 20 小时交付标准：能排出 20 条样本里的全部式子）。
/// P1 可以放进调试菜单，在真机上看一遍。
public struct FormulaGallery: View {
    public init() {}

    public var body: some View {
        List(GoldenSamples.all) { sample in
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(sample.id).font(.caption.monospaced()).foregroundStyle(.secondary)
                    Text(sample.focus).font(.caption).foregroundStyle(.secondary)
                }
                MathLabel(sample.latex, fontSize: 24)
            }
            .padding(.vertical, 4)
        }
    }
}

/// 假场景，P2 不依赖后端就能开发和预览（与 contracts/ 下的示例一致）。
public enum FakeScenes {
    public static let actOneBefore = FunctionSceneBuilder.scene(latex: "f(x)=x^3-5x", lineID: "L1", revision: 16)!
    public static let actOneAfter = FunctionSceneBuilder.scene(latex: "f(x)=x^3-3x", lineID: "L1", revision: 18)!

    public static let triangleWithMedian = GeometryScene(lineID: "L3", revision: 12, geometry: GeometrySpec(
        points: [GeometryPoint(id: "A", x: 220, y: 560), GeometryPoint(id: "B", x: 120, y: 760),
                 GeometryPoint(id: "C", x: 400, y: 740), GeometryPoint(id: "M")],
        objects: [GeometryObject(type: "segment", id: "AB", points: ["A", "B"]),
                  GeometryObject(type: "segment", id: "BC", points: ["B", "C"]),
                  GeometryObject(type: "segment", id: "CA", points: ["C", "A"]),
                  GeometryObject(type: "segment", id: "AM", points: ["A", "M"], role: "median")],
        relations: [GeometryRelation(type: "midpoint", of: ["B", "C"], point: "M")]))

    public static let wrongDerivative = Annotation(
        lineID: "L2", revision: 17, ok: false,
        errors: [AnnotationError(kind: .wrongTerm, wrongLatex: "-3x", expectedLatex: "-3", bbox: [318, 336, 372, 380])],
        explanation: "x 求导得 1，所以 −3x 求导后是 −3。", hintURL: "/hint/7f3a")
}

/// 第一幕 → 第二幕的右半屏走查：切换场景看滑条跳到 3，打开极值点看切线。
struct FunctionStagePlayground: View {
    @State private var after = false
    @State private var extrema = false

    var body: some View {
        VStack(spacing: 20) {
            FunctionStage(scene: after ? FakeScenes.actOneAfter : FakeScenes.actOneBefore, showsExtrema: extrema)
            HStack {
                Toggle("擦 5 写 3", isOn: $after)
                Toggle("假批注 ok: true", isOn: $extrema)
            }
        }
        .padding(24)
    }
}

#Preview("函数区") { FunctionStagePlayground() }
#Preview("几何") { GeometryView(scene: FakeScenes.triangleWithMedian).padding() }
#Preview("批注") {
    ZStack(alignment: .topLeading) {
        ErrorMark(rect: CGRect(x: 318, y: 336, width: 54, height: 44))
        CorrectionCallout(annotation: FakeScenes.wrongDerivative)
            .frame(maxWidth: 280)
            .position(x: 470, y: 330)
    }
    .frame(width: 700, height: 500)
}
#Preview("20 条样本") { FormulaGallery() }
#endif
