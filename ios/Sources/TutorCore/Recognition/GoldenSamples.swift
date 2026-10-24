import Foundation

/// 报告「识别实测」里的 20 条样本。MathLabel 的排版检查、识别实测脚本、回放脚本都用这一份。
public struct RecognitionSample: Equatable, Sendable, Identifiable {
    public var id: String
    public var latex: String
    public var focus: String
    /// S01–S06：每条连写 3 遍都要对，该引擎才能当主路径。
    public var isGolden: Bool

    public init(id: String, latex: String, focus: String, isGolden: Bool = false) {
        self.id = id
        self.latex = latex
        self.focus = focus
        self.isGolden = isGolden
    }
}

public enum GoldenSamples {
    public static let all: [RecognitionSample] = [
        RecognitionSample(id: "S01", latex: "f(x)=x^3-5x", focus: "黄金路径：第一幕初始", isGolden: true),
        RecognitionSample(id: "S02", latex: "f(x)=x^3-3x", focus: "黄金路径：第一幕改后", isGolden: true),
        RecognitionSample(id: "S03", latex: "f'(x)=3x^2-3x", focus: "黄金路径：第二幕错误行", isGolden: true),
        RecognitionSample(id: "S04", latex: "f'(x)=3x^2-3", focus: "黄金路径：第二幕改正行", isGolden: true),
        RecognitionSample(id: "S05", latex: "f(x)=x^3-3x", focus: "擦除后重写（写 x^3-5x，擦掉 5 后写 3）", isGolden: true),
        RecognitionSample(id: "S06", latex: "f'(x)=3x^2-3", focus: "擦除后重写（写 3x^2-3x，擦掉 -3x 后写 -3）", isGolden: true),
        RecognitionSample(id: "S07", latex: "f(x)=x^3-3x", focus: "潦草写法"),
        RecognitionSample(id: "S08", latex: "f'(x)=3x^2-3x", focus: "潦草写法"),
        RecognitionSample(id: "S09", latex: "f'(x)=3x^2-3", focus: "字小、紧贴上一行"),
        RecognitionSample(id: "S10", latex: "f'(x)=3x^2-3x", focus: "换一位队友书写"),
        RecognitionSample(id: "S11", latex: "f(x)=2x^3+x^2-4x", focus: "三项多项式"),
        RecognitionSample(id: "S12", latex: "f(x)=-x^3+6x", focus: "首项负号"),
        RecognitionSample(id: "S13", latex: "f'(x)=6x^2-2x+1", focus: "含常数项"),
        RecognitionSample(id: "S14", latex: "f(x)=x^4-2x^2", focus: "四次幂"),
        RecognitionSample(id: "S15", latex: "f(x)=\\frac{1}{2}x^2", focus: "分数系数"),
        RecognitionSample(id: "S16", latex: "f'(x)=0", focus: "单个常数"),
        RecognitionSample(id: "S17", latex: "3x^2\\cdot 2", focus: "乘点"),
        RecognitionSample(id: "S18", latex: "\\begin{pmatrix}1&2\\\\3&4\\end{pmatrix}", focus: "加分：矩阵"),
        RecognitionSample(id: "S19", latex: "\\int x^2\\,dx=\\frac{x^3}{3}+C", focus: "加分：积分"),
        RecognitionSample(id: "S20", latex: "f(x)=x^3-3x", focus: "无横线的白底、斜着写"),
    ]
}
