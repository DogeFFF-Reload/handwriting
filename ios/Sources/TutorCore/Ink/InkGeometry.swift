import Foundation

/// 画布坐标（pt，原点左上角）。不用 CGRect，TutorCore 要能在没有 CoreGraphics 的平台上跑单测。
public struct InkPoint: Equatable, Hashable, Codable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public struct InkRect: Equatable, Hashable, Codable, Sendable {
    public var minX: Double
    public var minY: Double
    public var maxX: Double
    public var maxY: Double

    public init(minX: Double, minY: Double, maxX: Double, maxY: Double) {
        self.minX = min(minX, maxX)
        self.minY = min(minY, maxY)
        self.maxX = max(minX, maxX)
        self.maxY = max(minY, maxY)
    }

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.init(minX: x, minY: y, maxX: x + width, maxY: y + height)
    }

    /// 由 `[x1, y1, x2, y2]` 构造，长度不对时返回 nil。
    public init?(bbox: [Double]) {
        guard bbox.count == 4 else { return nil }
        self.init(minX: bbox[0], minY: bbox[1], maxX: bbox[2], maxY: bbox[3])
    }

    public var width: Double { maxX - minX }
    public var height: Double { maxY - minY }
    public var midX: Double { (minX + maxX) / 2 }
    public var midY: Double { (minY + maxY) / 2 }

    /// 批注 JSON 里的 `bbox` 格式。
    public var bbox: [Double] { [minX, minY, maxX, maxY] }

    public func union(_ other: InkRect) -> InkRect {
        InkRect(minX: Swift.min(minX, other.minX), minY: Swift.min(minY, other.minY),
                maxX: Swift.max(maxX, other.maxX), maxY: Swift.max(maxY, other.maxY))
    }

    public func insetBy(dx: Double, dy: Double) -> InkRect {
        InkRect(minX: minX + dx, minY: minY + dy, maxX: maxX - dx, maxY: maxY - dy)
    }

    public static func union(of rects: [InkRect]) -> InkRect? {
        guard var result = rects.first else { return nil }
        for rect in rects.dropFirst() { result = result.union(rect) }
        return result
    }

    public static func bounding(_ points: [InkPoint]) -> InkRect? {
        guard let first = points.first else { return nil }
        var rect = InkRect(minX: first.x, minY: first.y, maxX: first.x, maxY: first.y)
        for p in points.dropFirst() {
            rect.minX = Swift.min(rect.minX, p.x)
            rect.minY = Swift.min(rect.minY, p.y)
            rect.maxX = Swift.max(rect.maxX, p.x)
            rect.maxY = Swift.max(rect.maxY, p.y)
        }
        return rect
    }
}
