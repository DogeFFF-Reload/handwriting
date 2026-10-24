import Foundation

/// 录下的一段书写过程：每次画布变化记一条事件（新增了哪些笔、擦掉了哪些笔）。
/// 用途：在没有 iPad 的时候回放给 `InkModel` / `CheckGate` 做单测和调试；P1 在真机上用 `InkRecorder` 录，导出 JSON。
public struct InkRecording: Codable, Equatable, Sendable {
    public struct RecordedStroke: Codable, Equatable, Sendable {
        public var creation: Double
        /// `[x1, y1, x2, y2]`
        public var bounds: [Double]
        /// 每项 `[x, y, t, force]`
        public var points: [[Double]]

        public init(creation: Double, bounds: [Double], points: [[Double]]) {
            self.creation = creation
            self.bounds = bounds
            self.points = points
        }

        public init(_ snapshot: InkStrokeSnapshot) {
            creation = snapshot.creationDate
            bounds = snapshot.bounds.bbox
            points = snapshot.points.map { [$0.x, $0.y, $0.t, $0.force] }
        }

        public var snapshot: InkStrokeSnapshot {
            InkStrokeSnapshot(
                creationDate: creation,
                bounds: InkRect(bbox: bounds) ?? InkRect(minX: 0, minY: 0, maxX: 0, maxY: 0),
                points: points.map { p in
                    InkStrokePoint(x: p[0], y: p[1], t: p.count > 2 ? p[2] : 0, force: p.count > 3 ? p[3] : 1)
                })
        }
    }

    public struct Event: Codable, Equatable, Sendable {
        /// 距录制开始的秒数。
        public var t: Double
        /// 这一刻的模式按钮，变了才记。
        public var mode: InkMode?
        public var add: [RecordedStroke]?
        /// 被擦掉的笔画的 creation。
        public var remove: [Double]?
        /// Pencil 双击。
        public var doubleTap: Bool?

        public init(t: Double, mode: InkMode? = nil, add: [RecordedStroke]? = nil, remove: [Double]? = nil,
                    doubleTap: Bool? = nil) {
            self.t = t
            self.mode = mode
            self.add = add
            self.remove = remove
            self.doubleTap = doubleTap
        }

        enum CodingKeys: String, CodingKey {
            case t, mode, add, remove
            case doubleTap = "double_tap"
        }
    }

    public var events: [Event]

    public init(events: [Event] = []) {
        self.events = events
    }

    /// 依次重放每条事件：先切模式，再把重建出的整张画布交给 `model.update(with:)`。
    /// `beforeEvent` 在改动模型之前调用（测试里在这里把虚拟时钟推进到事件时刻，让到期的计时器先按旧状态触发）；
    /// `onEvent` 拿到事件和这次的行变化，交给 `CheckGate`。
    public func replay(into model: InkModel, beforeEvent: (Event) -> Void = { _ in },
                       onEvent: (Event, [InkLineChange]) -> Void = { _, _ in }) {
        var canvas: [InkStrokeSnapshot] = []
        for event in events {
            beforeEvent(event)
            if let mode = event.mode { model.mode = mode }
            if let remove = event.remove {
                let gone = Set(remove)
                canvas.removeAll { gone.contains($0.creationDate) }
            }
            if let add = event.add { canvas.append(contentsOf: add.map(\.snapshot)) }
            let changes = (event.add != nil || event.remove != nil) ? model.update(with: canvas) : []
            onEvent(event, changes)
        }
    }
}

/// 真机上录制：每次画布回调把整张画布交进来，记下与上一次的差。
public final class InkRecorder {
    public private(set) var recording = InkRecording()
    private var start: Double?
    private var last: [Double: InkStrokeSnapshot] = [:]
    private var lastMode: InkMode?

    public init() {}

    public func record(_ snapshots: [InkStrokeSnapshot], mode: InkMode, at time: Double) {
        let t0 = start ?? time
        start = t0
        let current = Dictionary(snapshots.map { ($0.creationDate, $0) }, uniquingKeysWith: { a, _ in a })
        let added = snapshots.filter { last[$0.creationDate] == nil }
        let removed = last.keys.filter { current[$0] == nil }.sorted()
        last = current
        let modeChanged = mode != lastMode
        lastMode = mode
        guard !added.isEmpty || !removed.isEmpty || modeChanged else { return }
        recording.events.append(InkRecording.Event(
            t: time - t0,
            mode: modeChanged ? mode : nil,
            add: added.isEmpty ? nil : added.map(InkRecording.RecordedStroke.init),
            remove: removed.isEmpty ? nil : removed))
    }

    public func recordDoubleTap(at time: Double) {
        let t0 = start ?? time
        start = t0
        recording.events.append(InkRecording.Event(t: time - t0, doubleTap: true))
    }

    public func exportJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(recording)
    }
}
