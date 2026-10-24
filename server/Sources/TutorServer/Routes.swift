#if canImport(Vapor)
import Vapor
import ServerCore
import TutorCore

func registerRoutes(_ app: Application, backend: TutorBackend) {
    app.get("health") { _ async throws -> Response in
        let mode = await backend.replay.mode
        return try json(["ok": "true", "replay": mode.rawValue, "model": backend.config.hasModel ? "configured" : "none"])
    }

    app.post("recognize") { req async throws -> Response in
        let upload = try req.content.decode(UploadPayload.self)
        do {
            return try json(try await backend.recognize(upload))
        } catch {
            req.logger.warning("recognize \(upload.lineID)#\(upload.revision) 失败：\(error)")
            throw Abort(.badGateway, reason: "识别失败：\(error)")
        }
    }

    app.post("check") { req async throws -> Response in
        let annotation = await backend.check(try req.content.decode(UploadPayload.self))
        return try json(annotation)
    }

    app.post("function") { req async throws -> Response in
        let upload = try req.content.decode(UploadPayload.self)
        do {
            return try json(try backend.functionScene(upload))
        } catch {
            throw Abort(.unprocessableEntity, reason: "无法从 \(upload.latex ?? "") 生成函数场景")
        }
    }

    app.post("geometry") { req async throws -> Response in
        try json(backend.geometryScene(try req.content.decode(UploadPayload.self)))
    }

    app.get("hint", ":id") { req async throws -> Response in
        let id = req.parameters.get("id") ?? ""
        let response = Response(status: .ok)
        response.headers.replaceOrAdd(name: .contentType, value: "text/event-stream; charset=utf-8")
        response.headers.replaceOrAdd(name: .cacheControl, value: "no-cache")
        response.body = .init(asyncStream: { writer in
            do {
                for try await chunk in backend.hintStream(id: id) {
                    try await writer.write(.buffer(ByteBuffer(string: SSEParser.encode(chunk))))
                }
            } catch {
                req.logger.warning("hint \(id) 中断：\(error)")
            }
            try await writer.write(.buffer(ByteBuffer(string: SSEParser.done)))
            try await writer.write(.end)
        })
        return response
    }

    struct ReplaySwitch: Content {
        var mode: String
    }

    app.get("replay") { _ async throws -> Response in
        let mode = await backend.replay.mode
        return try json(["mode": mode.rawValue])
    }

    app.post("replay") { req async throws -> Response in
        let body = try req.content.decode(ReplaySwitch.self)
        guard let mode = ReplayMode(rawValue: body.mode) else {
            throw Abort(.badRequest, reason: "mode 只能是 \(ReplayMode.allCases.map(\.rawValue).joined(separator: "、"))")
        }
        await backend.replay.setMode(mode)
        return try json(["mode": mode.rawValue])
    }

    /// 演示从头开始（App 端也会从 L1 重新编号）。
    app.post("replay", "reset") { _ async throws -> Response in
        await backend.replay.resetSession()
        return try json(["ok": "true"])
    }
}

/// 契约类型用显式 CodingKeys，这里用普通 JSONEncoder 编码，不依赖 Vapor 的 Content 配置。
private func json<T: Encodable>(_ value: T) throws -> Response {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.withoutEscapingSlashes]
    var headers = HTTPHeaders()
    headers.contentType = .json
    return Response(status: .ok, headers: headers, body: .init(data: try encoder.encode(value)))
}
#endif
