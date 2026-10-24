import Foundation

/// 从多项式 LaTeX 生成函数场景：每个数字系数一条滑条，`terms` 引用 `params`（A1 写法）。
/// 给假数据 Server 和离线出图用；正式的 `/function` 由 P4 的 MathEngine 出。
public enum FunctionSceneBuilder {
    public static func scene(latex: String, lineID: String? = nil, revision: Int? = nil) -> FunctionScene? {
        guard let parsed = PolynomialLatex.parse(latex) else { return nil }
        let terms = PolynomialLatex.combine(parsed)
        let names = ["a", "b", "c", "d", "e", "g", "h", "k"]
        var functionTerms: [FunctionTerm] = []
        var params: [FunctionParam] = []
        for (i, term) in terms.enumerated() {
            guard i < names.count else {
                functionTerms.append(FunctionTerm(coef: term.coef, pow: term.pow))
                continue
            }
            let value = abs(term.coef)
            let limit = max(5, value.rounded(.up))
            params.append(FunctionParam(name: names[i], value: value, min: -limit, max: limit))
            functionTerms.append(FunctionTerm(param: names[i], pow: term.pow, sign: term.coef < 0 ? -1 : 1))
        }
        return FunctionScene(lineID: lineID, revision: revision, latex: latex,
                             function: FunctionSpec(terms: functionTerms, params: params))
    }
}
