import Foundation

/// Loose JSON value: the cloud rows are shared with the website, so the app keeps every
/// field it doesn't know about exactly as it found it.
enum JSON: Codable, Equatable {
    case null
    case bool(Bool)
    case num(Double)
    case str(String)
    case arr([JSON])
    case obj([String: JSON])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let d = try? c.decode(Double.self) { self = .num(d) }
        else if let s = try? c.decode(String.self) { self = .str(s) }
        else if let a = try? c.decode([JSON].self) { self = .arr(a) }
        else if let o = try? c.decode([String: JSON].self) { self = .obj(o) }
        else { self = .null }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .num(let d):
            if d == d.rounded(), abs(d) < 1e15 { try c.encode(Int64(d)) } else { try c.encode(d) }
        case .str(let s): try c.encode(s)
        case .arr(let a): try c.encode(a)
        case .obj(let o): try c.encode(o)
        }
    }

    subscript(key: String) -> JSON? {
        if case .obj(let o) = self { return o[key] }
        return nil
    }
    var string: String? { if case .str(let s) = self { return s }; return nil }
    var double: Double? {
        switch self {
        case .num(let d): return d
        case .str(let s): return Double(s)
        default: return nil
        }
    }
    var int: Int? { double.map { Int($0) } }
    var bool: Bool? { if case .bool(let b) = self { return b }; return nil }
    var truthy: Bool {
        switch self {
        case .bool(let b): return b
        case .num(let d): return d != 0
        case .str(let s): return !s.isEmpty
        case .null: return false
        default: return true
        }
    }
    var array: [JSON]? { if case .arr(let a) = self { return a }; return nil }
    var object: [String: JSON]? { if case .obj(let o) = self { return o }; return nil }
    var isNull: Bool { if case .null = self { return true }; return false }

    /// Set a field on an object (no-op for other kinds).
    mutating func set(_ key: String, _ v: JSON?) {
        guard case .obj(var o) = self else { return }
        o[key] = v
        self = .obj(o)
    }

    static func from(_ any: Any?) -> JSON {
        switch any {
        case nil: return .null
        case let b as Bool: return .bool(b)
        case let n as NSNumber:
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return .bool(n.boolValue) }
            return .num(n.doubleValue)
        case let s as String: return .str(s)
        case let a as [Any]: return .arr(a.map { JSON.from($0) })
        case let o as [String: Any]: return .obj(o.mapValues { JSON.from($0) })
        default: return .null
        }
    }

    var data: Data { (try? JSONEncoder().encode(self)) ?? Data("null".utf8) }
    static func parse(_ d: Data) -> JSON? { try? JSONDecoder().decode(JSON.self, from: d) }
}

extension JSON: ExpressibleByStringLiteral, ExpressibleByBooleanLiteral, ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral {
    init(stringLiteral v: String) { self = .str(v) }
    init(booleanLiteral v: Bool) { self = .bool(v) }
    init(integerLiteral v: Int) { self = .num(Double(v)) }
    init(floatLiteral v: Double) { self = .num(v) }
}
