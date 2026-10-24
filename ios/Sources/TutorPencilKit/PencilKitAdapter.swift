#if canImport(PencilKit) && canImport(UIKit)
import PencilKit
import UIKit
import TutorCore

// P1 接入 InkModel 用的薄适配层。典型用法：
//
//     func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
//         session.drawingDidChange(canvasView.drawing.inkSnapshots)
//     }
//     session.snapshotProvider = { [weak canvasView] region in canvasView?.pngBase64(of: region) }

public extension InkStrokeSnapshot {
    init(_ stroke: PKStroke) {
        let transform = stroke.transform
        let points = stroke.path.map { point -> InkStrokePoint in
            let location = point.location.applying(transform)
            return InkStrokePoint(x: Double(location.x), y: Double(location.y),
                                  t: point.timeOffset, force: Double(point.force))
        }
        let b = stroke.renderBounds
        self.init(creationDate: stroke.path.creationDate.timeIntervalSinceReferenceDate,
                  bounds: InkRect(x: Double(b.minX), y: Double(b.minY), width: Double(b.width), height: Double(b.height)),
                  points: points)
    }
}

public extension PKDrawing {
    /// 画布上现存的全部笔画，按绘制顺序。
    var inkSnapshots: [InkStrokeSnapshot] { strokes.map(InkStrokeSnapshot.init) }
}

public enum InkTools {
    /// 整笔擦除。不要用 `.bitmap`：它会把一笔切成几段，笔画 id 就乱了。
    public static let eraser = PKEraserTool(.vector)
    public static let pen = PKInkingTool(.pen, color: .label, width: 3)
}

public extension PKCanvasView {
    /// 截取画布上一块区域为白底 PNG 的 base64，只在走 Flash 时用。按浅色模式渲染，避免深色模式下墨迹是白色。
    func pngBase64(of region: UploadRegion) -> String? {
        let rect = CGRect(x: region.x, y: region.y, width: region.w, height: region.h)
        guard rect.width > 0, rect.height > 0 else { return nil }
        var image = UIImage()
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            image = drawing.image(from: rect, scale: CGFloat(region.scale))
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        let data = renderer.pngData { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: image.size))
            image.draw(at: .zero)
        }
        return data.base64EncodedString()
    }
}
#endif
