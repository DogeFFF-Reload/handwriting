import Foundation
import TutorCore

/// 第 2 小时上线的假数据：P1、P2 不等 P4 就能联调。正式的 /check、/function、/geometry 由 P4 的 MathEngine 替换
/// （实现 `Checking`、`SceneMaking` 两个协议，在 TutorServer 的 configure 里换掉即可）。
public protocol Checking: Sendable {
    func check(_ upload: UploadPayload, feedbackMode: FeedbackMode) -> Annotation
}

public protocol SceneMaking: Sendable {
    func functionScene(_ upload: UploadPayload) -> FunctionScene?
    func geometryScene(_ upload: UploadPayload) -> GeometryScene
}

public struct FakeChecker: Checking {
    public init() {}

    /// 只认多项式求导：按项比对，配不上的学生项和正确项按顺序两两配成 wrong_term，多出来的算 extra_term / missing_term。
    /// 错误码细分（wrong_coefficient、wrong_power…）是 MathEngine 的事，假数据只出黄金路径用到的那种。
    public func check(_ upload: UploadPayload, feedbackMode: FeedbackMode) -> Annotation {
        var annotation = Annotation(lineID: upload.lineID, revision: upload.revision, ok: true, feedbackMode: feedbackMode)
        guard upload.mode == .derivative else { return annotation }
        guard let latex = upload.latex, let written = PolynomialLatex.parse(latex),
              let function = upload.context.functionLatex.flatMap(PolynomialLatex.parse)
        else {
            annotation.ok = false
            annotation.explanation = "这一行没看清，点一下识别结果可以手动改"
            return annotation
        }

        var expected = PolynomialLatex.derivative(function)
        var unmatched: [(index: Int, term: Monomial)] = []
        for (i, term) in written.enumerated() {
            if let j = expected.firstIndex(where: { $0.pow == term.pow && abs($0.coef - term.coef) < 1e-9 }) {
                expected.remove(at: j)
            } else if !(term.coef == 0 && written.count == 1 && expected.isEmpty) {
                unmatched.append((i, term))
            }
        }

        var errors: [AnnotationError] = []
        for (k, item) in unmatched.enumerated() {
            let wrong = PolynomialLatex.format(item.term, leading: item.index == 0)
            if k < expected.count {
                errors.append(AnnotationError(kind: .wrongTerm, wrongLatex: wrong,
                                              expectedLatex: PolynomialLatex.format(expected[k])))
            } else {
                errors.append(AnnotationError(kind: .extraTerm, wrongLatex: wrong, expectedLatex: ""))
            }
        }
        for missing in expected.dropFirst(unmatched.count) {
            errors.append(AnnotationError(kind: .missingTerm, wrongLatex: "", expectedLatex: PolynomialLatex.format(missing)))
        }

        annotation.ok = errors.isEmpty
        let strokes = upload.strokes.compactMap { Self.stroke(from: $0, lineID: upload.lineID) }
        annotation.errors = errors
        annotation = Self.locate(annotation, latex: latex, strokes: strokes)
        if feedbackMode == .direct {
            annotation.explanation = ExplanationTemplates.explanation(for: annotation)
        } else {
            for i in annotation.errors.indices { annotation.errors[i].expectedLatex = nil }
        }
        return annotation
    }

    static func locate(_ annotation: Annotation, latex: String, strokes: [InkStroke]) -> Annotation {
        var result = annotation
        for i in result.errors.indices {
            let e = result.errors[i]
            let rect = e.kind == .missingTerm
                ? TermLocator.endOfLine(strokes: strokes)
                : TermLocator.locate(term: e.wrongLatex ?? "", in: latex, strokes: strokes)
            result.errors[i].bbox = rect?.bbox
        }
        return result
    }

    static func stroke(from payload: StrokePayload, lineID: String) -> InkStroke? {
        let points = payload.points.compactMap { p -> InkStrokePoint? in
            guard p.count >= 2 else { return nil }
            return InkStrokePoint(x: p[0], y: p[1], t: p.count > 2 ? p[2] : 0, force: p.count > 3 ? p[3] : 1)
        }
        guard let bounds = InkRect.bounding(points.map { InkPoint(x: $0.x, y: $0.y) }) else { return nil }
        return InkStroke(id: payload.id, lineID: lineID, creationDate: 0, bounds: bounds, points: points)
    }
}

public struct FakeScenes: SceneMaking {
    public init() {}

    public func functionScene(_ upload: UploadPayload) -> FunctionScene? {
        guard let latex = upload.latex else { return nil }
        return FunctionSceneBuilder.scene(latex: latex, lineID: upload.lineID, revision: upload.revision)
    }

    /// 几何识别（A5 待定）之前：不管画了什么，都在草图所在区域摆一个带中线的三角形。
    public func geometryScene(_ upload: UploadPayload) -> GeometryScene {
        let r = upload.region
        let x = r.x, y = r.y, w = max(r.w, 200), h = max(r.h, 160)
        return GeometryScene(lineID: upload.lineID, revision: upload.revision, geometry: GeometrySpec(
            points: [GeometryPoint(id: "A", x: x + w * 0.45, y: y + h * 0.1),
                     GeometryPoint(id: "B", x: x + w * 0.1, y: y + h * 0.9),
                     GeometryPoint(id: "C", x: x + w * 0.9, y: y + h * 0.85),
                     GeometryPoint(id: "M")],
            objects: [GeometryObject(type: "segment", id: "AB", points: ["A", "B"]),
                      GeometryObject(type: "segment", id: "BC", points: ["B", "C"]),
                      GeometryObject(type: "segment", id: "CA", points: ["C", "A"]),
                      GeometryObject(type: "segment", id: "AM", points: ["A", "M"], role: "median")],
            relations: [GeometryRelation(type: "midpoint", of: ["B", "C"], point: "M")]))
    }
}
