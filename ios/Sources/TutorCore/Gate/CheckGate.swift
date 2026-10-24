import Foundation

/// D1 的触发逻辑：抬笔停顿 700 ms 只识别和回显；批改要满足条件 a（能解析 + 项数达到预期 + 1.5 s 无新笔画）或条件 b（Pencil 双击）。
///
/// 输入三类事件：行变化（来自 `InkModel.update`）、识别结果、Pencil 双击；输出 `Action`，由调用方去发请求、画边框、弹气泡。
/// 所有方法都要在同一个线程（主线程）调用；计时器由 `GateScheduler` 提供，单测里换成虚拟时钟。
public final class CheckGate {
    public struct Configuration: Sendable {
        /// 抬笔停顿多久触发识别。
        public var recognizeDelay: Double = 0.7
        /// 多久无新笔画才允许自动批改。
        public var checkDelay: Double = 1.5

        public init() {}
    }

    public enum Action: Equatable, Sendable {
        /// 识别这一行（整行），结果交回 `recognized(_:)`。
        case recognize(lineID: String, revision: Int, trigger: CheckTrigger)
        /// 批改这一行。
        case check(lineID: String, revision: Int, latex: String, trigger: CheckTrigger)
        /// 几何模式双击：把这一块收成动态几何。
        case confirmGeometry(lineID: String, revision: Int)
        /// 双击后该行边框闪一下，让评委看出是笔触发的。
        case flashBorder(lineID: String)
        /// 在该行旁边弹气泡。
        case bubble(lineID: String, message: String)
    }

    public static let unclearLineMessage = "这一行没看清，点一下识别结果可以手动改"

    /// 每种模式在停顿、自动批改上的行为。双击的行为见 `doubleTap(lineID:)`。
    public struct ModePolicy: Sendable {
        public var recognizesOnPause: Bool
        public var autoChecks: Bool

        public static func `for`(_ mode: InkMode) -> ModePolicy {
            switch mode {
            // 函数模式不批改，只出图。
            case .function: return ModePolicy(recognizesOnPause: true, autoChecks: false)
            case .derivative, .matrix, .integral: return ModePolicy(recognizesOnPause: true, autoChecks: true)
            // 几何草图画到一半去识别没有意义，双击确认时才识别。
            case .geometry: return ModePolicy(recognizesOnPause: false, autoChecks: false)
            }
        }
    }

    private struct LineState {
        var mode: InkMode
        var revision: Int
        var strokeCount: Int
        var recognizeTimer: GateTimer?
        var checkTimer: GateTimer?
        /// 距上次变化已满 1.5 s。
        var checkWindowOpen = false
        /// 当前版本的识别结果；版本一变就清掉。
        var latex: String?
        var analysis: LineAnalysis?
        /// 已经为这个版本发出识别请求、还没回来。
        var requestedRevision: Int?
        /// 同一版本只批一次。
        var checkedRevision: Int?
        /// 双击时识别结果还没到，等结果到了立刻批改。
        var pendingDoubleTap = false

        init(mode: InkMode, revision: Int, strokeCount: Int) {
            self.mode = mode
            self.revision = revision
            self.strokeCount = strokeCount
        }
    }

    public var onAction: ((Action) -> Void)?
    /// 交给 LineAnalyzer 的上下文（第一幕的函数）。
    public var context = UploadContext()
    public let configuration: Configuration
    /// 最近一次有变化的行；Pencil 双击作用在这一行上。
    public private(set) var activeLineID: String?

    private let scheduler: GateScheduler
    private let analyzer: LineAnalyzer
    private var states: [String: LineState] = [:]

    public init(scheduler: GateScheduler = MainQueueScheduler(),
                analyzer: LineAnalyzer = PolynomialLineAnalyzer(),
                configuration: Configuration = Configuration()) {
        self.scheduler = scheduler
        self.analyzer = analyzer
        self.configuration = configuration
    }

    // MARK: 事件

    public func linesChanged(_ changes: [InkLineChange]) {
        changes.forEach(lineChanged)
    }

    /// 任何新笔画或擦除：该行版本号已由 InkModel 加 1，这里把两个计时都清零重来。
    public func lineChanged(_ change: InkLineChange) {
        var state = states[change.lineID] ?? LineState(mode: change.mode, revision: change.revision,
                                                       strokeCount: change.strokeCount)
        state.recognizeTimer?.cancel()
        state.checkTimer?.cancel()
        state.recognizeTimer = nil
        state.checkTimer = nil
        state.revision = change.revision
        state.strokeCount = change.strokeCount
        state.checkWindowOpen = false
        state.latex = nil
        state.analysis = nil
        state.pendingDoubleTap = false
        activeLineID = change.lineID

        if state.strokeCount > 0 {
            let id = change.lineID
            let revision = change.revision
            let policy = ModePolicy.for(state.mode)
            if policy.recognizesOnPause {
                state.recognizeTimer = scheduler.schedule(after: configuration.recognizeDelay) { [weak self] in
                    self?.recognizeTimerFired(lineID: id, revision: revision)
                }
            }
            if policy.autoChecks {
                state.checkTimer = scheduler.schedule(after: configuration.checkDelay) { [weak self] in
                    self?.checkTimerFired(lineID: id, revision: revision)
                }
            }
        }
        states[change.lineID] = state
    }

    /// 识别结果回来。版本号比当前小的直接丢弃，避免慢请求覆盖新结果。
    public func recognized(_ result: RecognitionResult) {
        guard var state = states[result.lineID], result.revision == state.revision else { return }
        if state.requestedRevision == result.revision { state.requestedRevision = nil }
        state.latex = result.latex
        state.analysis = analyzer.analyze(latex: result.latex, mode: state.mode, context: context)
        let runDoubleTap = state.pendingDoubleTap
        state.pendingDoubleTap = false
        states[result.lineID] = state
        if runDoubleTap {
            checkNow(lineID: result.lineID)
        } else {
            evaluateAutoCheck(lineID: result.lineID)
        }
    }

    /// 识别请求失败（网络、超时）。双击正在等这个结果时，按「没看清」处理。
    public func recognitionFailed(lineID: String, revision: Int) {
        guard var state = states[lineID], state.revision == revision else { return }
        state.requestedRevision = nil
        let wasWaiting = state.pendingDoubleTap
        state.pendingDoubleTap = false
        states[lineID] = state
        if wasWaiting { emit(.bubble(lineID: lineID, message: Self.unclearLineMessage)) }
    }

    /// 学生点识别回显手动改了 LaTeX。内容变了，允许同一版本再批一次。
    public func correctLatex(lineID: String, latex: String) {
        guard var state = states[lineID] else { return }
        if state.latex != latex { state.checkedRevision = nil }
        states[lineID] = state
        recognized(RecognitionResult(lineID: lineID, revision: state.revision, latex: latex, engine: "manual"))
    }

    /// P1 在 `UIPencilInteraction` 的双击回调里调用。作用在最近一次有变化的行上。
    public func pencilDoubleTapped() {
        guard let id = activeLineID else { return }
        doubleTap(lineID: id)
    }

    /// 双击的含义全模式统一为「确认」：函数模式立即识别并刷新图像；推导模式立即批改；几何模式立即收成动态几何。
    public func doubleTap(lineID: String) {
        emit(.flashBorder(lineID: lineID))
        guard var state = states[lineID], state.strokeCount > 0 else { return }
        let revision = state.revision
        switch state.mode {
        case .function:
            state.recognizeTimer?.cancel()
            state.recognizeTimer = nil
            state.requestedRevision = revision
            states[lineID] = state
            emit(.recognize(lineID: lineID, revision: revision, trigger: .doubleTap))
        case .geometry:
            emit(.confirmGeometry(lineID: lineID, revision: revision))
        case .derivative, .matrix, .integral:
            if state.latex != nil {
                checkNow(lineID: lineID)
                return
            }
            // 跳过等待：不等 700 ms，马上识别，结果回来就批改。
            state.pendingDoubleTap = true
            state.recognizeTimer?.cancel()
            state.recognizeTimer = nil
            let alreadyRequested = state.requestedRevision == revision
            state.requestedRevision = revision
            states[lineID] = state
            if !alreadyRequested {
                emit(.recognize(lineID: lineID, revision: revision, trigger: .doubleTap))
            }
        }
    }

    /// 演示重来一遍。
    public func reset() {
        for state in states.values {
            state.recognizeTimer?.cancel()
            state.checkTimer?.cancel()
        }
        states = [:]
        activeLineID = nil
    }

    // MARK: 查询（调试面板和单测用）

    public func latex(of lineID: String) -> String? { states[lineID]?.latex }
    public func analysis(of lineID: String) -> LineAnalysis? { states[lineID]?.analysis }
    public func checkedRevision(of lineID: String) -> Int? { states[lineID]?.checkedRevision }

    // MARK: 内部

    private func recognizeTimerFired(lineID: String, revision: Int) {
        guard var state = states[lineID], state.revision == revision else { return }
        state.recognizeTimer = nil
        guard state.requestedRevision != revision else {
            states[lineID] = state
            return
        }
        state.requestedRevision = revision
        states[lineID] = state
        emit(.recognize(lineID: lineID, revision: revision, trigger: .pause))
    }

    private func checkTimerFired(lineID: String, revision: Int) {
        guard var state = states[lineID], state.revision == revision else { return }
        state.checkTimer = nil
        state.checkWindowOpen = true
        states[lineID] = state
        evaluateAutoCheck(lineID: lineID)
    }

    /// 条件 a 的三项必须同时成立。识别结果比 1.5 s 晚到时，在结果到达时再判一次。
    private func evaluateAutoCheck(lineID: String) {
        guard var state = states[lineID],
              ModePolicy.for(state.mode).autoChecks,
              state.checkWindowOpen,
              state.checkedRevision != state.revision,
              let latex = state.latex,
              let analysis = state.analysis,
              analysis.parseable,
              let expected = analysis.expectedTermCount,
              analysis.termCount >= expected
        else { return }
        state.checkedRevision = state.revision
        states[lineID] = state
        emit(.check(lineID: lineID, revision: state.revision, latex: latex, trigger: .autoCheck))
    }

    /// 条件 b：跳过等待和项数判断。解析失败时不批改，弹气泡。
    private func checkNow(lineID: String) {
        guard var state = states[lineID], let latex = state.latex else { return }
        guard state.analysis?.parseable == true else {
            emit(.bubble(lineID: lineID, message: Self.unclearLineMessage))
            return
        }
        guard state.checkedRevision != state.revision else { return }
        state.checkedRevision = state.revision
        state.checkTimer?.cancel()
        state.checkTimer = nil
        states[lineID] = state
        emit(.check(lineID: lineID, revision: state.revision, latex: latex, trigger: .doubleTap))
    }

    private func emit(_ action: Action) {
        onAction?(action)
    }
}
