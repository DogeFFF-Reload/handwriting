import Foundation

/// PencilKit 的一个点：`PKStrokePoint` 的 location、timeOffset、force。
public struct InkStrokePoint: Equatable, Codable, Sendable {
    public var x: Double
    public var y: Double
    /// 相对这一笔起点的秒数。
    public var t: Double
    public var force: Double

    public init(x: Double, y: Double, t: Double, force: Double) {
        self.x = x
        self.y = y
        self.t = t
        self.force = force
    }
}

/// 画布回调里拿到的一笔，还没有 id。P1 在 `canvasViewDrawingDidChange` 里把 `drawing.strokes` 整个转成这个数组交给 `InkModel`。
public struct InkStrokeSnapshot: Equatable, Sendable {
    /// `PKStroke.path.creationDate.timeIntervalSinceReferenceDate`。
    public var creationDate: Double
    /// `PKStroke.renderBounds`。
    public var bounds: InkRect
    public var points: [InkStrokePoint]

    public init(creationDate: Double, bounds: InkRect, points: [InkStrokePoint]) {
        self.creationDate = creationDate
        self.bounds = bounds
        self.points = points
    }
}

public struct InkStroke: Equatable, Sendable, Identifiable {
    public let id: String
    public let lineID: String
    public let creationDate: Double
    public let bounds: InkRect
    public let points: [InkStrokePoint]

    public init(id: String, lineID: String, creationDate: Double, bounds: InkRect, points: [InkStrokePoint]) {
        self.id = id
        self.lineID = lineID
        self.creationDate = creationDate
        self.bounds = bounds
        self.points = points
    }

    public var payload: StrokePayload {
        StrokePayload(id: id, points: points.map { [$0.x, $0.y, $0.t, $0.force] })
    }
}

public struct InkLine: Equatable, Sendable, Identifiable {
    /// `L<自增序号>`，生成后不变，永不复用。
    public let id: String
    /// 建行时的模式。
    public let mode: InkMode
    /// 行带：这一行出现过的所有笔画的包围盒并集，只扩不缩。
    public internal(set) var band: InkRect
    /// 建行时为 1，之后每次增删笔画加 1。
    public internal(set) var revision: Int
    /// 现存笔画，按写入顺序。
    public internal(set) var strokeIDs: [String]
    /// 被擦过几轮，连续的擦除算一轮。回放识别器用它区分「擦前」和「擦后重写」。
    public internal(set) var erasePasses: Int
    /// 自上次请求以来被擦掉的笔画，取走后清空。
    public internal(set) var pendingRemovedIDs: [String]
    var lastChangeWasRemoval: Bool

    public var isEmpty: Bool { strokeIDs.isEmpty }
}

/// 一次 `update` 中某一行的变化，交给 `CheckGate`。
public struct InkLineChange: Equatable, Sendable {
    public var lineID: String
    public var mode: InkMode
    public var revision: Int
    public var strokeCount: Int
    public var added: [String]
    public var removed: [String]
    public var isNewLine: Bool
}

/// 笔画 id、按 y 带状分行、removed_stroke_ids、revision。不依赖界面，P1 只在画布回调里调用 `update(with:)`。
public final class InkModel {
    public struct Configuration: Sendable {
        /// 行带上下各外扩的行高倍数，容纳上标和负号。
        public var bandExpansion: Double = 0.3
        /// 行高下限。行首是「-」这类很扁的笔画时，行带不至于窄到下一笔落不进来。
        public var minimumLineHeight: Double = 24
        /// 上传 region 在笔画包围盒外留的边距。
        public var regionPadding: Double = 12
        /// 整行截图的倍数，写进 region.scale。
        public var screenshotScale: Double = 2

        public init() {}
    }

    public let configuration: Configuration

    /// 当前模式（界面顶部的模式按钮）。切换模式后，几何 / 矩阵会另起一块。
    public var mode: InkMode {
        didSet { if oldValue != mode { openBlockLineID = nil } }
    }

    public private(set) var strokes: [String: InkStroke] = [:]
    private var linesByID: [String: InkLine] = [:]
    private var lineOrder: [String] = []
    private var idsByKey: [StrokeKey: [String]] = [:]
    private var nextStrokeNumber = 1
    private var nextLineNumber = 1
    private var openBlockLineID: String?

    public init(configuration: Configuration = Configuration(), mode: InkMode = .function) {
        self.configuration = configuration
        self.mode = mode
    }

    // MARK: 查询

    public var lines: [InkLine] { lineOrder.compactMap { linesByID[$0] } }

    public func line(_ id: String) -> InkLine? { linesByID[id] }

    public func revision(of lineID: String) -> Int? { linesByID[lineID]?.revision }

    public func strokes(in lineID: String) -> [InkStroke] {
        linesByID[lineID]?.strokeIDs.compactMap { strokes[$0] } ?? []
    }

    /// 该行现存笔画的包围盒，外扩 `regionPadding`；行被擦空时退回行带。
    public func region(of lineID: String) -> UploadRegion? {
        guard let line = linesByID[lineID] else { return nil }
        let rect = InkRect.union(of: strokes(in: lineID).map(\.bounds)) ?? line.band
        let pad = configuration.regionPadding
        return UploadRegion(rect: rect.insetBy(dx: -pad, dy: -pad), scale: configuration.screenshotScale)
    }

    // MARK: 更新

    /// 传入画布上现存的全部笔画，返回这次有变化的行。
    /// 比对的键是 creationDate 加包围盒；用 `PKEraserTool(.vector)` 时笔画只会整笔消失，比对是稳定的。
    @discardableResult
    public func update(with snapshots: [InkStrokeSnapshot]) -> [InkLineChange] {
        var unmatched = idsByKey
        var matched = Set<String>()
        var added: [InkStrokeSnapshot] = []
        for snapshot in snapshots {
            let key = StrokeKey(snapshot)
            if var ids = unmatched[key], !ids.isEmpty {
                matched.insert(ids.removeFirst())
                unmatched[key] = ids
            } else {
                added.append(snapshot)
            }
        }

        var touched: [String] = []
        var addedByLine: [String: [String]] = [:]
        var removedByLine: [String: [String]] = [:]
        var newLines = Set<String>()
        func touch(_ lineID: String) {
            if !touched.contains(lineID) { touched.append(lineID) }
        }

        let removedIDs = strokes.keys.filter { !matched.contains($0) }.sorted(by: Self.strokeOrder)
        for id in removedIDs {
            guard let stroke = strokes.removeValue(forKey: id) else { continue }
            let key = StrokeKey(stroke)
            idsByKey[key]?.removeAll { $0 == id }
            if idsByKey[key]?.isEmpty == true { idsByKey[key] = nil }
            linesByID[stroke.lineID]?.strokeIDs.removeAll { $0 == id }
            linesByID[stroke.lineID]?.pendingRemovedIDs.append(id)
            removedByLine[stroke.lineID, default: []].append(id)
            touch(stroke.lineID)
        }

        for snapshot in added {
            let (lineID, isNew) = assignLine(for: snapshot)
            if isNew { newLines.insert(lineID) }
            let id = "s\(nextStrokeNumber)"
            nextStrokeNumber += 1
            let stroke = InkStroke(id: id, lineID: lineID, creationDate: snapshot.creationDate,
                                   bounds: snapshot.bounds, points: snapshot.points)
            strokes[id] = stroke
            idsByKey[StrokeKey(stroke), default: []].append(id)
            if var line = linesByID[lineID] {
                line.strokeIDs.append(id)
                line.band = line.band.union(snapshot.bounds)
                linesByID[lineID] = line
            }
            addedByLine[lineID, default: []].append(id)
            touch(lineID)
        }

        var changes: [InkLineChange] = []
        for lineID in touched {
            guard var line = linesByID[lineID] else { continue }
            let removed = removedByLine[lineID] ?? []
            let addedIDs = addedByLine[lineID] ?? []
            line.revision += 1
            if !removed.isEmpty {
                if !line.lastChangeWasRemoval { line.erasePasses += 1 }
                line.lastChangeWasRemoval = true
            }
            if !addedIDs.isEmpty { line.lastChangeWasRemoval = false }
            linesByID[lineID] = line
            changes.append(InkLineChange(lineID: lineID, mode: line.mode, revision: line.revision,
                                         strokeCount: line.strokeIDs.count, added: addedIDs,
                                         removed: removed, isNewLine: newLines.contains(lineID)))
        }
        return changes
    }

    /// 取走并清空该行自上次请求以来被擦掉的笔画。
    public func takeRemovedStrokeIDs(of lineID: String) -> [String] {
        guard let removed = linesByID[lineID]?.pendingRemovedIDs else { return [] }
        linesByID[lineID]?.pendingRemovedIDs = []
        return removed
    }

    /// 按该行当前状态拼一次请求，同时取走 removed_stroke_ids。
    public func makeUpload(lineID: String, trigger: CheckTrigger, latex: String? = nil, image: String? = nil,
                           context: UploadContext = UploadContext()) -> UploadPayload? {
        guard let line = linesByID[lineID], let region = region(of: lineID) else { return nil }
        return UploadPayload(mode: line.mode, lineID: lineID, revision: line.revision, trigger: trigger,
                             region: region, image: image, latex: latex,
                             strokes: strokes(in: lineID).map(\.payload),
                             removedStrokeIDs: takeRemovedStrokeIDs(of: lineID), context: context)
    }

    /// 演示重来一遍时清空。笔画和行的序号也从头开始。
    public func reset() {
        strokes = [:]
        linesByID = [:]
        lineOrder = []
        idsByKey = [:]
        nextStrokeNumber = 1
        nextLineNumber = 1
        openBlockLineID = nil
    }

    // MARK: 分行

    private func assignLine(for snapshot: InkStrokeSnapshot) -> (String, Bool) {
        if mode.isBlock {
            if let id = openBlockLineID, linesByID[id]?.mode == mode { return (id, false) }
            let id = createLine(band: snapshot.bounds)
            openBlockLineID = id
            return (id, true)
        }

        let center = snapshot.bounds.midY
        var best: (id: String, distance: Double)?
        for id in lineOrder {
            guard let line = linesByID[id], !line.mode.isBlock else { continue }
            let height = max(line.band.height, configuration.minimumLineHeight)
            let mid = line.band.midY
            let top = min(line.band.minY, mid - height / 2) - configuration.bandExpansion * height
            let bottom = max(line.band.maxY, mid + height / 2) + configuration.bandExpansion * height
            guard center >= top, center <= bottom else { continue }
            let distance = abs(center - mid)
            if best == nil || distance < best!.distance { best = (id, distance) }
        }
        if let best { return (best.id, false) }
        return (createLine(band: snapshot.bounds), true)
    }

    private func createLine(band: InkRect) -> String {
        let id = "L\(nextLineNumber)"
        nextLineNumber += 1
        linesByID[id] = InkLine(id: id, mode: mode, band: band, revision: 0, strokeIDs: [],
                                erasePasses: 0, pendingRemovedIDs: [], lastChangeWasRemoval: false)
        lineOrder.append(id)
        return id
    }

    private static func strokeOrder(_ a: String, _ b: String) -> Bool {
        (Int(a.dropFirst()) ?? 0) < (Int(b.dropFirst()) ?? 0)
    }
}

/// 比对用的键。坐标取到 0.01 pt，避免浮点尾数不同导致同一笔对不上。
private struct StrokeKey: Hashable {
    let date: Int64
    let x1: Int64, y1: Int64, x2: Int64, y2: Int64

    init(date: Double, bounds: InkRect) {
        self.date = Int64((date * 1_000_000).rounded())
        x1 = Int64((bounds.minX * 100).rounded())
        y1 = Int64((bounds.minY * 100).rounded())
        x2 = Int64((bounds.maxX * 100).rounded())
        y2 = Int64((bounds.maxY * 100).rounded())
    }

    init(_ snapshot: InkStrokeSnapshot) { self.init(date: snapshot.creationDate, bounds: snapshot.bounds) }
    init(_ stroke: InkStroke) { self.init(date: stroke.creationDate, bounds: stroke.bounds) }
}
