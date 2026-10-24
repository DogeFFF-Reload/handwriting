# 笔迹 AI 家教 · P2 / P3

按《笔迹 AI 家教 · 开发方向报告》（2026-10-20）开发的 **P2（画面）+ P3（识别与反馈）** 部分。只做 iPad，全部 Swift 原生。P1 的画布 / Pencil 接管和 P4 的 MathEngine 不在这里，只留了接入用的协议和假数据。

## 目录

```
contracts/          JSON 约定（上传、识别结果、批注、场景、错误码），改接口先改这里
replay/             黄金路径的识别回放脚本，App 和 Server 共用
ios/                Swift 包 HandwritingKit，P1 以本地包方式引入
  TutorCore         纯 Foundation：InkModel、CheckGate、识别器、说明模板、错项定位、InkSession、函数 / 几何计算
  TutorUI           SwiftUI：FunctionPlotView、参数滑条、FunctionStage、GeometryView、MathLabel、批注组件
  TutorPencilKit    PKStroke → InkModel 的适配、整行截图
server/             Vapor Server：/recognize、/hint、回放开关，以及 P4 接入前的 /check、/function、/geometry 假数据
tools/recog-bench/  第 0–4 小时识别实测脚本（Python，只用标准库）
```

## 对照报告第 9 页的交付标准

| 模块 | 负责 | 第 20 小时交付标准 | 在哪 | 状态 |
|---|---|---|---|---|
| FunctionPlotView | P2 | 喂假场景就能画出 x^3-3x | `TutorUI/FunctionPlotView.swift`，预览「函数区」 | 已写，需 Xcode 编译 |
| 参数滑条 | P2 | 拖动流畅，极值点跟着动 | `TutorUI/FunctionStage.swift` | 已写，需 Xcode 编译；极值计算已单测 |
| 极值点与切线 | P2 | 假批注 ok: true 时出现 | `FunctionPlotView(showsExtrema:)` | 已写，需 Xcode 编译；a = 0 不标已单测 |
| GeometryView | P2 | 喂假几何场景能拖 | `TutorUI/GeometryView.swift`，预览「几何」 | 已写，需 Xcode 编译；中点跟随已单测 |
| MathLabel | P2 | 能排出 20 条样本里的全部式子 | `TutorUI/MathLabel.swift`，预览「20 条样本」 | 已写，需在真机 / 模拟器上看一遍 |
| InkModel | P3 | 用录下的笔画回放能正确分行 | `TutorCore/Ink/` | ✅ 单测通过 |
| CheckGate | P3 | 单测覆盖半行、写完、擦除、双击 | `TutorCore/Gate/` | ✅ 18 个单测通过，含黄金路径整段回放 |
| InkRecognizer | P3 | 实测选定的引擎对黄金行可用 | `TutorCore/Recognition/` | 回放、Flash（经 Server）已实现；MyScript 留了接缝，等实测 |
| 说明模板 | P3 | 黄金路径的说明人工审过 | `TutorCore/Feedback/ExplanationTemplates.swift` | ✅ 报告里的原句由模板生成，9 个错误码样例逐字核对 |
| Server（Vapor） | P3 | /hint 能逐字推送 | `server/` | ServerCore ✅ 20 个单测通过（含逐字推送）；Vapor 路由需在 Mac 上编译运行 |

TutorCore（59 个单测）和 ServerCore（20 个单测）在 Windows 上用 Swift 6.4.1 编译并全部通过，识别实测脚本的 8 个 Python 单测也通过；TutorUI、TutorPencilKit 依赖 SwiftUI / PencilKit / SwiftMath，Vapor 不支持 Windows，这三部分**还没有被编译过**，第一次在 Mac 上打开时可能要修小的编译问题。

## P1 怎么接

在 Xcode 里 Add Package Dependencies › Add Local… 选 `ios/`，App target 勾上 TutorCore、TutorUI、TutorPencilKit。

```swift
import TutorCore
import TutorPencilKit

let client = TutorClient(baseURL: URL(string: "http://192.168.1.10:8080")!)
let script = try ReplayScript.load(from: Bundle.main.url(forResource: "golden.replay", withExtension: "json")!)
let session = InkSession(
    recognizer: FallbackRecognizer(primary: FlashRecognizer(client: client), fallback: ReplayRecognizer(script: script)),
    checker: ServerChecker(client: client),
    scenes: ServerSceneProvider(client: client))
session.polisher = ExplanationPolisher(client: client)
session.snapshotProvider = { [weak canvasView] region in canvasView?.pngBase64(of: region) }

// 画布回调（不显示 PKToolPicker，橡皮用 InkTools.eraser，即 PKEraserTool(.vector)）
func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
    session.drawingDidChange(canvasView.drawing.inkSnapshots)
}
// UIPencilInteraction 的双击回调（iPadOS 17.5+ 是 pencilInteraction(_:didReceiveTap:)）
session.pencilDoubleTapped()
// 模式按钮
session.mode = .derivative

// 订阅输出（都在主线程）
session.onRecognized = { result in /* 笔迹下方回显：RecognitionEcho(latex:) */ }
session.onAnnotation = { annotation in /* 在 bbox 上画 ErrorMark，旁边放 CorrectionCallout(annotation:) */ }
session.onExplanation = { lineID, revision, text in /* Max 润色在 3 秒内到了，替换说明 */ }
session.onFunctionScene = { scene in /* 右半屏 FunctionStage(scene:showsExtrema:) */ }
session.onGeometryScene = { scene in /* 右半屏 GeometryView(scene:) */ }
session.onFlashBorder = { lineID in /* 双击后该行边框闪一下 */ }
session.onBubble = { lineID, message in /* 「这一行没看清，点一下识别结果可以手动改」 */ }
```

学生点回显手动改识别结果时调 `session.correctLatex(lineID:latex:)`。第二幕改对（`annotation.ok == true`）后把 `FunctionStage` 的 `showsExtrema` 设为 true。

## 触发规则（D1）在代码里的样子

`CheckGate` 只吃三种事件（行变化、识别结果、双击），吐出 `Action`：

- 任何新笔画或擦除：版本号加 1，700 ms 识别计时和 1.5 s 批改计时都清零重来。
- 停顿 700 ms：只发 `.recognize(trigger: .pause)`，回显，不圈任何东西。
- 条件 a：能解析 + 项数 ≥ 预期 + 1.5 s 无新笔画 → `.check(trigger: .autoCheck)`；识别结果比 1.5 s 晚到时，到达时再判一次。
- 条件 b（双击）：跳过等待和项数；识别还没回来就立刻识别，回来后批改；解析失败弹气泡。
- 同一版本只批一次；版本号更小的识别结果和批注直接丢弃。
- 函数模式不批改，双击 = 立即识别刷新图像；几何模式停顿不识别，双击 = 收成动态几何。

「能解析 / 项数 / 预期项数」通过 `LineAnalyzer` 协议问 MathEngine。P4 交付前用 `PolynomialLineAnalyzer` 顶着（只认 x 的多项式，够跑第一、二幕）。

## Server

```bash
cd server
export DASHSCOPE_API_KEY=sk-...        # 不设就只走假数据和回放
export REPLAY_FILE=../replay/golden.replay.json
export REPLAY_MODE=auto                # off | auto | always | record
swift run TutorServer                  # 默认 0.0.0.0:8080
```

其他环境变量：`DASHSCOPE_BASE_URL`（默认新加坡区域）、`FLASH_MODEL`（默认 `qwen3.8-flash`，以控制台为准）、`MAX_MODEL`、`FEEDBACK_MODE`（`direct` / `socratic`）、`RECOGNIZE_TIMEOUT`（默认 3 秒）。

- 彩排时 `REPLAY_MODE=record` 跑一遍黄金路径，真实识别结果、批注和润色文字会写进回放文件。
- 演示时用 `auto`：先真跑，3 秒没结果切回放。断网时 `curl -X POST localhost:8080/replay -d '{"mode":"always"}' -H 'Content-Type: application/json'`。
- 每次从头演示前 `POST /replay/reset`（Server 按 removed_stroke_ids 推算每行擦过几轮）。

## 识别实测（第 0–4 小时）

见 `tools/recog-bench/bench.py` 顶部说明。截图放 `shots/S01.png`（黄金行连写三遍用 `S01-1.png`…），MyScript 结果手工记进 `myscript.csv`，脚本按报告的判定标准（黄金行 3 遍全对、20 条对 16 条以上、MyScript < 500 ms、Flash p90 < 2 s）打分并给出选择。提示词在 `prompts.json`，和 Server 用的是同一句（单测核对）。

```bash
cd tools/recog-bench
python -m unittest -v
```

## 开发中自己定下的处理（请过目）

- **场景 JSON 是重建的**：报告只写了相对《Swift 原生 48 小时方案》的改动，原方案里的函数 / 几何场景格式不在手上。`contracts/scene.*.json` 按报告描述重建，开工时请对照原文再定。
- **A1（terms 引用 params）仍待定**：P2 两种写法都能吃。引用写法按引用绑定；写死系数时，参数个数等于非零项数就按顺序绑定。
- **A3 坐标格式未统一**：保持 `region {x,y,w,h}`、`bbox [x1,y1,x2,y2]` 两种并存。
- **A4 未采纳前的错项定位**：MathEngine 不给 bbox 时，`TermLocator` 按错项在整行 LaTeX 里的横向位置吸附到实际笔画上；黄金路径的错项在行尾，这里最准。
- **A5 未定**：Server 的 /geometry 是假数据，在草图区域摆一个带中线的三角形。
- **A6**：DashScope 请求和 SSE 解析是手写的（AsyncHTTPClient），没用第三方 OpenAI 库。
- **几何模式停顿不识别**：报告没写几何在停顿时做什么，草图画到一半识别没有意义，所以只在双击确认时识别。
- **错误码**：报告只出现了 `wrong_term`。`contracts/error_codes.json` 里补了 8 个码和模板，需要和 P4 对一遍；Server 的假批改只出 `wrong_term`、`extra_term`、`missing_term`。
- **润色替换时机**：「Max 的结果到了再替换」按「3 秒内完整到达才替换」实现，避免说明替换成半句话。
- **MyScript**：iink SDK 需要证书和真机，没有直接写进 TutorCore，只留了 `MyScriptBridge` 协议。实测选定 MyScript 后在 App 工程里实现它。
