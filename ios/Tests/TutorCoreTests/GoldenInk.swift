import Foundation
@testable import TutorCore

/// 合成黄金路径的笔迹：每个字符占一格，按报告的写法拆成若干笔。笔画数与 replay/golden.replay.json 对得上。
enum GoldenInk {
    enum Kind {
        case normal, superscript, minus, equals, prime
    }

    struct Token {
        let text: String
        let strokes: Int
        let kind: Kind
    }

    static func t(_ text: String, _ strokes: Int, _ kind: Kind = .normal) -> Token {
        Token(text: text, strokes: strokes, kind: kind)
    }

    /// f(x)=x^3-5x：16 笔
    static let act1: [Token] = [t("f", 2), t("(", 1), t("x", 2), t(")", 1), t("=", 2, .equals),
                                t("x", 2), t("3", 1, .superscript), t("-", 1, .minus), t("5", 2), t("x", 2)]
    /// f'(x)=3x^2-3x：17 笔
    static let act2: [Token] = [t("f", 2), t("'", 1, .prime), t("(", 1), t("x", 2), t(")", 1), t("=", 2, .equals),
                                t("3", 1), t("x", 2), t("2", 1, .superscript), t("-", 1, .minus), t("3", 1), t("x", 2)]

    static let cell = 22.0
    static let superscriptCell = 14.0

    /// 按顺序排出每个字符的笔画。`startIndex` 让 creationDate 在整段录制里唯一。
    static func layout(_ tokens: [Token], x0: Double, midY: Double, startIndex: Int = 0) -> [[InkStrokeSnapshot]] {
        var x = x0
        var index = startIndex
        var result: [[InkStrokeSnapshot]] = []
        for token in tokens {
            let width = token.kind == .superscript ? superscriptCell : cell
            var glyph: [InkStrokeSnapshot] = []
            for k in 0..<token.strokes {
                let rect: InkRect
                switch token.kind {
                case .normal:
                    let pw = (width - 4) / Double(token.strokes)
                    rect = InkRect(minX: x + 2 + Double(k) * pw, minY: midY - 15, maxX: x + 2 + Double(k + 1) * pw, maxY: midY + 15)
                case .superscript:
                    rect = InkRect(minX: x + 1, minY: midY - 30, maxX: x + width - 1, maxY: midY - 14)
                case .minus:
                    rect = InkRect(minX: x + 3, minY: midY - 1.5, maxX: x + width - 3, maxY: midY + 1.5)
                case .equals:
                    let dy = k == 0 ? -5.0 : 5.0
                    rect = InkRect(minX: x + 3, minY: midY + dy - 1.5, maxX: x + width - 3, maxY: midY + dy + 1.5)
                case .prime:
                    rect = InkRect(minX: x + 8, minY: midY - 18, maxX: x + 12, maxY: midY - 8)
                }
                glyph.append(snapshot(rect, index: index))
                index += 1
            }
            result.append(glyph)
            x += width
        }
        return result
    }

    static func snapshot(_ rect: InkRect, index: Int) -> InkStrokeSnapshot {
        InkStrokeSnapshot(
            creationDate: 1000 + Double(index) * 0.25,
            bounds: rect,
            points: [InkStrokePoint(x: rect.minX, y: rect.minY, t: 0, force: 0.6),
                     InkStrokePoint(x: rect.maxX, y: rect.maxY, t: 0.1, force: 0.6)])
    }

    /// 第一幕 + 第二幕的完整录制：写 x^3-5x，擦 5 写 3；切推导，写 3x^2-（停顿 2 秒），写完 -3x，等批改；擦 -3x 写 -3。
    static func goldenRecording() -> InkRecording {
        var events: [InkRecording.Event] = []
        var time = 0.0
        func add(_ strokes: [InkStrokeSnapshot], mode: InkMode? = nil, gap: Double = 0.2) {
            for (i, s) in strokes.enumerated() {
                events.append(InkRecording.Event(t: time, mode: i == 0 ? mode : nil,
                                                 add: [InkRecording.RecordedStroke(s)]))
                time += gap
            }
        }
        func remove(_ strokes: [InkStrokeSnapshot], gap: Double = 0.15) {
            for s in strokes {
                events.append(InkRecording.Event(t: time, remove: [s.creationDate]))
                time += gap
            }
        }

        let line1 = layout(act1, x0: 40, midY: 150)
        add(line1.flatMap { $0 }, mode: .function)
        time += 2.5
        let five = line1[8]
        remove(five)
        time += 1.0
        let three = layout([t("3", 1)], x0: 40 + 7 * cell + superscriptCell, midY: 150, startIndex: 100)
        add(three.flatMap { $0 })
        time += 3.0

        let line2 = layout(act2, x0: 40, midY: 350, startIndex: 200)
        let throughMinus = line2[0...9].flatMap { $0 }
        add(throughMinus, mode: .derivative)
        time += 2.0
        add(line2[10...].flatMap { $0 })
        time += 3.0
        remove(line2[9...].flatMap { $0 })
        time += 1.0
        let fix = layout([t("-", 1, .minus), t("3", 1)], x0: 40 + 8 * cell + superscriptCell, midY: 350, startIndex: 300)
        add(fix.flatMap { $0 })
        time += 3.0
        events.append(InkRecording.Event(t: time))
        return InkRecording(events: events)
    }
}

/// 仓库根目录（测试读取 contracts/ 和 replay/）。
enum RepoPaths {
    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    static func contract(_ name: String) -> URL { root.appendingPathComponent("contracts").appendingPathComponent(name) }
    static var goldenReplay: URL { root.appendingPathComponent("replay").appendingPathComponent("golden.replay.json") }
}
