import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum TutorClientError: Error, Equatable {
    case badStatus(Int, String)
    case badURL(String)
}

/// 连 Vapor Server 的客户端：JSON 请求和 SSE 流。iPad 连会场热点上的笔记本，baseURL 形如 `http://192.168.x.x:8080`。
public final class TutorClient: @unchecked Sendable {
    public let baseURL: URL
    public var requestTimeout: Double
    private let session: URLSession

    public init(baseURL: URL, requestTimeout: Double = 10, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.requestTimeout = requestTimeout
        self.session = session
    }

    public func url(_ path: String) throws -> URL {
        if let absolute = URL(string: path), absolute.scheme != nil { return absolute }
        guard let url = URL(string: path, relativeTo: baseURL)?.absoluteURL else { throw TutorClientError.badURL(path) }
        return url
    }

    public func post<Body: Encodable, Response: Decodable>(_ path: String, body: Body) async throws -> Response {
        var request = URLRequest(url: try url(path), timeoutInterval: requestTimeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let data = try await send(request)
        return try JSONDecoder().decode(Response.self, from: data)
    }

    public func get<Response: Decodable>(_ path: String) async throws -> Response {
        let data = try await send(URLRequest(url: try url(path), timeoutInterval: requestTimeout))
        return try JSONDecoder().decode(Response.self, from: data)
    }

    /// 订阅 SSE，逐段返回 `data:` 的内容，收到 `event: done` 结束。
    public func streamText(_ path: String) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var request = URLRequest(url: try url(path), timeoutInterval: requestTimeout)
                    request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    var parser = SSEParser()
                    #if canImport(FoundationNetworking)
                    // swift-corelibs-foundation 没有 bytes(for:)，非 Apple 平台整段取回再切行（只用于单测和调试）。
                    let data = try await send(request)
                    let lines = String(decoding: data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false)
                    for line in lines {
                        if let event = parser.feed(line: String(line)) {
                            if event.isDone { break }
                            continuation.yield(event.data)
                        }
                    }
                    #else
                    let (bytes, response) = try await session.bytes(for: request)
                    if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                        throw TutorClientError.badStatus(http.statusCode, "")
                    }
                    for try await line in bytes.lines {
                        if let event = parser.feed(line: line) {
                            if event.isDone { break }
                            continuation.yield(event.data)
                        }
                    }
                    #endif
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let (data, response): (Data, URLResponse) = try await withCheckedThrowingContinuation { continuation in
            let task = session.dataTask(with: request) { data, response, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let response {
                    continuation.resume(returning: (data ?? Data(), response))
                } else {
                    continuation.resume(throwing: URLError(.badServerResponse))
                }
            }
            task.resume()
        }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw TutorClientError.badStatus(http.statusCode, String(decoding: data, as: UTF8.self))
        }
        return data
    }
}

public struct SSEEvent: Equatable, Sendable {
    public var event: String
    public var data: String

    public init(event: String = "message", data: String) {
        self.event = event
        self.data = data
    }

    public var isDone: Bool { event == "done" || data == "[DONE]" }
}

/// SSE 按行解析。每个 `data:` 行当作一个事件（`URLSession.bytes.lines` 会吞掉空行，不能靠空行分事件）；
/// 它前面最近的 `event:` 行是它的事件名。我们的 Server 和 DashScope 都是一个事件一行 data。
public struct SSEParser: Sendable {
    private var pendingEvent: String?

    public init() {}

    public mutating func feed(line raw: String) -> SSEEvent? {
        let line = raw.hasSuffix("\r") ? String(raw.dropLast()) : raw
        if line.isEmpty || line.hasPrefix(":") { return nil }
        let field: Substring
        var value: Substring
        if let colon = line.firstIndex(of: ":") {
            field = line[..<colon]
            value = line[line.index(after: colon)...]
            if value.hasPrefix(" ") { value = value.dropFirst() }
        } else {
            field = Substring(line)
            value = ""
        }
        switch field {
        case "event":
            pendingEvent = String(value)
            return nil
        case "data":
            defer { pendingEvent = nil }
            return SSEEvent(event: pendingEvent ?? "message", data: String(value))
        default:
            return nil
        }
    }

    /// 编码一段文字为 SSE（Server 用）。文字里的换行拆成多个 data 行会丢换行，所以先换成空格。
    public static func encode(_ text: String, event: String? = nil) -> String {
        let flat = text.replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ")
        var out = ""
        if let event { out += "event: \(event)\n" }
        out += "data: \(flat)\n\n"
        return out
    }

    public static let done = "event: done\ndata: \n\n"
}
