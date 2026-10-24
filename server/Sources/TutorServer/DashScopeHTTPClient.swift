#if canImport(Vapor)
import AsyncHTTPClient
import Foundation
import ServerCore
import TutorCore
import Vapor

/// 用 AsyncHTTPClient 直接发 DashScope 的 OpenAI 兼容请求，流式部分自己按行解析 SSE（约 80 行，见待定建议 A6）。
struct DashScopeHTTPClient: CompletionClient {
    let client: HTTPClient
    let baseURL: String
    let apiKey: String
    let timeout: Double

    private func makeRequest(body: Data, stream: Bool) -> HTTPClientRequest {
        var request = HTTPClientRequest(url: baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/chat/completions")
        request.method = .POST
        request.headers.add(name: "Authorization", value: "Bearer \(apiKey)")
        request.headers.add(name: "Content-Type", value: "application/json")
        if stream { request.headers.add(name: "Accept", value: "text/event-stream") }
        request.body = .bytes(ByteBuffer(bytes: Array(body)))
        return request
    }

    func complete(body: Data) async throws -> Data {
        let response = try await client.execute(makeRequest(body: body, stream: false), timeout: .milliseconds(Int64(timeout * 1000)))
        let buffer = try await response.body.collect(upTo: 4 * 1024 * 1024)
        let data = Data(buffer.readableBytesView)
        guard response.status == .ok else {
            throw DashScopeHTTPError(status: Int(response.status.code), body: String(decoding: data.prefix(500), as: UTF8.self))
        }
        return data
    }

    func stream(body: Data) -> AsyncThrowingStream<String, Error> {
        let request = makeRequest(body: body, stream: true)
        let client = self.client
        let timeout = self.timeout
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let response = try await client.execute(request, timeout: .milliseconds(Int64(timeout * 1000)))
                    guard response.status == .ok else {
                        let buffer = try await response.body.collect(upTo: 64 * 1024)
                        throw DashScopeHTTPError(status: Int(response.status.code),
                                                 body: String(decoding: Data(buffer.readableBytesView), as: UTF8.self))
                    }
                    var parser = SSEParser()
                    var pending = ""
                    for try await chunk in response.body {
                        pending += String(decoding: Data(chunk.readableBytesView), as: UTF8.self)
                        while let newline = pending.firstIndex(of: "\n") {
                            let line = String(pending[..<newline])
                            pending = String(pending[pending.index(after: newline)...])
                            guard let event = parser.feed(line: line) else { continue }
                            if event.data == "[DONE]" {
                                continuation.finish()
                                return
                            }
                            continuation.yield(event.data)
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

struct DashScopeHTTPError: Error, CustomStringConvertible {
    let status: Int
    let body: String
    var description: String { "DashScope HTTP \(status): \(body)" }
}
#endif
