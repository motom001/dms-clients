import Foundation

/// A value of a field: Ablago sends text, numbers, yes/no, lists and small objects side by side.
public enum JSONValue: Hashable, Sendable, Codable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let box = try decoder.singleValueContainer()
        if box.decodeNil() {
            self = .null
        } else if let value = try? box.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? box.decode(Double.self) {
            self = .number(value)
        } else if let value = try? box.decode(String.self) {
            self = .string(value)
        } else if let value = try? box.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = .object(try box.decode([String: JSONValue].self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var box = encoder.singleValueContainer()
        switch self {
        case .null: try box.encodeNil()
        case .bool(let value): try box.encode(value)
        case .number(let value): try box.encode(value)
        case .string(let value): try box.encode(value)
        case .array(let value): try box.encode(value)
        case .object(let value): try box.encode(value)
        }
    }

    public var string: String? { if case .string(let value) = self { value } else { nil } }
    public var number: Double? { if case .number(let value) = self { value } else { nil } }
    public var bool: Bool? { if case .bool(let value) = self { value } else { nil } }
    public subscript(key: String) -> JSONValue? { if case .object(let value) = self { value[key] } else { nil } }

    /// Everything in it that a search could find.
    var words: String {
        switch self {
        case .null, .bool: ""
        case .number(let value): value.formatted(.number.grouping(.never))
        case .string(let value): value
        case .array(let values): values.map(\.words).joined(separator: " ")
        case .object(let values): values.values.map(\.words).joined(separator: " ")
        }
    }

    /// One text or a list of texts, e.g. links and choices.
    public var strings: [String] {
        switch self {
        case .string(let value): value.isEmpty ? [] : [value]
        case .array(let values): values.compactMap(\.string)
        default: []
        }
    }
}
