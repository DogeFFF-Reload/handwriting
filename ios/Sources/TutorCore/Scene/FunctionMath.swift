import Foundation

public struct Extremum: Equatable, Sendable {
    public enum Kind: String, Sendable {
        case maximum
        case minimum
    }

    public var x: Double
    public var y: Double
    public var kind: Kind

    public init(x: Double, y: Double, kind: Kind) {
        self.x = x
        self.y = y
        self.kind = kind
    }
}

/// 代入滑条当前值后的多项式。FunctionPlotView 每次拖动都重算，极值点跟着动。
public struct ResolvedFunction: Equatable, Sendable {
    public var terms: [Monomial]

    public init(terms: [Monomial]) {
        self.terms = PolynomialLatex.combine(terms)
    }

    public func value(at x: Double) -> Double {
        terms.reduce(0) { $0 + $1.coef * Self.power(x, $1.pow) }
    }

    public var derivative: ResolvedFunction { ResolvedFunction(terms: PolynomialLatex.derivative(terms)) }

    public func slope(at x: Double) -> Double { derivative.value(at: x) }

    public var latex: String { PolynomialLatex.format(terms) }

    /// 区间内的极值点：f' 变号的地方。f' 只碰到 0 不变号（如 x³ 在 0 处）不算；a = 0 退化成直线时没有极值点。
    public func extrema(in range: ClosedRange<Double>, samples: Int = 1200) -> [Extremum] {
        let d = derivative
        guard !d.terms.isEmpty else { return [] }
        let step = (range.upperBound - range.lowerBound) / Double(samples)
        var result: [Extremum] = []
        var x0 = range.lowerBound + step / 2
        var v0 = d.value(at: x0)
        for i in 1..<samples {
            let x1 = range.lowerBound + (Double(i) + 0.5) * step
            let v1 = d.value(at: x1)
            if v0 != 0, v1 != 0, (v0 < 0) != (v1 < 0) {
                let root = tidy(bisect(d, x0, x1))
                result.append(Extremum(x: root, y: tidy(value(at: root)), kind: v0 > 0 ? .maximum : .minimum))
            } else if v1 == 0, i + 1 < samples {
                // 恰好落在采样点上：看两侧是否变号。
                let x2 = range.lowerBound + (Double(i) + 1.5) * step
                let v2 = d.value(at: x2)
                if v0 != 0, v2 != 0, (v0 < 0) != (v2 < 0) {
                    result.append(Extremum(x: tidy(x1), y: tidy(value(at: x1)), kind: v0 > 0 ? .maximum : .minimum))
                }
            }
            x0 = x1
            if v1 != 0 { v0 = v1 }
        }
        return result
    }

    /// 过 (x, f(x)) 的切线：y = slope · (t − x) + f(x)。
    public func tangent(at x: Double) -> (slope: Double, intercept: Double) {
        let k = slope(at: x)
        return (k, value(at: x) - k * x)
    }

    /// 没给视口时的默认取法：x 至少 [-3, 3]、能装下极值点；y 按极值的 2.5 倍取整。拖滑条时不跟着变。
    public func defaultViewport() -> FunctionViewport {
        let wide = extrema(in: -10...10)
        let xHalf = max(3, (wide.map { abs($0.x) }.max() ?? 0) * 1.5).rounded(.up)
        let yHalf: Double
        if let maxY = wide.map({ abs($0.y) }).max(), maxY > 0 {
            yHalf = max(2, maxY * 2.5).rounded(.up)
        } else {
            var maxAbs = 0.0
            for i in 0...60 { maxAbs = max(maxAbs, abs(value(at: -xHalf + Double(i) * xHalf / 30))) }
            yHalf = min(max(maxAbs * 0.6, 2), 20).rounded(.up)
        }
        return FunctionViewport(xMin: -xHalf, xMax: xHalf, yMin: -yHalf, yMax: yHalf)
    }

    private func bisect(_ f: ResolvedFunction, _ a: Double, _ b: Double) -> Double {
        var lo = a, hi = b
        let loNegative = f.value(at: lo) < 0
        for _ in 0..<60 {
            let mid = (lo + hi) / 2
            if (f.value(at: mid) < 0) == loNegative { lo = mid } else { hi = mid }
        }
        return (lo + hi) / 2
    }

    private static func power(_ x: Double, _ n: Int) -> Double {
        var result = 1.0
        for _ in 0..<max(n, 0) { result *= x }
        return result
    }

    private func tidy(_ v: Double) -> Double {
        let r = v.rounded()
        if abs(v - r) < 1e-6 { return r == 0 ? 0 : r }
        return v
    }
}

extension FunctionSpec {
    /// 滑条初始值。
    public var initialValues: [String: Double] {
        Dictionary(params.map { ($0.name, $0.value) }, uniquingKeysWith: { a, _ in a })
    }

    /// 每个参数对应第几项。terms 引用 params 时按引用；terms 写死系数（A1 之前的写法）时，
    /// 参数个数等于非零项数就按顺序一一对应，符号沿用写死的系数；对不上就不绑定，滑条不起作用。
    public var parameterBinding: [String: Int] {
        var binding: [String: Int] = [:]
        for (i, term) in terms.enumerated() {
            if let p = term.param { binding[p] = i }
        }
        if !binding.isEmpty { return binding }
        let literal = terms.indices.filter { (terms[$0].coef ?? 0) != 0 }
        guard literal.count == params.count else { return [:] }
        for (p, i) in zip(params, literal) { binding[p.name] = i }
        return binding
    }

    public func resolve(_ values: [String: Double]) -> ResolvedFunction {
        let binding = parameterBinding
        let paramForTerm = Dictionary(binding.map { ($0.value, $0.key) }, uniquingKeysWith: { a, _ in a })
        let monomials: [Monomial] = terms.enumerated().map { i, term in
            guard let name = paramForTerm[i] else { return Monomial(coef: term.coef ?? 0, pow: term.pow) }
            let value = values[name] ?? params.first { $0.name == name }?.value ?? 0
            let sign = term.param != nil ? (term.sign ?? 1) : ((term.coef ?? 1) < 0 ? -1 : 1)
            return Monomial(coef: sign * value, pow: term.pow)
        }
        return ResolvedFunction(terms: monomials)
    }
}
