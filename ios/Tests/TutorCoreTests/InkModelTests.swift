import XCTest
@testable import TutorCore

final class InkModelTests: XCTestCase {
    private func stroke(_ index: Int, x: Double, y: Double, w: Double = 16, h: Double = 30) -> InkStrokeSnapshot {
        GoldenInk.snapshot(InkRect(x: x, y: y, width: w, height: h), index: index)
    }

    func testAssignsIncrementingIDsAndIgnoresUnchangedDrawing() {
        let model = InkModel()
        let a = stroke(0, x: 40, y: 100)
        let b = stroke(1, x: 60, y: 100)
        let first = model.update(with: [a, b])
        XCTAssertEqual(first.map(\.added), [["s1", "s2"]])
        XCTAssertEqual(first.first?.isNewLine, true)
        XCTAssertEqual(first.first?.revision, 1)
        XCTAssertTrue(model.update(with: [a, b]).isEmpty, "画布没变就没有变化")
    }

    func testStrokesOnSameBandShareALineAndFarStrokesStartANewOne() {
        let model = InkModel()
        model.update(with: [stroke(0, x: 40, y: 100)])
        model.update(with: [stroke(0, x: 40, y: 100), stroke(1, x: 60, y: 104)])
        let changes = model.update(with: [stroke(0, x: 40, y: 100), stroke(1, x: 60, y: 104), stroke(2, x: 40, y: 300)])
        XCTAssertEqual(model.lines.map(\.id), ["L1", "L2"])
        XCTAssertEqual(model.line("L1")?.strokeIDs, ["s1", "s2"])
        XCTAssertEqual(model.line("L1")?.revision, 2)
        XCTAssertEqual(changes.map(\.lineID), ["L2"])
    }

    func testSuperscriptWithinExpandedBandJoinsTheLine() {
        let model = InkModel()
        // 行带 100–130，高 30，上下各外扩 9：上标中心 92 落在带内。
        let base = stroke(0, x: 40, y: 100)
        let sup = stroke(1, x: 60, y: 84, w: 10, h: 16)
        model.update(with: [base, sup])
        XCTAssertEqual(model.lines.count, 1)
        // 加上标后行带变成 84–130，外扩后上沿约 70；中心 48 的一笔另起一行。
        let far = stroke(2, x: 80, y: 40, w: 10, h: 16)
        model.update(with: [base, sup, far])
        XCTAssertEqual(model.lines.count, 2)
    }

    func testOverlappingBandsPickTheNearestLine() {
        var config = InkModel.Configuration()
        config.bandExpansion = 1.0
        let model = InkModel(configuration: config)
        let l1 = stroke(0, x: 40, y: 100)  // 带 70–160，中心 115
        let l2 = stroke(1, x: 40, y: 180)  // 中心 195 不在 L1 带内 → L2，带 150–240
        model.update(with: [l1, l2])
        XCTAssertEqual(model.lines.count, 2)
        // 中心 158：落在两条带的重叠区，离 L2 更近。
        let nearL2 = stroke(2, x: 80, y: 156, w: 10, h: 4)
        model.update(with: [l1, l2, nearL2])
        XCTAssertEqual(model.line("L2")?.strokeIDs, ["s2", "s3"])
    }

    func testRemovalBumpsRevisionAndIsReportedOnce() {
        let model = InkModel()
        let a = stroke(0, x: 40, y: 100)
        let b = stroke(1, x: 60, y: 100)
        model.update(with: [a, b])
        let changes = model.update(with: [a])
        XCTAssertEqual(changes.first?.removed, ["s2"])
        XCTAssertEqual(changes.first?.revision, 2)
        XCTAssertEqual(changes.first?.strokeCount, 1)

        let upload = model.makeUpload(lineID: "L1", trigger: .pause)
        XCTAssertEqual(upload?.removedStrokeIDs, ["s2"])
        XCTAssertEqual(upload?.strokes.map(\.id), ["s1"])
        XCTAssertEqual(upload?.revision, 2)
        XCTAssertEqual(model.makeUpload(lineID: "L1", trigger: .pause)?.removedStrokeIDs, [], "取走后清空")
    }

    func testLineIDsAreNeverReused() {
        let model = InkModel()
        let a = stroke(0, x: 40, y: 100)
        model.update(with: [a])
        model.update(with: [])
        XCTAssertEqual(model.line("L1")?.isEmpty, true)
        model.update(with: [stroke(1, x: 40, y: 400)])
        XCTAssertEqual(model.lines.map(\.id), ["L1", "L2"])
        // 在原来 L1 的位置重写，回到 L1，版本号接着加。
        model.update(with: [stroke(1, x: 40, y: 400), stroke(2, x: 40, y: 102)])
        XCTAssertEqual(model.line("L1")?.strokeIDs, ["s3"])
        XCTAssertEqual(model.line("L1")?.revision, 3)
    }

    func testGeometryModeKeepsTheWholeBlockAsOneLine() {
        let model = InkModel(mode: .geometry)
        let a = stroke(0, x: 100, y: 500, w: 200, h: 4)
        let b = stroke(1, x: 100, y: 700, w: 4, h: 200)
        model.update(with: [a, b])
        XCTAssertEqual(model.lines.count, 1)
        XCTAssertEqual(model.line("L1")?.mode, .geometry)

        model.mode = .derivative
        model.update(with: [a, b, stroke(2, x: 40, y: 100)])
        model.mode = .geometry
        model.update(with: [a, b, stroke(2, x: 40, y: 100), stroke(3, x: 400, y: 900)])
        XCTAssertEqual(model.lines.map(\.id), ["L1", "L2", "L3"], "切走再切回几何，另起一块")
    }

    func testConsecutiveRemovalsCountAsOneErasePass() {
        let model = InkModel()
        let s = (0..<4).map { stroke($0, x: 40 + Double($0) * 20, y: 100) }
        model.update(with: s)
        model.update(with: Array(s[0..<3]))
        model.update(with: Array(s[0..<2]))
        XCTAssertEqual(model.line("L1")?.erasePasses, 1)
        model.update(with: Array(s[0..<2]) + [stroke(9, x: 200, y: 100)])
        model.update(with: Array(s[0..<2]))
        XCTAssertEqual(model.line("L1")?.erasePasses, 2)
    }

    func testRegionPadsTheStrokeBounds() {
        let model = InkModel()
        model.update(with: [stroke(0, x: 40, y: 100, w: 100, h: 30)])
        let region = model.region(of: "L1")
        XCTAssertEqual(region, UploadRegion(x: 28, y: 88, w: 124, h: 54, scale: 2))
    }

    /// 第 20 小时交付标准：用录下的笔画回放能正确分行。
    func testGoldenRecordingGroupsLinesCorrectly() {
        let model = InkModel()
        GoldenInk.goldenRecording().replay(into: model)
        XCTAssertEqual(model.lines.map(\.id), ["L1", "L2"])
        XCTAssertEqual(model.line("L1")?.mode, .function)
        XCTAssertEqual(model.line("L2")?.mode, .derivative)
        XCTAssertEqual(model.line("L1")?.strokeIDs.count, 15)
        XCTAssertEqual(model.line("L2")?.strokeIDs.count, 15)
        XCTAssertEqual(model.line("L1")?.erasePasses, 1)
        XCTAssertEqual(model.line("L2")?.erasePasses, 1)
    }

    func testRecorderRoundTripsThroughJSON() throws {
        let recorder = InkRecorder()
        let a = stroke(0, x: 40, y: 100)
        let b = stroke(1, x: 60, y: 100)
        recorder.record([a], mode: .function, at: 10)
        recorder.record([a, b], mode: .function, at: 10.4)
        recorder.record([b], mode: .function, at: 11)
        let decoded = try JSONDecoder().decode(InkRecording.self, from: recorder.exportJSON())
        XCTAssertEqual(decoded.events.count, 3)
        XCTAssertEqual(decoded.events[0].mode, .function)
        XCTAssertEqual(decoded.events[2].remove, [a.creationDate])

        let model = InkModel()
        decoded.replay(into: model)
        XCTAssertEqual(model.line("L1")?.strokeIDs, ["s2"])
    }
}
