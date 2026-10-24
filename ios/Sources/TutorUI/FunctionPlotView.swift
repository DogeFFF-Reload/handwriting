#if canImport(SwiftUI)
import SwiftUI
import TutorCore

/// 函数图像：SwiftUI Canvas 采样画曲线、坐标轴和网格。极值点与切线只在第二幕改对后显示（`showsExtrema`），
/// 没有极值点（如 a = 0 退化成直线）时不标。
public struct FunctionPlotView: View {
    public var function: ResolvedFunction
    public var viewport: FunctionViewport
    public var showsExtrema: Bool

    public init(function: ResolvedFunction, viewport: FunctionViewport, showsExtrema: Bool = false) {
        self.function = function
        self.viewport = viewport
        self.showsExtrema = showsExtrema
    }

    public var body: some View {
        ZStack {
            Canvas { context, size in
                let map = PlotMapping(viewport: viewport, size: size)
                drawGrid(&context, map)
                drawCurve(&context, map)
            }
            Canvas { context, size in
                drawExtrema(&context, PlotMapping(viewport: viewport, size: size))
            }
            .opacity(showsExtrema ? 1 : 0)
            .animation(.easeOut(duration: 0.4), value: showsExtrema)
        }
        .accessibilityElement()
        .accessibilityLabel(Text("函数图像 \(function.latex)"))
    }

    private func drawGrid(_ context: inout GraphicsContext, _ map: PlotMapping) {
        let xStep = PlotMapping.niceStep(viewport.xMax - viewport.xMin)
        let yStep = PlotMapping.niceStep(viewport.yMax - viewport.yMin)
        var grid = Path()
        for x in stride(from: (viewport.xMin / xStep).rounded(.up) * xStep, through: viewport.xMax, by: xStep) {
            grid.move(to: map.point(x, viewport.yMin))
            grid.addLine(to: map.point(x, viewport.yMax))
        }
        for y in stride(from: (viewport.yMin / yStep).rounded(.up) * yStep, through: viewport.yMax, by: yStep) {
            grid.move(to: map.point(viewport.xMin, y))
            grid.addLine(to: map.point(viewport.xMax, y))
        }
        context.stroke(grid, with: .color(TutorPalette.grid), lineWidth: 1)

        let origin = map.point(min(max(0, viewport.xMin), viewport.xMax), min(max(0, viewport.yMin), viewport.yMax))
        var axes = Path()
        axes.move(to: CGPoint(x: 0, y: origin.y))
        axes.addLine(to: CGPoint(x: map.size.width, y: origin.y))
        axes.move(to: CGPoint(x: origin.x, y: 0))
        axes.addLine(to: CGPoint(x: origin.x, y: map.size.height))
        context.stroke(axes, with: .color(TutorPalette.axis), lineWidth: 1.5)

        for x in stride(from: (viewport.xMin / xStep).rounded(.up) * xStep, through: viewport.xMax, by: xStep) where abs(x) > 1e-9 {
            context.draw(Text(PlotNumber.format(x)).font(.caption2).foregroundColor(.secondary),
                         at: CGPoint(x: map.point(x, 0).x, y: origin.y + 4), anchor: .top)
        }
        for y in stride(from: (viewport.yMin / yStep).rounded(.up) * yStep, through: viewport.yMax, by: yStep) where abs(y) > 1e-9 {
            context.draw(Text(PlotNumber.format(y)).font(.caption2).foregroundColor(.secondary),
                         at: CGPoint(x: origin.x - 4, y: map.point(0, y).y), anchor: .trailing)
        }
    }

    private func drawCurve(_ context: inout GraphicsContext, _ map: PlotMapping) {
        let samples = max(Int(map.size.width * 2), 200)
        let span = viewport.xMax - viewport.xMin
        let limit = (viewport.yMax - viewport.yMin) * 20
        var path = Path()
        var penDown = false
        for i in 0...samples {
            let x = viewport.xMin + span * Double(i) / Double(samples)
            let y = function.value(at: x)
            // 远超视口的点断开，避免竖直的长线。
            guard y.isFinite, abs(y) < limit else {
                penDown = false
                continue
            }
            let p = map.point(x, y)
            if penDown { path.addLine(to: p) } else { path.move(to: p) }
            penDown = true
        }
        context.clip(to: Path(CGRect(origin: .zero, size: map.size)))
        context.stroke(path, with: .color(TutorPalette.curve),
                       style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
    }

    private func drawExtrema(_ context: inout GraphicsContext, _ map: PlotMapping) {
        let extrema = function.extrema(in: viewport.xMin...viewport.xMax)
            .filter { $0.y >= viewport.yMin && $0.y <= viewport.yMax }
        let halfTangent = (viewport.xMax - viewport.xMin) * 0.12
        for e in extrema {
            // 极值点处切线水平。
            var tangent = Path()
            tangent.move(to: map.point(e.x - halfTangent, e.y))
            tangent.addLine(to: map.point(e.x + halfTangent, e.y))
            context.stroke(tangent, with: .color(TutorPalette.extremum),
                           style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [6, 5]))

            let p = map.point(e.x, e.y)
            let dot = Path(ellipseIn: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12))
            context.fill(dot, with: .color(TutorPalette.extremum))
            context.stroke(dot, with: .color(.white), lineWidth: 2)

            let label = "(\(PlotNumber.format(e.x)), \(PlotNumber.format(e.y)))"
            let above = e.kind == .maximum
            context.draw(Text(label).font(.callout.monospacedDigit().weight(.semibold)).foregroundColor(TutorPalette.extremum),
                         at: CGPoint(x: p.x, y: p.y + (above ? -12 : 12)), anchor: above ? .bottom : .top)
        }
    }
}

/// 数学坐标 ↔ 视图坐标。
struct PlotMapping {
    let viewport: FunctionViewport
    let size: CGSize

    func point(_ x: Double, _ y: Double) -> CGPoint {
        let px = (x - viewport.xMin) / (viewport.xMax - viewport.xMin) * size.width
        let py = (viewport.yMax - y) / (viewport.yMax - viewport.yMin) * size.height
        return CGPoint(x: px, y: py)
    }

    /// 让一屏大约 6–12 条网格线的步长：1、2、5 × 10^k。
    static func niceStep(_ span: Double) -> Double {
        guard span > 0 else { return 1 }
        let raw = span / 8
        let magnitude = pow(10, floor(log10(raw)))
        for m in [1.0, 2.0, 5.0, 10.0] where raw <= m * magnitude { return m * magnitude }
        return 10 * magnitude
    }
}
#endif
