import XCTest
@testable import TutorCore

final class PolynomialLatexTests: XCTestCase {
    func testParsesTheSamplePolynomials() {
        XCTAssertEqual(PolynomialLatex.parse("f(x)=x^3-5x"), [Monomial(coef: 1, pow: 3), Monomial(coef: -5, pow: 1)])
        XCTAssertEqual(PolynomialLatex.parse("f'(x)=3x^2-3"), [Monomial(coef: 3, pow: 2), Monomial(coef: -3, pow: 0)])
        XCTAssertEqual(PolynomialLatex.parse("f(x)=2x^3+x^2-4x")?.count, 3)
        XCTAssertEqual(PolynomialLatex.parse("f(x)=-x^3+6x"), [Monomial(coef: -1, pow: 3), Monomial(coef: 6, pow: 1)])
        XCTAssertEqual(PolynomialLatex.parse("f(x)=x^{4}-2x^{2}"), [Monomial(coef: 1, pow: 4), Monomial(coef: -2, pow: 2)])
        XCTAssertEqual(PolynomialLatex.parse("f(x)=\\frac{1}{2}x^2"), [Monomial(coef: 0.5, pow: 2)])
        XCTAssertEqual(PolynomialLatex.parse("f'(x)=0"), [Monomial(coef: 0, pow: 0)])
        XCTAssertEqual(PolynomialLatex.parse("3x^2\\cdot 2"), [Monomial(coef: 6, pow: 2)])
        XCTAssertEqual(PolynomialLatex.parse("f(x) = x^3 \u{2212} 3x"), [Monomial(coef: 1, pow: 3), Monomial(coef: -3, pow: 1)])
    }

    func testRejectsIncompleteOrUnsupportedInput() {
        XCTAssertNil(PolynomialLatex.parse("f'(x)="))
        XCTAssertNil(PolynomialLatex.parse("f'(x)=3x^2-"))
        XCTAssertNil(PolynomialLatex.parse("\\begin{pmatrix}1&2\\\\3&4\\end{pmatrix}"))
        XCTAssertNil(PolynomialLatex.parse("\\sin x"))
    }

    func testDerivativeAndFormatting() {
        let f = PolynomialLatex.parse("x^3-3x")!
        XCTAssertEqual(PolynomialLatex.format(PolynomialLatex.derivative(f)), "3x^2-3")
        XCTAssertEqual(PolynomialLatex.format(PolynomialLatex.derivative(PolynomialLatex.parse("5")!)), "0")
        XCTAssertEqual(PolynomialLatex.format(Monomial(coef: 0.5, pow: 2)), "\\frac{1}{2}x^2")
        XCTAssertEqual(PolynomialLatex.format(Monomial(coef: -1, pow: 1)), "-x")
    }
}

final class ExplanationTests: XCTestCase {
    func testGoldenPathExplanationMatchesTheReport() {
        let error = AnnotationError(kind: .wrongTerm, wrongLatex: "-3x", expectedLatex: "-3")
        XCTAssertEqual(ExplanationTemplates.explanation(for: error), "x 求导得 1，所以 −3x 求导后是 −3。")
    }

    /// contracts/error_codes.json 里每个码的样例说明都要和模板一字不差，P4 改码时这里会先报错。
    func testEveryErrorCodeHasATemplateMatchingItsExample() throws {
        struct Codes: Decodable {
            struct Code: Decodable {
                struct Example: Decodable {
                    let wrong_latex: String
                    let expected_latex: String
                }
                let kind: String
                let example: Example
                let explanation: String
            }
            let codes: [Code]
        }
        let codes = try JSONDecoder().decode(Codes.self, from: Data(contentsOf: RepoPaths.contract("error_codes.json")))
        XCTAssertEqual(Set(codes.codes.map(\.kind)), Set(ErrorKind.all.map(\.rawValue)))
        for code in codes.codes {
            let error = AnnotationError(kind: ErrorKind(rawValue: code.kind), wrongLatex: code.example.wrong_latex,
                                        expectedLatex: code.example.expected_latex)
            XCTAssertEqual(ExplanationTemplates.explanation(for: error), code.explanation, code.kind)
        }
    }

    func testOkOrSocraticAnnotationsGetNoTemplate() {
        XCTAssertNil(ExplanationTemplates.explanation(for: Annotation(lineID: "L2", revision: 1, ok: true)))
        let socratic = Annotation(lineID: "L2", revision: 1, ok: false, feedbackMode: .socratic,
                                  errors: [AnnotationError(kind: .wrongTerm, wrongLatex: "-3x")])
        XCTAssertNil(ExplanationTemplates.explanation(for: socratic))
    }

    func testLatexText() {
        XCTAssertEqual(LatexText.plain("3x^2-3"), "3x²\u{2212}3")
        XCTAssertEqual(LatexText.plain("\\frac{x^3}{3}+C"), "x³/3+C")
        XCTAssertEqual(LatexText.plain("x^{12}"), "x¹²")
        XCTAssertEqual(LatexText.plain("2\\cdot 3"), "2·3")
    }
}

final class TermLocatorTests: XCTestCase {
    private func line2Strokes() -> [InkStroke] {
        let model = InkModel(mode: .derivative)
        let glyphs = GoldenInk.layout(GoldenInk.act2, x0: 40, midY: 350)
        model.update(with: glyphs.flatMap { $0 })
        return model.strokes(in: "L1")
    }

    func testLocatesTheWrongTermAtTheEndOfTheLine() {
        let strokes = line2Strokes()
        let rect = TermLocator.locate(term: "-3x", in: "f'(x)=3x^2-3x", strokes: strokes)
        let expected = InkRect.union(of: strokes.suffix(4).map(\.bounds))!.insetBy(dx: -4, dy: -4)
        XCTAssertEqual(rect, expected, "圈住 -、3、x 这四笔，不含上标 2")
    }

    func testOnlyMatchesOnTermBoundaries() {
        // 3x 也出现在 3x^2 里，但那里后面跟的是上标，不是项边界。
        let span = TermLocator.fractionSpan(of: "3x", in: "f'(x)=3x^2-3x")
        XCTAssertNotNil(span)
        XCTAssertGreaterThan(span!.lowerBound, 0.8)
        XCTAssertNil(TermLocator.fractionSpan(of: "5x", in: "f'(x)=3x^2-3x"))
    }

    func testCompletingAnAnnotationFillsBBoxAndExplanation() {
        let strokes = line2Strokes()
        let raw = Annotation(lineID: "L2", revision: 3, ok: false,
                             errors: [AnnotationError(kind: .wrongTerm, wrongLatex: "-3x", expectedLatex: "-3")],
                             hintURL: "/hint/1")
        let done = InkSession.complete(raw, latex: "f'(x)=3x^2-3x", strokes: strokes)
        XCTAssertNotNil(done.errors[0].bbox)
        XCTAssertEqual(done.explanation, "x 求导得 1，所以 −3x 求导后是 −3。")

        let given = Annotation(lineID: "L2", revision: 3, ok: false,
                               errors: [AnnotationError(kind: .wrongTerm, wrongLatex: "-3x", expectedLatex: "-3",
                                                        bbox: [1, 2, 3, 4])],
                               explanation: "自定义")
        let kept = InkSession.complete(given, latex: "f'(x)=3x^2-3x", strokes: strokes)
        XCTAssertEqual(kept.errors[0].bbox, [1, 2, 3, 4], "MathEngine 给了 bbox 就不动")
        XCTAssertEqual(kept.explanation, "自定义")
    }
}

final class LatexNormalizerTests: XCTestCase {
    func testTheFourRulesFromTheReport() {
        XCTAssertTrue(LatexNormalizer.equivalent("f(x) = x^3 - 3x", "f(x)=x^3-3x"), "去掉空格")
        XCTAssertTrue(LatexNormalizer.equivalent("3x^2\\cdot 2", "3x^2\\times2"), "\\cdot 与 \\times 相同")
        XCTAssertTrue(LatexNormalizer.equivalent("3x^2\\cdot 2", "3x^2 2"), "与省略乘号相同")
        XCTAssertTrue(LatexNormalizer.equivalent("3x^{2}-3", "3x^2-3"), "^{2} 与 ^2 相同")
        XCTAssertTrue(LatexNormalizer.equivalent("x^3\u{2212}3x", "x^3-3x"), "− 与 - 相同")
        XCTAssertTrue(LatexNormalizer.equivalent("x^3\u{FF0D}3x", "x^3-3x"), "全角减号与 - 相同")
        XCTAssertTrue(LatexNormalizer.equivalent("\\int x^2\\,dx", "\\int x^2 dx"))
        XCTAssertFalse(LatexNormalizer.equivalent("x^{12}", "x^12"), "多位指数的花括号不能拆")
        XCTAssertFalse(LatexNormalizer.equivalent("3x^2-3x", "3x^2-3"))
    }
}
