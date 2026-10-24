import XCTest
@testable import ServerCore
import TutorCore

private let repoRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

/// 可控的假模型。
private struct MockLLM: CompletionClient {
    var reply: @Sendable () async throws -> String = { "" }
    var deltas: [String] = []
    var delay: Double = 0

    func complete(body: Data) async throws -> Data {
        if delay > 0 { try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
        let content = try await reply()
        return try JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": content]]]])
    }

    func stream(body: Data) -> AsyncThrowingStream<String, Error> {
        let deltas = self.deltas
        return AsyncThrowingStream { c in
            for d in deltas {
                let json = try! JSONSerialization.data(withJSONObject: ["choices": [["delta": ["content": d]]]])
                c.yield(String(decoding: json, as: UTF8.self))
            }
            c.yield("[DONE]")
            c.finish()
        }
    }
}

private func upload(_ latex: String?, mode: InkMode = .derivative, line: String = "L2", revision: Int = 3,
                    strokes: [StrokePayload] = [], removed: [String] = [], image: String? = nil) -> UploadPayload {
    UploadPayload(mode: mode, lineID: line, revision: revision, trigger: .autoCheck,
                  region: UploadRegion(x: 40, y: 320, w: 600, h: 140, scale: 2), image: image, latex: latex,
                  strokes: strokes, removedStrokeIDs: removed, context: UploadContext(functionLatex: "x^3-3x"))
}

/// f'(x)=3x^2-3x 的每个字符一笔，横向排开，最后三笔是 -、3、x。
private func lineStrokes() -> [StrokePayload] {
    "f'(x)=3x²-3x".enumerated().map { i, _ in
        let x = 40 + Double(i) * 20
        return StrokePayload(id: "s\(i + 1)", points: [[x, 340, 0, 0.5], [x + 14, 370, 0.1, 0.5]])
    }
}

final class DashScopeTests: XCTestCase {
    func testPromptsMatchTheBenchScript() throws {
        let url = repoRoot.appendingPathComponent("tools/recog-bench/prompts.json")
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        XCTAssertEqual(json["recognition"] as? String, DashScope.recognitionPrompt)
        let hints = json["mode_hints"] as! [String: String]
        for mode in InkMode.allCases {
            XCTAssertEqual(hints[mode.rawValue], DashScope.modeHint(mode), mode.rawValue)
        }
    }

    func testChatBodyTurnsThinkingOffAndCarriesTheImage() throws {
        let body = try DashScope.chatBody(model: "qwen3.8-flash",
                                          messages: DashScope.recognitionMessages(imageBase64: "AAA", mode: .derivative),
                                          stream: false, temperature: 0)
        let json = try JSONSerialization.jsonObject(with: body) as! [String: Any]
        XCTAssertEqual(json["model"] as? String, "qwen3.8-flash")
        XCTAssertEqual(json["enable_thinking"] as? Bool, false)
        XCTAssertEqual(json["stream"] as? Bool, false)
        let content = ((json["messages"] as! [[String: Any]])[0]["content"]) as! [[String: Any]]
        XCTAssertEqual((content[0]["image_url"] as! [String: String])["url"], "data:image/png;base64,AAA")
        XCTAssertTrue((content[1]["text"] as! String).hasSuffix(DashScope.modeHint(.derivative)))
    }

    func testParsesCompletionsAndStreamDeltas() throws {
        let data = try JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": "x^2"]]]])
        XCTAssertEqual(try DashScope.completionText(from: data), "x^2")
        XCTAssertThrowsError(try DashScope.completionText(from: Data("{}".utf8)))
        XCTAssertEqual(DashScope.streamDelta(fromData: #"{"choices":[{"delta":{"content":"求导"}}]}"#), "求导")
        XCTAssertNil(DashScope.streamDelta(fromData: #"{"choices":[{"delta":{}}]}"#))
        XCTAssertNil(DashScope.streamDelta(fromData: "[DONE]"))
    }

    func testCleanLatexMatchesTheBenchScript() {
        XCTAssertEqual(DashScope.cleanLatex("```latex\nf(x)=x^3-3x\n```"), "f(x)=x^3-3x")
        XCTAssertEqual(DashScope.cleanLatex("$f(x)=x^3$"), "f(x)=x^3")
        XCTAssertEqual(DashScope.cleanLatex("\\[ f'(x)=3x^2-3 \\]"), "f'(x)=3x^2-3")
        XCTAssertEqual(DashScope.cleanLatex("LaTeX: x^2。"), "x^2")
        XCTAssertEqual(DashScope.cleanLatex("   "), "")
    }
}

final class FakeCheckerTests: XCTestCase {
    func testGoldenWrongLineMatchesTheReportExample() {
        let a = FakeChecker().check(upload("f'(x)=3x^2-3x", strokes: lineStrokes()), feedbackMode: .direct)
        XCTAssertFalse(a.ok)
        XCTAssertEqual(a.feedbackMode, .direct)
        XCTAssertEqual(a.errors.map(\.kind), [.wrongTerm])
        XCTAssertEqual(a.errors.first?.wrongLatex, "-3x")
        XCTAssertEqual(a.errors.first?.expectedLatex, "-3")
        XCTAssertEqual(a.explanation, "x 求导得 1，所以 −3x 求导后是 −3。")
        let box = a.errors.first?.rect
        XCTAssertNotNil(box)
        XCTAssertGreaterThan(box!.minX, 40 + 8 * 20, "圈在行尾的 -3x 上")
    }

    func testCorrectedLinePasses() {
        let a = FakeChecker().check(upload("f'(x)=3x^2-3"), feedbackMode: .direct)
        XCTAssertTrue(a.ok)
        XCTAssertTrue(a.errors.isEmpty)
        XCTAssertNil(a.explanation)
    }

    func testMissingAndExtraTerms() {
        let missing = FakeChecker().check(upload("f'(x)=3x^2"), feedbackMode: .direct)
        XCTAssertEqual(missing.errors.map(\.kind), [.missingTerm])
        XCTAssertEqual(missing.errors.first?.expectedLatex, "-3")

        let extra = FakeChecker().check(upload("f'(x)=3x^2-3+5"), feedbackMode: .direct)
        XCTAssertEqual(extra.errors.map(\.kind), [.extraTerm])
        XCTAssertEqual(extra.errors.first?.wrongLatex, "+5")
        XCTAssertEqual(extra.explanation, "常数求导得 0，所以 +5 这一项应该去掉。")
    }

    func testSocraticModeHidesTheAnswer() {
        let a = FakeChecker().check(upload("f'(x)=3x^2-3x"), feedbackMode: .socratic)
        XCTAssertNil(a.errors.first?.expectedLatex)
        XCTAssertNil(a.explanation)
    }

    func testFunctionModeIsNeverChecked() {
        XCTAssertTrue(FakeChecker().check(upload("f(x)=x^3-3x", mode: .function), feedbackMode: .direct).ok)
    }

    func testFakeGeometryHasAMedianThroughTheMidpoint() {
        let scene = FakeScenes().geometryScene(upload(nil, mode: .geometry, line: "L3"))
        let state = GeometryState(spec: scene.geometry)
        let b = state.positions["B"]!, c = state.positions["C"]!
        XCTAssertEqual(state.positions["M"], InkPoint(x: (b.x + c.x) / 2, y: (b.y + c.y) / 2))
    }
}

final class ReplayStoreTests: XCTestCase {
    func testErasePassesComeFromRemovedStrokeIDs() async {
        let store = ReplayStore(mode: .auto, fileURL: nil)
        let p0 = await store.observe(upload(nil, line: "L1"))
        let p1 = await store.observe(upload(nil, line: "L1", removed: ["s9"]))
        let p2 = await store.observe(upload(nil, line: "L1", removed: ["s10"]))
        let p3 = await store.observe(upload(nil, line: "L1"))
        let p4 = await store.observe(upload(nil, line: "L1", removed: ["s11"]))
        XCTAssertEqual([p0, p1, p2, p3, p4], [0, 1, 1, 1, 2])
        await store.resetSession()
        let afterReset = await store.observe(upload(nil, line: "L1"))
        XCTAssertEqual(afterReset, 0)
    }

    func testReadsTheGoldenReplayFileAndRecordsNewResults() async throws {
        let golden = repoRoot.appendingPathComponent("replay/golden.replay.json")
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("replay-\(UUID().uuidString).json")
        try FileManager.default.copyItem(at: golden, to: temp)
        defer { try? FileManager.default.removeItem(at: temp) }

        let store = ReplayStore(mode: .record, fileURL: temp)
        let fromFile = await store.recognition(lineID: "L2", erasePasses: 0, strokeCount: 17)
        XCTAssertEqual(fromFile, "f'(x)=3x^2-3x")
        await store.recordRecognition(lineID: "L5", erasePasses: 0, strokeCount: 4, latex: "x^2")
        await store.recordHint("一句话", latex: "f'(x) = 3x^2 - 3x")

        let reloaded = ReplayStore(mode: .always, fileURL: temp)
        let recorded = await reloaded.recognition(lineID: "L5", erasePasses: 0, strokeCount: 6)
        XCTAssertEqual(recorded, "x^2")
        let hint = await reloaded.hint(forLatex: "f'(x)=3x^2-3x")
        XCTAssertEqual(hint, "一句话", "按归一化后的 LaTeX 取")
        let stillGolden = await reloaded.recognition(lineID: "L1", erasePasses: 1, strokeCount: 15)
        XCTAssertEqual(stillGolden, "f(x)=x^3-3x")
    }
}

final class TutorBackendTests: XCTestCase {
    private func config(_ mode: ReplayMode, timeout: Double = 3) -> ServerConfig {
        var c = ServerConfig(apiKey: "test", replayMode: mode, recognizeTimeout: timeout, charDelay: 0)
        c.replayFile = repoRoot.appendingPathComponent("replay/golden.replay.json").path
        return c
    }

    private func strokes(_ n: Int) -> [StrokePayload] {
        (0..<n).map { StrokePayload(id: "s\($0)", points: [[Double($0) * 10, 0, 0, 1]]) }
    }

    func testRecognizeCallsFlashAndCleansTheOutput() async throws {
        let backend = TutorBackend(config: config(.off), llm: MockLLM(reply: { "$f(x)=x^3-3x$" }))
        let result = try await backend.recognize(upload(nil, mode: .function, line: "L1", image: "AAA"))
        XCTAssertEqual(result.latex, "f(x)=x^3-3x")
        XCTAssertEqual(result.engine, "flash")
        XCTAssertEqual(result.lineID, "L1")
        XCTAssertEqual(result.revision, 3)
    }

    func testAutoModeFallsBackToReplayWhenFlashIsSlow() async throws {
        let backend = TutorBackend(config: config(.auto, timeout: 0.05), llm: MockLLM(reply: { "late" }, delay: 1))
        let result = try await backend.recognize(upload(nil, line: "L2", strokes: strokes(17), image: "AAA"))
        XCTAssertEqual(result.latex, "f'(x)=3x^2-3x")
        XCTAssertEqual(result.engine, "replay")
    }

    func testAlwaysModeNeverCallsTheModel() async throws {
        let backend = TutorBackend(config: config(.always), llm: MockLLM(reply: { XCTFail("不该调模型"); return "" }))
        let result = try await backend.recognize(upload(nil, line: "L1", strokes: strokes(16), image: "AAA"))
        XCTAssertEqual(result.latex, "f(x)=x^3-5x")
    }

    func testWithoutAModelEchoesTheClientLatex() async throws {
        var c = config(.off)
        c.apiKey = nil
        c.replayFile = nil
        let backend = TutorBackend(config: c, llm: nil)
        let result = try await backend.recognize(upload("f'(x)=0", line: "L9"))
        XCTAssertEqual(result.latex, "f'(x)=0")
        XCTAssertEqual(result.engine, "fake")
    }

    func testCheckRegistersAHintThatStreamsTheTemplateWithoutAModel() async throws {
        var c = config(.off)
        c.apiKey = nil
        let backend = TutorBackend(config: c, llm: nil)
        let annotation = await backend.check(upload("f'(x)=3x^2-3x"))
        let url = try XCTUnwrap(annotation.hintURL)
        XCTAssertTrue(url.hasPrefix("/hint/"))
        var chunks: [String] = []
        for try await chunk in backend.hintStream(id: String(url.dropFirst("/hint/".count))) { chunks.append(chunk) }
        XCTAssertGreaterThan(chunks.count, 5, "逐字推送")
        XCTAssertEqual(chunks.joined(), "x 求导得 1，所以 −3x 求导后是 −3。")
    }

    func testHintStreamsMaxDeltas() async throws {
        let backend = TutorBackend(config: config(.off), llm: MockLLM(deltas: ["x 的导数是 1，", "所以 −3x 变成 −3。"]))
        let annotation = await backend.check(upload("f'(x)=3x^2-3x"))
        let id = String(annotation.hintURL!.dropFirst("/hint/".count))
        var chunks: [String] = []
        for try await chunk in backend.hintStream(id: id) { chunks.append(chunk) }
        XCTAssertEqual(chunks, ["x 的导数是 1，", "所以 −3x 变成 −3。"])
    }

    func testCorrectLineHasNoHintAndUnknownHintIDExpires() async throws {
        let backend = TutorBackend(config: config(.off), llm: nil)
        let ok = await backend.check(upload("f'(x)=3x^2-3"))
        XCTAssertNil(ok.hintURL)
        var text = ""
        for try await chunk in backend.hintStream(id: "nope") { text += chunk }
        XCTAssertEqual(text, "这条提示已经过期了。")
    }

    func testFunctionSceneFromLatex() throws {
        let backend = TutorBackend(config: config(.off), llm: nil)
        let scene = try backend.functionScene(upload("f(x)=x^3-5x", mode: .function, line: "L1"))
        XCTAssertEqual(scene.function.params.map(\.value), [1, 5])
        XCTAssertThrowsError(try backend.functionScene(upload("\\sin x", mode: .function)))
    }
}
