#if canImport(SwiftUI)
import SwiftUI
import TutorCore

/// 参数滑条：每个数字系数一条，拖动时曲线和极值点实时更新。
public struct ParamSliders: View {
    public var params: [FunctionParam]
    @Binding public var values: [String: Double]

    public init(params: [FunctionParam], values: Binding<[String: Double]>) {
        self.params = params
        self._values = values
    }

    public var body: some View {
        VStack(spacing: 10) {
            ForEach(params) { param in
                HStack(spacing: 12) {
                    Text("\(param.name) = \(PlotNumber.format(values[param.name] ?? param.value))")
                        .font(.body.monospacedDigit().weight(.medium))
                        .frame(width: 84, alignment: .leading)
                    Slider(value: binding(for: param), in: param.min...param.max, step: 0.1) {
                        Text(param.name)
                    } minimumValueLabel: {
                        Text(PlotNumber.format(param.min)).font(.caption2).foregroundStyle(.secondary)
                    } maximumValueLabel: {
                        Text(PlotNumber.format(param.max)).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func binding(for param: FunctionParam) -> Binding<Double> {
        Binding(get: { values[param.name] ?? param.value },
                set: { values[param.name] = $0 })
    }
}

/// 右半屏的函数区：公式 + 图像 + 滑条。场景一换（如第一幕擦掉 5 写 3），滑条和曲线一起平滑过渡到新值。
public struct FunctionStage: View {
    public var scene: FunctionScene
    public var showsExtrema: Bool
    public var onValuesChange: (([String: Double]) -> Void)?

    @State private var values: [String: Double] = [:]
    @State private var viewport: FunctionViewport?
    @State private var tween: Task<Void, Never>?

    public init(scene: FunctionScene, showsExtrema: Bool = false, onValuesChange: (([String: Double]) -> Void)? = nil) {
        self.scene = scene
        self.showsExtrema = showsExtrema
        self.onValuesChange = onValuesChange
    }

    private var resolved: ResolvedFunction {
        scene.function.resolve(values.isEmpty ? scene.function.initialValues : values)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            MathLabel("f(x)=" + resolved.latex, fontSize: 26)
            FunctionPlotView(function: resolved,
                             viewport: viewport ?? scene.function.viewport ?? resolved.defaultViewport(),
                             showsExtrema: showsExtrema)
                .aspectRatio(1.2, contentMode: .fit)
            if !scene.function.params.isEmpty {
                ParamSliders(params: scene.function.params, values: $values)
            }
        }
        .onAppear { apply(scene, animated: false) }
        .onChange(of: scene) { _, newScene in apply(newScene, animated: true) }
        .onChange(of: values) { _, newValues in onValuesChange?(newValues) }
    }

    private func apply(_ scene: FunctionScene, animated: Bool) {
        let target = scene.function.initialValues
        let newFunction = scene.function.resolve(target)
        if let fixed = scene.function.viewport {
            viewport = fixed
        } else if viewport == nil || !fits(newFunction, in: viewport!) {
            viewport = newFunction.defaultViewport()
        }
        tween?.cancel()
        guard animated, !values.isEmpty else {
            values = target
            return
        }
        // Canvas 不会自己插值，手动补 0.4 秒的过渡：滑条和曲线一起动。
        let start = values
        tween = Task { @MainActor in
            let frames = 24
            for frame in 1...frames {
                try? await Task.sleep(nanoseconds: 16_000_000)
                if Task.isCancelled { return }
                let t = Double(frame) / Double(frames)
                let eased = 1 - (1 - t) * (1 - t)
                values = target.reduce(into: [:]) { result, item in
                    let from = start[item.key] ?? item.value
                    result[item.key] = from + (item.value - from) * eased
                }
            }
            values = target
        }
    }

    private func fits(_ function: ResolvedFunction, in viewport: FunctionViewport) -> Bool {
        function.extrema(in: viewport.xMin...viewport.xMax)
            .allSatisfy { $0.y > viewport.yMin && $0.y < viewport.yMax }
    }
}
#endif
