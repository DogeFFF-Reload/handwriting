import Foundation
import Dispatch

/// 计时器抽象。App 里用主队列；单测里用 `ManualScheduler` 手动推进虚拟时间，测 700 ms / 1.5 s 不用真等。
public protocol GateScheduler: AnyObject {
    /// 单调递增的秒数。
    var now: Double { get }
    @discardableResult
    func schedule(after delay: Double, _ action: @escaping () -> Void) -> GateTimer
}

public final class GateTimer {
    private var onCancel: (() -> Void)?

    public init(onCancel: @escaping () -> Void) {
        self.onCancel = onCancel
    }

    public func cancel() {
        onCancel?()
        onCancel = nil
    }
}

/// 在主队列上计时。`CheckGate` 的所有回调都在主线程发出。
public final class MainQueueScheduler: GateScheduler {
    public init() {}

    public var now: Double { ProcessInfo.processInfo.systemUptime }

    @discardableResult
    public func schedule(after delay: Double, _ action: @escaping () -> Void) -> GateTimer {
        let item = DispatchWorkItem(block: action)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        return GateTimer { item.cancel() }
    }
}

/// 单测用的虚拟时钟。
public final class ManualScheduler: GateScheduler {
    private struct Item {
        let id: Int
        let fireAt: Double
        let action: () -> Void
    }

    public private(set) var now: Double = 0
    private var items: [Item] = []
    private var nextID = 0

    public init() {}

    @discardableResult
    public func schedule(after delay: Double, _ action: @escaping () -> Void) -> GateTimer {
        let id = nextID
        nextID += 1
        items.append(Item(id: id, fireAt: now + delay, action: action))
        return GateTimer { [weak self] in self?.items.removeAll { $0.id == id } }
    }

    /// 推进时间，按到期顺序执行其间到期的任务（任务里新排的任务如果也在区间内，同样会执行）。
    public func advance(by seconds: Double) {
        let target = now + seconds
        while let next = items.filter({ $0.fireAt <= target + 1e-9 }).min(by: { ($0.fireAt, $0.id) < ($1.fireAt, $1.id) }) {
            items.removeAll { $0.id == next.id }
            now = max(now, next.fireAt)
            next.action()
        }
        now = target
    }

    public var pendingCount: Int { items.count }
}
