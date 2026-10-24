#if canImport(SwiftUI)
import SwiftUI
import TutorCore

/// 动态几何：自由点 A、B、C 可拖，中点 M 由关系算出，中线跟着动。按关系重建，不照抄草图坐标。
public struct GeometryView: View {
    public var scene: GeometryScene

    @State private var state: GeometryState
    /// 首次布局时的取景范围，拖动时不变，画面不跳。
    @State private var frameBounds: InkRect
    @State private var dragging: String?

    public init(scene: GeometryScene) {
        self.scene = scene
        let state = GeometryState(spec: scene.geometry)
        _state = State(initialValue: state)
        _frameBounds = State(initialValue: state.bounds ?? InkRect(x: 0, y: 0, width: 100, height: 100))
    }

    public var body: some View {
        GeometryReader { proxy in
            let fit = ViewFit(bounds: frameBounds, size: proxy.size)
            Canvas { context, _ in
                draw(&context, fit)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if dragging == nil {
                            dragging = state.freePoint(near: fit.model(value.startLocation), radius: 32 / fit.scale)
                        }
                        if let id = dragging { state.move(id, to: fit.model(value.location)) }
                    }
                    .onEnded { _ in dragging = nil }
            )
        }
        .onChange(of: scene) { _, newScene in
            state = GeometryState(spec: newScene.geometry)
            frameBounds = state.bounds ?? frameBounds
        }
        .accessibilityLabel(Text("动态几何，可拖动顶点"))
    }

    private func draw(_ context: inout GraphicsContext, _ fit: ViewFit) {
        for object in state.spec.objects {
            let pts = object.points.compactMap { state.positions[$0] }.map(fit.view)
            guard pts.count == object.points.count, pts.count >= 2 else { continue }
            var path = Path()
            switch object.type {
            case "circle":
                let r = hypot(pts[1].x - pts[0].x, pts[1].y - pts[0].y)
                path.addEllipse(in: CGRect(x: pts[0].x - r, y: pts[0].y - r, width: 2 * r, height: 2 * r))
            case "line":
                let dx = pts[1].x - pts[0].x, dy = pts[1].y - pts[0].y
                let k: CGFloat = 4000 / max(hypot(dx, dy), 1)
                path.move(to: CGPoint(x: pts[0].x - dx * k, y: pts[0].y - dy * k))
                path.addLine(to: CGPoint(x: pts[0].x + dx * k, y: pts[0].y + dy * k))
            default:
                path.move(to: pts[0])
                pts.dropFirst().forEach { path.addLine(to: $0) }
            }
            let highlighted = object.role != nil
            context.stroke(path, with: .color(highlighted ? TutorPalette.correction : .primary),
                           style: StrokeStyle(lineWidth: highlighted ? 3 : 2.5, lineCap: .round))
        }

        let center = state.bounds.map { fit.view(InkPoint(x: $0.midX, y: $0.midY)) } ?? .zero
        for point in state.spec.points {
            guard let p = state.positions[point.id].map(fit.view) else { continue }
            let free = state.freePointIDs.contains(point.id)
            let r: CGFloat = free ? (dragging == point.id ? 10 : 8) : 5
            let dot = Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
            if free {
                context.fill(dot, with: .color(.accentColor))
                context.stroke(dot, with: .color(.white), lineWidth: 2)
            } else {
                context.fill(dot, with: .color(.white))
                context.stroke(dot, with: .color(TutorPalette.correction), lineWidth: 2.5)
            }
            // 标签往远离图形中心的方向放。
            let dx = p.x - center.x, dy = p.y - center.y
            let len = max(hypot(dx, dy), 1)
            context.draw(Text(point.id).font(.headline).foregroundColor(free ? .primary : TutorPalette.correction),
                         at: CGPoint(x: p.x + dx / len * 18, y: p.y + dy / len * 18))
        }
    }
}

/// 模型坐标（画布 pt）等比缩放、居中放进视图，四周留 12%。
struct ViewFit {
    let scale: CGFloat
    let offset: CGPoint

    init(bounds: InkRect, size: CGSize) {
        let w = max(bounds.width, 1), h = max(bounds.height, 1)
        let s = min(size.width / CGFloat(w), size.height / CGFloat(h)) * 0.76
        scale = s
        offset = CGPoint(x: size.width / 2 - CGFloat(bounds.midX) * s, y: size.height / 2 - CGFloat(bounds.midY) * s)
    }

    func view(_ p: InkPoint) -> CGPoint {
        CGPoint(x: CGFloat(p.x) * scale + offset.x, y: CGFloat(p.y) * scale + offset.y)
    }

    func model(_ p: CGPoint) -> InkPoint {
        InkPoint(x: Double((p.x - offset.x) / scale), y: Double((p.y - offset.y) / scale))
    }
}
#endif
