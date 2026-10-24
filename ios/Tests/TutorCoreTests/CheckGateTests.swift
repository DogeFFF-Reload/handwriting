import XCTest
@testable import TutorCore

/// 第 20 小时交付标准：单测覆盖半行、写完、擦除、双击四种情况。
final class CheckGateTests: XCTestCase {
    private var scheduler: ManualScheduler!
    private var gate: CheckGate!
    private var actions: [CheckGate.Action] = []

    override func setUp() {
        super.setUp()
        scheduler = ManualScheduler()
        gate = CheckGate(scheduler: scheduler)
        gate.context = UploadContext(functionLatex: "x^3-3x")
        actions = []
        gate.onAction = { [unowned self] in self.actions.append($0) }
    }

    private func change(_ line: String = "L2", rev: Int, mode: InkMode = .derivative, strokes: Int = 10) {
        gate.lineChanged(InkLineChange(lineID: line, mode: mode, revision: rev, strokeCount: strokes,
                                       added: [], removed: [], isNewLine: false))
    }

    private func recognized(_ latex: String, line: String = "L2", rev: Int) {
        gate.recognized(RecognitionResult(lineID: line, revision: rev, latex: latex))
    }

    private var checks: [CheckGate.Action] {
        actions.filter { if case .check = $0 { return true } else { return false } }
    }

    // MARK: 停顿只识别

    func testPauseOf700msOnlyRecognizes() {
        change("L1", rev: 1, mode: .function)
        scheduler.advance(by: 0.69)
        XCTAssertTrue(actions.isEmpty)
        scheduler.advance(by: 0.02)
        XCTAssertEqual(actions, [.recognize(lineID: "L1", revision: 1, trigger: .pause)])
        recognized("f(x)=x^3-3x", line: "L1", rev: 1)
        scheduler.advance(by: 5)
        XCTAssertTrue(checks.isEmpty, "函数模式不批改")
    }

    // MARK: 半行

    func testHalfLineNeverAutoChecks() {
        // 学生写到「3x^2 -」时只有 1 项，预期 2 项，不会触发。
        change(rev: 14)
        scheduler.advance(by: 0.7)
        recognized("f'(x)=3x^2", rev: 14)
        scheduler.advance(by: 5)
        XCTAssertTrue(checks.isEmpty)
        XCTAssertEqual(gate.analysis(of: "L2"), LineAnalysis(parseable: true, termCount: 1, expectedTermCount: 2))
    }

    func testTrailingOperatorIsUnparseableAndDoesNotCheck() {
        change(rev: 14)
        scheduler.advance(by: 0.7)
        recognized("f'(x)=3x^2-", rev: 14)
        scheduler.advance(by: 5)
        XCTAssertTrue(checks.isEmpty)
    }

    // MARK: 写完

    func testCompleteLineChecksAfter1500msWithoutNewStrokes() {
        change(rev: 17)
        scheduler.advance(by: 0.7)
        recognized("f'(x)=3x^2-3x", rev: 17)
        scheduler.advance(by: 0.79)
        XCTAssertTrue(checks.isEmpty, "1.5 s 还没到")
        scheduler.advance(by: 0.02)
        XCTAssertEqual(checks, [.check(lineID: "L2", revision: 17, latex: "f'(x)=3x^2-3x", trigger: .autoCheck)])
        scheduler.advance(by: 5)
        XCTAssertEqual(checks.count, 1, "同一版本只批一次")
    }

    func testRecognitionArrivingAfter1500msChecksOnArrival() {
        change(rev: 17)
        scheduler.advance(by: 2.0)
        XCTAssertTrue(checks.isEmpty)
        recognized("f'(x)=3x^2-3x", rev: 17)
        XCTAssertEqual(checks, [.check(lineID: "L2", revision: 17, latex: "f'(x)=3x^2-3x", trigger: .autoCheck)])
    }

    func testUnknownExpectedTermCountWaitsForDoubleTap() {
        gate.context = UploadContext()
        change(rev: 17)
        scheduler.advance(by: 0.7)
        recognized("f'(x)=3x^2-3x", rev: 17)
        scheduler.advance(by: 5)
        XCTAssertTrue(checks.isEmpty)
    }

    // MARK: 擦除

    func testNewStrokeOrEraseResetsBothTimers() {
        change(rev: 16)
        scheduler.advance(by: 1.0)       // 0.7 时已为 16 发出识别
        change(rev: 17)                  // 1.0 时又有新笔画
        recognized("f'(x)=3x^2-3x", rev: 16)   // 慢请求回来，版本小，丢弃
        scheduler.advance(by: 1.2)       // 距 17 的变化 1.2 s
        XCTAssertTrue(checks.isEmpty)
        XCTAssertNil(gate.latex(of: "L2"), "过时结果不会写进当前版本")
        XCTAssertEqual(actions.last, .recognize(lineID: "L2", revision: 17, trigger: .pause))
        recognized("f'(x)=3x^2-3x", rev: 17)
        scheduler.advance(by: 0.3)
        XCTAssertEqual(checks, [.check(lineID: "L2", revision: 17, latex: "f'(x)=3x^2-3x", trigger: .autoCheck)])
    }

    func testEraseThenRewriteRecognizesTheWholeLineAndChecksAgain() {
        change(rev: 17)
        scheduler.advance(by: 0.7)
        recognized("f'(x)=3x^2-3x", rev: 17)
        scheduler.advance(by: 1.0)
        XCTAssertEqual(checks.count, 1)

        // 擦掉 -3x：擦除也算一次变化，700 ms 后整行重识别。
        change(rev: 18, strokes: 13)
        scheduler.advance(by: 0.7)
        XCTAssertEqual(actions.last, .recognize(lineID: "L2", revision: 18, trigger: .pause))
        recognized("f'(x)=3x^2", rev: 18)
        scheduler.advance(by: 2)
        XCTAssertEqual(checks.count, 1, "只剩 1 项，不批")

        change(rev: 19, strokes: 14)
        scheduler.advance(by: 0.2)
        change(rev: 20, strokes: 15)
        scheduler.advance(by: 0.7)
        recognized("f'(x)=3x^2-3", rev: 20)
        scheduler.advance(by: 0.8)
        XCTAssertEqual(checks.last, .check(lineID: "L2", revision: 20, latex: "f'(x)=3x^2-3", trigger: .autoCheck))
        XCTAssertEqual(checks.count, 2)
    }

    func testLineErasedToEmptyDoesNothing() {
        change(rev: 5, strokes: 0)
        scheduler.advance(by: 5)
        XCTAssertTrue(actions.isEmpty)
    }

    // MARK: 双击

    func testDoubleTapSkipsWaitingAndTermCount() {
        change(rev: 14)
        gate.pencilDoubleTapped()
        XCTAssertEqual(actions, [.flashBorder(lineID: "L2"), .recognize(lineID: "L2", revision: 14, trigger: .doubleTap)])
        scheduler.advance(by: 0.7)
        XCTAssertEqual(actions.count, 2, "已经在识别，700 ms 不再重复发")
        recognized("f'(x)=3x^2", rev: 14)
        XCTAssertEqual(checks, [.check(lineID: "L2", revision: 14, latex: "f'(x)=3x^2", trigger: .doubleTap)])
    }

    func testDoubleTapAfterRecognitionChecksImmediately() {
        change(rev: 17)
        scheduler.advance(by: 0.8)
        recognized("f'(x)=3x^2-3x", rev: 17)
        gate.pencilDoubleTapped()
        XCTAssertEqual(checks, [.check(lineID: "L2", revision: 17, latex: "f'(x)=3x^2-3x", trigger: .doubleTap)])
        scheduler.advance(by: 5)
        XCTAssertEqual(checks.count, 1, "双击批过，1.5 s 到了也不再批")
    }

    func testDoubleTapOnUnparseableLineShowsBubbleInsteadOfChecking() {
        change(rev: 9)
        scheduler.advance(by: 0.7)
        recognized("", rev: 9)
        gate.pencilDoubleTapped()
        XCTAssertTrue(checks.isEmpty)
        XCTAssertEqual(actions.last, .bubble(lineID: "L2", message: CheckGate.unclearLineMessage))
    }

    func testDoubleTapWhileRecognitionFailsShowsBubble() {
        change(rev: 9)
        gate.pencilDoubleTapped()
        gate.recognitionFailed(lineID: "L2", revision: 9)
        XCTAssertEqual(actions.last, .bubble(lineID: "L2", message: CheckGate.unclearLineMessage))
    }

    func testDoubleTapAfterAutoCheckDoesNotRecheckSameRevision() {
        change(rev: 17)
        scheduler.advance(by: 0.7)
        recognized("f'(x)=3x^2-3x", rev: 17)
        scheduler.advance(by: 1.0)
        gate.pencilDoubleTapped()
        XCTAssertEqual(checks.count, 1)
        XCTAssertEqual(actions.last, .flashBorder(lineID: "L2"))
    }

    func testDoubleTapInFunctionModeRefreshesImmediately() {
        change("L1", rev: 3, mode: .function)
        gate.pencilDoubleTapped()
        XCTAssertEqual(actions, [.flashBorder(lineID: "L1"), .recognize(lineID: "L1", revision: 3, trigger: .doubleTap)])
        scheduler.advance(by: 1)
        XCTAssertEqual(actions.count, 2, "双击已识别，停顿计时取消")
    }

    func testDoubleTapInGeometryModeConfirms() {
        change("L3", rev: 12, mode: .geometry)
        scheduler.advance(by: 5)
        XCTAssertTrue(actions.isEmpty, "几何草图停顿不识别")
        gate.pencilDoubleTapped()
        XCTAssertEqual(actions, [.flashBorder(lineID: "L3"), .confirmGeometry(lineID: "L3", revision: 12)])
    }

    func testManualCorrectionAllowsCheckingTheSameRevisionAgain() {
        change(rev: 17)
        scheduler.advance(by: 0.7)
        recognized("f'(x)=3x^2-3x", rev: 17)
        scheduler.advance(by: 1.0)
        gate.correctLatex(lineID: "L2", latex: "f'(x)=3x^2-3")
        XCTAssertEqual(checks.last, .check(lineID: "L2", revision: 17, latex: "f'(x)=3x^2-3", trigger: .autoCheck))
    }

    // MARK: 黄金路径整段回放

    /// InkModel + CheckGate + 回放识别器，按录制的时间推进虚拟时钟。
    func testGoldenRecordingTriggersExactlyTheExpectedChecks() throws {
        let script = try ReplayScript.load(from: RepoPaths.goldenReplay)
        let model = InkModel()
        gate.context = UploadContext()
        var echoes: [String] = []
        gate.onAction = { [unowned self] action in
            self.actions.append(action)
            guard case let .recognize(lineID, revision, _) = action, let line = model.line(lineID) else { return }
            let latex = script.latex(lineID: lineID, erasePasses: line.erasePasses, strokeCount: line.strokeIDs.count) ?? ""
            echoes.append(latex)
            if line.mode == .function, PolynomialLatex.parse(latex) != nil {
                self.gate.context = UploadContext(functionLatex: PolynomialLatex.rightHandSide(latex))
            }
            self.gate.recognized(RecognitionResult(lineID: lineID, revision: revision, latex: latex))
        }

        GoldenInk.goldenRecording().replay(into: model, beforeEvent: { event in
            self.scheduler.advance(by: max(0, event.t - self.scheduler.now))
        }, onEvent: { _, changes in
            self.gate.linesChanged(changes)
        })
        scheduler.advance(by: 5)

        XCTAssertEqual(checks.map { action -> String in
            guard case let .check(line, _, latex, trigger) = action else { return "" }
            return "\(line) \(latex) \(trigger.rawValue)"
        }, [
            "L2 f'(x)=3x^2-3x auto_check",
            "L2 f'(x)=3x^2-3 auto_check",
        ])
        XCTAssertTrue(echoes.contains("f(x)=x^3-5x"))
        XCTAssertTrue(echoes.contains("f(x)=x^3-3x"))
        XCTAssertTrue(echoes.contains("f'(x)=3x^2"), "写到 3x^2- 停顿时回显，但不批改")
        XCTAssertEqual(gate.context.functionLatex, "x^3-3x", "第一幕结束正好是 x^3-3x，第二幕直接接上")
    }
}
