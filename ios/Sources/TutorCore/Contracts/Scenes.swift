import Foundation

// 场景 JSON（`/function`、`/geometry` 的返回）。见 contracts/scene.*.json。

/// 函数里的一项：`系数 · x^pow`。系数要么直接写死在 `coef`，要么引用一个滑条参数（`param` × `sign`，待定建议 A1 的写法）。
public struct FunctionTerm: Codable, Equatable, Sendable {
    public var coef: Double?
    public var param: String?
    public var sign: Double?
    public var pow: Int

    public init(coef: Double, pow: Int) {
        self.coef = coef
        self.pow = pow
    }

    public init(param: String, pow: Int, sign: Double = 1) {
        self.param = param
        self.sign = sign
        self.pow = pow
    }
}

public struct FunctionParam: Codable, Equatable, Sendable, Identifiable {
    public var name: String
    public var value: Double
    public var min: Double
    public var max: Double

    public var id: String { name }

    public init(name: String, value: Double, min: Double, max: Double) {
        self.name = name
        self.value = value
        self.min = min
        self.max = max
    }
}

public struct FunctionViewport: Codable, Equatable, Sendable {
    public var xMin: Double
    public var xMax: Double
    public var yMin: Double
    public var yMax: Double

    public init(xMin: Double, xMax: Double, yMin: Double, yMax: Double) {
        self.xMin = xMin
        self.xMax = xMax
        self.yMin = yMin
        self.yMax = yMax
    }

    enum CodingKeys: String, CodingKey {
        case xMin = "x_min", xMax = "x_max", yMin = "y_min", yMax = "y_max"
    }
}

public struct FunctionSpec: Codable, Equatable, Sendable {
    public var terms: [FunctionTerm]
    public var params: [FunctionParam]
    /// 不给时 P2 按极值点自动取一次，拖滑条时不再变，避免画面跳。
    public var viewport: FunctionViewport?

    public init(terms: [FunctionTerm], params: [FunctionParam], viewport: FunctionViewport? = nil) {
        self.terms = terms
        self.params = params
        self.viewport = viewport
    }
}

public struct FunctionScene: Codable, Equatable, Sendable {
    public var kind: String
    public var lineID: String?
    public var revision: Int?
    public var latex: String?
    public var function: FunctionSpec

    public init(lineID: String? = nil, revision: Int? = nil, latex: String? = nil, function: FunctionSpec) {
        self.kind = "function"
        self.lineID = lineID
        self.revision = revision
        self.latex = latex
        self.function = function
    }

    enum CodingKeys: String, CodingKey {
        case kind
        case lineID = "line_id"
        case revision, latex, function
    }
}

/// 自由点带坐标；由关系算出来的点（如中点 M）可以不带坐标。
public struct GeometryPoint: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var x: Double?
    public var y: Double?

    public init(id: String, x: Double? = nil, y: Double? = nil) {
        self.id = id
        self.x = x
        self.y = y
    }
}

public struct GeometryObject: Codable, Equatable, Sendable {
    /// `segment`、`line`、`circle`（circle 的 points 是 [圆心, 圆上一点]）。
    public var type: String
    public var id: String?
    public var points: [String]
    /// 可选的语义标签，如 `median`，P2 用来换颜色。
    public var role: String?

    public init(type: String, id: String? = nil, points: [String], role: String? = nil) {
        self.type = type
        self.id = id
        self.points = points
        self.role = role
    }
}

public struct GeometryRelation: Codable, Equatable, Sendable {
    /// `midpoint`（of 两点）、`centroid`（of 三点）。
    public var type: String
    public var of: [String]
    public var point: String

    public init(type: String, of: [String], point: String) {
        self.type = type
        self.of = of
        self.point = point
    }
}

public struct GeometrySpec: Codable, Equatable, Sendable {
    public var points: [GeometryPoint]
    public var objects: [GeometryObject]
    public var relations: [GeometryRelation]

    public init(points: [GeometryPoint], objects: [GeometryObject], relations: [GeometryRelation]) {
        self.points = points
        self.objects = objects
        self.relations = relations
    }
}

public struct GeometryScene: Codable, Equatable, Sendable {
    public var kind: String
    public var lineID: String?
    public var revision: Int?
    public var geometry: GeometrySpec

    public init(lineID: String? = nil, revision: Int? = nil, geometry: GeometrySpec) {
        self.kind = "geometry"
        self.lineID = lineID
        self.revision = revision
        self.geometry = geometry
    }

    enum CodingKeys: String, CodingKey {
        case kind
        case lineID = "line_id"
        case revision, geometry
    }
}
