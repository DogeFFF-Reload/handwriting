import Foundation
import TutorCore

/// 手写的 DashScope（OpenAI 兼容模式）请求与解析，不用第三方 OpenAI Swift 库（待定建议 A6），
/// 这样 `enable_thinking` 这类额外参数直接写进请求体。
public enum DashScope {
    /// 识别提示词。tools/recog-bench/prompt.txt 是同一句，实测脚本和 Server 用同一份（单测核对）。
    public static let recognitionPrompt = "图片里是学生手写的一行数学式。只输出这一行的 LaTeX：不要解释，不要加 $ 或 \\[ \\]，省略的乘号不要补，导数写成 f'(x)。看不清就只输出空行。"

    public static func modeHint(_ mode: InkMode) -> String {
        switch mode {
        case .function: return "这一行是函数表达式，形如 f(x)=x^3-3x。"
        case .derivative: return "这一行是求导结果，形如 f'(x)=3x^2-3。"
        case .matrix: return "这是矩阵运算，矩阵用 \\begin{pmatrix} 写。"
        case .integral: return "这一行是积分，形如 \\int x^2\\,dx=\\frac{x^3}{3}+C。"
        case .geometry: return "这是几何草图。"
        }
    }

    public typealias Message = [String: Any]

    public static func recognitionMessages(imageBase64: String, mode: InkMode) -> [Message] {
        [
            ["role": "user", "content": [
                ["type": "image_url", "image_url": ["url": "data:image/png;base64,\(imageBase64)"]],
                ["type": "text", "text": recognitionPrompt + modeHint(mode)],
            ] as [[String: Any]]],
        ]
    }

    /// direct 模式：把模板说明润色成一句更自然的话，可以说出正确项。
    public static func polishMessages(_ job: HintJob) -> [Message] {
        [
            ["role": "system", "content": "你是耐心的高中数学老师，说话简短。"],
            ["role": "user", "content": """
            题目：f(x)=\(job.functionLatex ?? "")。学生写的导数：\(job.latex)。
            错的一项：\(job.wrongLatex ?? "")，正确的是：\(job.expectedLatex ?? "")。
            参考说明：\(job.template)
            请把参考说明改写成一句更自然的话，30 字以内，直接说出正确项，不要寒暄，不要用 LaTeX。
            """],
        ]
    }

    /// socratic 模式（后续再开）：一句反问，不说出正确项。
    public static func socraticMessages(_ job: HintJob) -> [Message] {
        [
            ["role": "system", "content": "你是耐心的高中数学老师，用提问引导学生自己发现错误。"],
            ["role": "user", "content": """
            题目：f(x)=\(job.functionLatex ?? "")。学生写的导数：\(job.latex)。错的一项是 \(job.wrongLatex ?? "")。
            请用一句 30 字以内的反问引导学生检查这一项，不能说出正确结果，不要用 LaTeX。
            """],
        ]
    }

    public static func chatBody(model: String, messages: [Message], stream: Bool, temperature: Double? = nil,
                                maxTokens: Int? = nil) throws -> Data {
        var body: [String: Any] = [
            "model": model,
            "messages": messages,
            "stream": stream,
            // 默认推理强度很高、会明显拖慢响应，生成提示和识别都关掉。
            "enable_thinking": false,
        ]
        if let temperature { body["temperature"] = temperature }
        if let maxTokens { body["max_tokens"] = maxTokens }
        return try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
    }

    public enum ParseError: Error, Equatable {
        case noContent(String)
    }

    /// 非流式返回里的 `choices[0].message.content`。
    public static func completionText(from data: Data) throws -> String {
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let choices = json?["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String
        else { throw ParseError.noContent(String(decoding: data.prefix(300), as: UTF8.self)) }
        return content
    }

    /// 流式返回里一个 `data:` 的 `choices[0].delta.content`；`[DONE]` 或没有内容时返回 nil。
    public static func streamDelta(fromData data: String) -> String? {
        guard data != "[DONE]", let bytes = data.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let delta = choices.first?["delta"] as? [String: Any],
              let content = delta["content"] as? String, !content.isEmpty
        else { return nil }
        return content
    }

    /// 模型偶尔会包上 ```latex、$…$、\[…\] 或加一句说明，统一剥掉，只留第一行公式。
    public static func cleanLatex(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("```") {
            s = s.components(separatedBy: "\n").filter { !$0.hasPrefix("```") }.joined(separator: "\n")
        }
        s = s.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? ""
        for prefix in ["LaTeX:", "LaTeX：", "latex:"] where s.hasPrefix(prefix) {
            s = String(s.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        }
        for (open, close) in [("$$", "$$"), ("$", "$"), ("\\[", "\\]"), ("\\(", "\\)")]
        where s.hasPrefix(open) && s.hasSuffix(close) && s.count >= open.count + close.count {
            s = String(s.dropFirst(open.count).dropLast(close.count)).trimmingCharacters(in: .whitespaces)
            break
        }
        while let last = s.last, "。.，,".contains(last) { s.removeLast() }
        return s
    }
}
