import Foundation

/// 把 InkModel、CheckGate、识别器、批改、出图串成一条链。P1 只需要做三件事：
/// 1. 画布回调里调 `drawingDidChange(_:)`；2. Pencil 双击时调 `pencilDoubleTapped()`；3. 订阅 `on...` 回调去画回显、圈和图。
///
/// 所有回调都在主线程。识别结果和批注都按 revision 过滤，过时的不会回调。
@MainActor
public final class InkSession {
    public let model: InkModel
    public let gate: CheckGate
    public var recognizer: InkRecognizer
    public var checker: LineChecker?
    public var scenes: SceneProvider?
    /// direct 模式的润色；nil 表示只用模板。
    public var polisher: ExplanationPolisher?
    /// 截取画布上一块区域为 PNG base64。只有识别器需要截图（Flash）时才调用。
    public var snapshotProvider: ((UploadRegion) -> String?)?

    /// 识别回显（笔迹下方的 LaTeX）。
    public var onRecognized: ((RecognitionResult) -> Void)?
    /// 批注：圈、正确项、模板说明都已补齐。
    public var onAnnotation: ((Annotation) -> Void)?
    /// Max 润色在期限内到了，替换说明文字。
    public var onExplanation: ((_ lineID: String, _ revision: Int, _ text: String) -> Void)?
    public var onFunctionScene: ((FunctionScene) -> Void)?
    public var onGeometryScene: ((GeometryScene) -> Void)?
    public var onBubble: ((_ lineID: String, _ message: String) -> Void)?
    public var onFlashBorder: ((_ lineID: String) -> Void)?
    public var onError: ((Error) -> Void)?

    /// 第一幕最近一次识别出的函数（等号右边），作为第二幕批改的上下文。
    public private(set) var context = UploadContext()

    public init(recognizer: InkRecognizer,
                checker: LineChecker? = nil,
                scenes: SceneProvider? = nil,
                scheduler: GateScheduler = MainQueueScheduler(),
                analyzer: LineAnalyzer = PolynomialLineAnalyzer(),
                modelConfiguration: InkModel.Configuration = InkModel.Configuration(),
                gateConfiguration: CheckGate.Configuration = CheckGate.Configuration()) {
        self.model = InkModel(configuration: modelConfiguration)
        self.gate = CheckGate(scheduler: scheduler, analyzer: analyzer, configuration: gateConfiguration)
        self.recognizer = recognizer
        self.checker = checker
        self.scenes = scenes
        gate.onAction = { [weak self] action in
            MainActor.assumeIsolated { self?.handle(action) }
        }
    }

    public var mode: InkMode {
        get { model.mode }
        set { model.mode = newValue }
    }

    // MARK: P1 调用

    public func drawingDidChange(_ snapshots: [InkStrokeSnapshot]) {
        gate.linesChanged(model.update(with: snapshots))
    }

    public func pencilDoubleTapped() {
        gate.pencilDoubleTapped()
    }

    /// 学生点回显手动改了识别结果。
    public func correctLatex(lineID: String, latex: String) {
        gate.correctLatex(lineID: lineID, latex: latex)
        if model.line(lineID)?.mode == .function { functionLineRecognized(lineID: lineID, latex: latex) }
    }

    /// 手动设第二幕的上下文（不经过第一幕时用）。
    public func setFunctionContext(_ functionLatex: String?) {
        context.functionLatex = functionLatex
        gate.context = context
    }

    public func reset() {
        model.reset()
        gate.reset()
        setFunctionContext(nil)
    }

    // MARK: 处理 CheckGate 的动作

    private func handle(_ action: CheckGate.Action) {
        switch action {
        case let .recognize(lineID, revision, trigger):
            recognize(lineID: lineID, revision: revision, trigger: trigger)
        case let .check(lineID, revision, latex, trigger):
            check(lineID: lineID, revision: revision, latex: latex, trigger: trigger)
        case let .confirmGeometry(lineID, revision):
            confirmGeometry(lineID: lineID, revision: revision)
        case let .flashBorder(lineID):
            onFlashBorder?(lineID)
        case let .bubble(lineID, message):
            onBubble?(lineID, message)
        }
    }

    private func isCurrent(_ lineID: String, _ revision: Int) -> Bool {
        guard let current = model.revision(of: lineID) else { return false }
        return revision >= current
    }

    private func recognize(lineID: String, revision: Int, trigger: CheckTrigger) {
        guard model.revision(of: lineID) == revision, let line = model.line(lineID),
              let region = model.region(of: lineID) else { return }
        let image = recognizer.needsImage ? snapshotProvider?(region) : nil
        guard let upload = model.makeUpload(lineID: lineID, trigger: trigger, image: image, context: context) else { return }
        let request = RecognitionRequest(upload: upload, line: line)
        let recognizer = self.recognizer
        Task { [weak self] in
            do {
                let result = try await recognizer.recognize(request)
                self?.recognitionArrived(result)
            } catch {
                self?.gate.recognitionFailed(lineID: lineID, revision: revision)
                self?.onError?(error)
            }
        }
    }

    private func recognitionArrived(_ result: RecognitionResult) {
        guard isCurrent(result.lineID, result.revision) else { return }
        onRecognized?(result)
        gate.recognized(result)
        if model.line(result.lineID)?.mode == .function {
            functionLineRecognized(lineID: result.lineID, latex: result.latex)
        }
    }

    /// 函数模式不批改，只出图；同时把它记成第二幕的上下文。
    private func functionLineRecognized(lineID: String, latex: String) {
        guard let revision = model.revision(of: lineID), PolynomialLatex.parse(latex) != nil else { return }
        setFunctionContext(PolynomialLatex.rightHandSide(latex))
        guard let scenes, let region = model.region(of: lineID) else { return }
        let upload = UploadPayload(mode: .function, lineID: lineID, revision: revision, trigger: .pause,
                                   region: region, latex: latex,
                                   strokes: model.strokes(in: lineID).map(\.payload),
                                   removedStrokeIDs: [], context: context)
        Task { [weak self] in
            do {
                let scene = try await scenes.functionScene(for: upload)
                guard let self, self.isCurrent(lineID, revision) else { return }
                self.onFunctionScene?(scene)
            } catch {
                self?.onError?(error)
            }
        }
    }

    private func check(lineID: String, revision: Int, latex: String, trigger: CheckTrigger) {
        guard model.revision(of: lineID) == revision, let checker,
              let upload = model.makeUpload(lineID: lineID, trigger: trigger, latex: latex, context: context)
        else { return }
        let strokes = model.strokes(in: lineID)
        Task { [weak self] in
            do {
                let raw = try await checker.check(upload)
                guard let self, self.isCurrent(lineID, raw.revision) else { return }
                let annotation = Self.complete(raw, latex: latex, strokes: strokes)
                self.onAnnotation?(annotation)
                if annotation.feedbackMode == .direct, !annotation.ok,
                   let url = annotation.hintURL, let polisher = self.polisher {
                    if let text = await polisher.polish(hintURL: url), self.isCurrent(lineID, annotation.revision) {
                        self.onExplanation?(lineID, annotation.revision, text)
                    }
                }
            } catch {
                self?.onError?(error)
            }
        }
    }

    private func confirmGeometry(lineID: String, revision: Int) {
        guard let scenes, let line = model.line(lineID), line.mode == .geometry,
              let region = model.region(of: lineID) else { return }
        let image = snapshotProvider?(region)
        guard let upload = model.makeUpload(lineID: lineID, trigger: .doubleTap, image: image, context: context) else { return }
        Task { [weak self] in
            do {
                let scene = try await scenes.geometryScene(for: upload)
                guard let self, self.isCurrent(lineID, revision) else { return }
                self.onGeometryScene?(scene)
            } catch {
                self?.onError?(error)
            }
        }
    }

    /// 补齐批注：没给 bbox 的错项用 TermLocator 吸附到笔画上；没给说明的套模板。
    nonisolated static func complete(_ annotation: Annotation, latex: String, strokes: [InkStroke]) -> Annotation {
        var result = annotation
        for i in result.errors.indices where result.errors[i].bbox == nil {
            let error = result.errors[i]
            let rect: InkRect?
            if error.kind == .missingTerm {
                rect = TermLocator.endOfLine(strokes: strokes)
            } else if let wrong = error.wrongLatex, !wrong.isEmpty {
                rect = TermLocator.locate(term: wrong, in: latex, strokes: strokes)
            } else {
                rect = nil
            }
            result.errors[i].bbox = (rect ?? InkRect.union(of: strokes.map(\.bounds)))?.bbox
        }
        if (result.explanation ?? "").isEmpty {
            result.explanation = ExplanationTemplates.explanation(for: result)
        }
        return result
    }
}
