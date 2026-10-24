import XCTest
@testable import TutorCore

final class FunctionMathTests: XCTestCase {
    func testExtremaOfTheActTwoFunction() {
        let f = ResolvedFunction(terms: PolynomialLatex.parse("x^3-3x")!)
        XCTAssertEqual(f.extrema(in: -3...3), [
            Extremum(x: -1, y: 2, kind: .maximum),
            Extremum(x: 1, y: -2, kind: .minimum),
        ])
    }

    func testNoExtremaWhenLeadingCoefficientIsZeroOrInflectionOnly() {
        XCTAssertTrue(ResolvedFunction(terms: [Monomial(coef: -3, pow: 1)]).extrema(in: -3...3).isEmpty, "a = 0 时不标")
        XCTAssertTrue(ResolvedFunction(terms: [Monomial(coef: 1, pow: 3)]).extrema(in: -3...3).isEmpty, "x³ 在 0 处不变号")
        XCTAssertTrue(ResolvedFunction(terms: []).extrema(in: -3...3).isEmpty)
    }

    func testQuarticHasThreeExtrema() {
        let f = ResolvedFunction(terms: PolynomialLatex.parse("x^4-2x^2")!)
        XCTAssertEqual(f.extrema(in: -3...3).map(\.x), [-1, 0, 1])
        XCTAssertEqual(f.extrema(in: -3...3).map(\.kind), [.minimum, .maximum, .minimum])
    }

    func testSlidersDriveTheReferencedTerms() throws {
        let scene = try JSONDecoder().decode(FunctionScene.self, from: Data(contentsOf: RepoPaths.contract("scene.function.json")))
        XCTAssertEqual(scene.function.resolve(scene.function.initialValues).latex, "x^3-3x")
        XCTAssertEqual(scene.function.resolve(["a": 1, "b": 5]).latex, "x^3-5x")
        XCTAssertEqual(scene.function.resolve(["a": 0, "b": 3]).latex, "-3x")
    }

    func testLiteralTermsBindParamsInOrder() throws {
        let scene = try JSONDecoder().decode(FunctionScene.self,
                                             from: Data(contentsOf: RepoPaths.contract("scene.function.literal.json")))
        XCTAssertEqual(scene.function.parameterBinding, ["a": 0, "b": 1])
        XCTAssertEqual(scene.function.resolve(["a": 1, "b": 3]).latex, "x^3-3x", "沿用写死系数的符号")
    }

    func testDefaultViewportFitsTheExtrema() {
        let v = ResolvedFunction(terms: PolynomialLatex.parse("x^3-3x")!).defaultViewport()
        XCTAssertEqual(v, FunctionViewport(xMin: -3, xMax: 3, yMin: -5, yMax: 5))
    }

    func testSceneBuilderMakesOneSliderPerCoefficient() {
        let scene = FunctionSceneBuilder.scene(latex: "f(x)=x^3-5x", lineID: "L1", revision: 16)!
        XCTAssertEqual(scene.function.params.map(\.name), ["a", "b"])
        XCTAssertEqual(scene.function.params.map(\.value), [1, 5])
        XCTAssertEqual(scene.function.terms[1], FunctionTerm(param: "b", pow: 1, sign: -1))
        XCTAssertEqual(scene.function.resolve(["a": 1, "b": 3]).latex, "x^3-3x", "第一幕 b 滑条跳到 3")
    }
}

final class GeometryTests: XCTestCase {
    func testMedianFollowsTheMidpointWhenAVertexIsDragged() throws {
        let scene = try JSONDecoder().decode(GeometryScene.self, from: Data(contentsOf: RepoPaths.contract("scene.geometry.json")))
        var state = GeometryState(spec: scene.geometry)
        XCTAssertEqual(state.freePointIDs, ["A", "B", "C"])
        XCTAssertEqual(state.positions["M"], InkPoint(x: 260, y: 750))
        state.move("C", to: InkPoint(x: 500, y: 700))
        XCTAssertEqual(state.positions["M"], InkPoint(x: 310, y: 730))
        state.move("M", to: InkPoint(x: 0, y: 0))
        XCTAssertEqual(state.positions["M"], InkPoint(x: 310, y: 730), "派生点不能拖")
    }

    func testCentroidDependsOnMidpointsAcrossPasses() {
        let spec = GeometrySpec(
            points: [GeometryPoint(id: "A", x: 0, y: 0), GeometryPoint(id: "B", x: 6, y: 0),
                     GeometryPoint(id: "C", x: 0, y: 6), GeometryPoint(id: "G"), GeometryPoint(id: "M")],
            objects: [],
            relations: [GeometryRelation(type: "centroid", of: ["A", "M", "C"], point: "G"),
                        GeometryRelation(type: "midpoint", of: ["A", "B"], point: "M")])
        let state = GeometryState(spec: spec)
        XCTAssertEqual(state.positions["G"], InkPoint(x: 1, y: 2))
    }

    func testHitTestingPicksTheNearestFreePoint() throws {
        let scene = try JSONDecoder().decode(GeometryScene.self, from: Data(contentsOf: RepoPaths.contract("scene.geometry.json")))
        let state = GeometryState(spec: scene.geometry)
        XCTAssertEqual(state.freePoint(near: InkPoint(x: 125, y: 755), radius: 30), "B")
        XCTAssertNil(state.freePoint(near: InkPoint(x: 260, y: 750), radius: 10), "M 不可拖")
    }
}

final class ReplayTests: XCTestCase {
    func testGoldenScriptFollowsStrokeCountAndErasePasses() throws {
        let script = try ReplayScript.load(from: RepoPaths.goldenReplay)
        XCTAssertEqual(script.latex(lineID: "L1", erasePasses: 0, strokeCount: 16), "f(x)=x^3-5x")
        XCTAssertEqual(script.latex(lineID: "L1", erasePasses: 1, strokeCount: 14), "f(x)=x^3-x")
        XCTAssertEqual(script.latex(lineID: "L1", erasePasses: 1, strokeCount: 15), "f(x)=x^3-3x")
        XCTAssertEqual(script.latex(lineID: "L2", erasePasses: 0, strokeCount: 14), "f'(x)=3x^2")
        XCTAssertEqual(script.latex(lineID: "L2", erasePasses: 0, strokeCount: 0), "")
        XCTAssertNil(script.latex(lineID: "L9", erasePasses: 0, strokeCount: 3))
    }

    func testRecordingKeepsTheLatestResultPerStep() {
        var script = ReplayScript(lines: [:])
        script.record(lineID: "L1", erasePasses: 0, strokeCount: 5, latex: "f(x)")
        script.record(lineID: "L1", erasePasses: 0, strokeCount: 5, latex: "f(x)=")
        script.record(lineID: "L1", erasePasses: 1, strokeCount: 3, latex: "f")
        XCTAssertEqual(script.latex(lineID: "L1", erasePasses: 0, strokeCount: 9), "f(x)=")
        XCTAssertEqual(script.latex(lineID: "L1", erasePasses: 2, strokeCount: 9), "f")
    }

    func testReplayRecognizerUsesTheLineState() async throws {
        let script = try ReplayScript.load(from: RepoPaths.goldenReplay)
        let model = InkModel(mode: .derivative)
        model.update(with: GoldenInk.layout(GoldenInk.act2, x0: 40, midY: 350).flatMap { $0 })
        let upload = model.makeUpload(lineID: "L1", trigger: .pause)!
        var renamed = upload
        renamed.lineID = "L2"
        let result = try await ReplayRecognizer(script: script)
            .recognize(RecognitionRequest(upload: renamed, line: model.line("L1")!))
        XCTAssertEqual(result, RecognitionResult(lineID: "L2", revision: 1, latex: "f'(x)=3x^2-3x", engine: "replay", latencyMs: 0))
    }

    func testFallbackSwitchesToReplayWhenThePrimaryIsTooSlow() async throws {
        final class Slow: InkRecognizer {
            var engineName: String { "slow" }
            var needsImage: Bool { true }
            func recognize(_ request: RecognitionRequest) async throws -> RecognitionResult {
                try await Task.sleep(nanoseconds: 2_000_000_000)
                return RecognitionResult(lineID: "x", revision: 0, latex: "slow")
            }
        }
        let script = ReplayScript(lines: ["L1": [ReplayScript.Pass(erasePasses: 0, steps: [.init(minStrokes: 0, latex: "replayed")])]])
        let model = InkModel()
        model.update(with: [GoldenInk.snapshot(InkRect(x: 0, y: 0, width: 10, height: 30), index: 0)])
        let request = RecognitionRequest(upload: model.makeUpload(lineID: "L1", trigger: .pause)!, line: model.line("L1")!)
        let recognizer = FallbackRecognizer(primary: Slow(), fallback: ReplayRecognizer(script: script), timeout: 0.05)
        XCTAssertTrue(recognizer.needsImage)
        let result = try await recognizer.recognize(request)
        XCTAssertEqual(result.latex, "replayed")
    }
}

final class ContractTests: XCTestCase {
    private func load<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(contentsOf: RepoPaths.contract(name)))
    }

    func testUploadExampleFromTheReportDecodes() throws {
        let upload = try load(UploadPayload.self, "upload.check.json")
        XCTAssertEqual(upload.mode, .derivative)
        XCTAssertEqual(upload.lineID, "L2")
        XCTAssertEqual(upload.revision, 3)
        XCTAssertEqual(upload.trigger, .autoCheck)
        XCTAssertEqual(upload.removedStrokeIDs, ["s12", "s13"])
        XCTAssertEqual(upload.context.functionLatex, "x^3-3x")
        XCTAssertEqual(upload.strokes.first?.points.first, [318.0, 350.0, 1.20, 0.62])
        XCTAssertNil(upload.image)

        let recognize = try load(UploadPayload.self, "upload.recognize.json")
        XCTAssertEqual(recognize.trigger, .pause)
        XCTAssertNotNil(recognize.image)
        XCTAssertNil(recognize.latex)
    }

    func testUploadEncodesSnakeCaseKeys() throws {
        let upload = try load(UploadPayload.self, "upload.check.json")
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(upload)) as! [String: Any]
        XCTAssertEqual(Set(json.keys), ["mode", "line_id", "revision", "trigger", "region", "latex", "strokes",
                                         "removed_stroke_ids", "context"])
    }

    func testAnnotationExamplesDecode() throws {
        let direct = try load(Annotation.self, "annotation.direct.json")
        XCTAssertFalse(direct.ok)
        XCTAssertEqual(direct.feedbackMode, .direct)
        XCTAssertEqual(direct.errors.first?.expectedLatex, "-3")
        XCTAssertEqual(direct.errors.first?.rect, InkRect(minX: 318, minY: 336, maxX: 372, maxY: 380))
        XCTAssertEqual(direct.explanation, ExplanationTemplates.explanation(for: direct), "报告里的说明就是模板的输出")

        let ok = try load(Annotation.self, "annotation.ok.json")
        XCTAssertTrue(ok.ok)

        let socratic = try load(Annotation.self, "annotation.socratic.json")
        XCTAssertEqual(socratic.feedbackMode, .socratic)
        XCTAssertNil(socratic.errors.first?.expectedLatex, "socratic 模式不下发正确项")
    }

    func testRecognitionAndScenesDecode() throws {
        let recognition = try load(RecognitionResult.self, "recognition.json")
        XCTAssertEqual(recognition.revision, 3)
        _ = try load(FunctionScene.self, "scene.function.json")
        _ = try load(FunctionScene.self, "scene.function.literal.json")
        let geometry = try load(GeometryScene.self, "scene.geometry.json")
        XCTAssertEqual(geometry.geometry.relations.first?.type, "midpoint")
    }

    func testSSEParserReadsOneEventPerDataLine() {
        var parser = SSEParser()
        let lines = (SSEParser.encode("x 求导得 1") + SSEParser.encode("，所以") + SSEParser.done).split(separator: "\n", omittingEmptySubsequences: false)
        var events: [SSEEvent] = []
        for line in lines {
            if let e = parser.feed(line: String(line)) { events.append(e) }
        }
        XCTAssertEqual(events.map(\.data), ["x 求导得 1", "，所以", ""])
        XCTAssertTrue(events.last!.isDone)
        XCTAssertFalse(events[0].isDone)
    }
}
