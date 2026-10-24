import Foundation

/// 动态几何的状态：自由点可拖，由关系决定的点（中点、重心）每次拖动后重算，所以中线始终过对边中点。
/// 按关系重建，而不是照抄草图坐标。
public struct GeometryState: Equatable, Sendable {
    public private(set) var positions: [String: InkPoint]
    public let freePointIDs: Set<String>
    public let spec: GeometrySpec

    public init(spec: GeometrySpec) {
        self.spec = spec
        let derived = Set(spec.relations.map(\.point))
        var positions: [String: InkPoint] = [:]
        for p in spec.points {
            if let x = p.x, let y = p.y { positions[p.id] = InkPoint(x: x, y: y) }
        }
        self.positions = positions
        self.freePointIDs = Set(positions.keys).subtracting(derived)
        resolve()
    }

    /// 只能拖自由点；拖完重算所有派生点。
    public mutating func move(_ id: String, to point: InkPoint) {
        guard freePointIDs.contains(id) else { return }
        positions[id] = point
        resolve()
    }

    /// 离 `point` 最近、且在 `radius` 以内的自由点。
    public func freePoint(near point: InkPoint, radius: Double) -> String? {
        freePointIDs
            .compactMap { id -> (String, Double)? in
                guard let p = positions[id] else { return nil }
                let d = ((p.x - point.x) * (p.x - point.x) + (p.y - point.y) * (p.y - point.y)).squareRoot()
                return d <= radius ? (id, d) : nil
            }
            .min { $0.1 < $1.1 }?.0
    }

    public var bounds: InkRect? { InkRect.bounding(Array(positions.values)) }

    /// 关系之间可能有依赖（重心依赖中点），按关系条数重复几轮直到算全。
    private mutating func resolve() {
        for _ in 0...spec.relations.count {
            var changed = false
            for relation in spec.relations {
                let inputs = relation.of.compactMap { positions[$0] }
                guard inputs.count == relation.of.count, !inputs.isEmpty else { continue }
                let result: InkPoint?
                switch relation.type {
                case "midpoint" where inputs.count == 2, "centroid":
                    result = InkPoint(x: inputs.map(\.x).reduce(0, +) / Double(inputs.count),
                                      y: inputs.map(\.y).reduce(0, +) / Double(inputs.count))
                default:
                    result = nil
                }
                if let result, positions[relation.point] != result {
                    positions[relation.point] = result
                    changed = true
                }
            }
            if !changed { break }
        }
    }
}
