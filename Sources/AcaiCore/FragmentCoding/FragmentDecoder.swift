import Foundation

struct FragmentDecoder {
    func decode<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
        let input = try FragmentInput(data)
        var position = input.start
        return try input.value(type, at: &position)
    }
}

private struct DamagedFragment: Error {}

/// Every read is bounds-checked, so damaged bytes throw rather than trap.
private final class FragmentInput {
    private let bytes: [UInt8]
    private let strings: [String]
    let start: Int

    init(_ data: Data) throws {
        bytes = [UInt8](data)
        guard bytes.first == FragmentFormat.version else { throw DamagedFragment() }
        var position = 1
        let count = try bytes.variable(at: &position)
        guard count <= bytes.count else { throw DamagedFragment() }
        var strings: [String] = []
        strings.reserveCapacity(Int(count))
        for _ in 0..<count {
            let length = try bytes.variable(at: &position)
            guard length <= bytes.count - position else { throw DamagedFragment() }
            // swiftlint:disable:next optional_data_string_conversion
            strings.append(String(decoding: bytes[position..<position + Int(length)], as: UTF8.self))
            position += Int(length)
        }
        self.strings = strings
        start = position
    }

    func tag(at position: Int) throws -> FragmentFormat.Tag {
        guard position < bytes.count, let tag = FragmentFormat.Tag(rawValue: bytes[position])
        else { throw DamagedFragment() }
        return tag
    }

    func tableString(at position: inout Int) throws -> String {
        let index = try bytes.variable(at: &position)
        guard index < strings.count else { throw DamagedFragment() }
        return strings[Int(index)]
    }

    /// The contents of the array or object at `position`.
    func contents(_ expected: FragmentFormat.Tag, at position: Int) throws -> Range<Int> {
        let first = position + 5
        guard try tag(at: position) == expected, first <= bytes.count else { throw DamagedFragment() }
        let length = (0..<4).reduce(0) { $0 | Int(bytes[position + 1 + $1]) << (8 * $1) }
        guard length <= bytes.count - first else { throw DamagedFragment() }
        return first..<first + length
    }

    func end(ofValueAt position: Int) throws -> Int {
        var end = position + 1
        switch try tag(at: position) {
        case .null, .no, .yes:
            return end
        case .integer, .string:
            _ = try bytes.variable(at: &end)
            return end
        case .double:
            return end + 8
        case .array:
            return try contents(.array, at: position).upperBound
        case .object:
            return try contents(.object, at: position).upperBound
        }
    }

    /// Like each reader below, moves `position` past the value.
    func value<Value: Decodable>(_ type: Value.Type, at position: inout Int) throws -> Value {
        if type == String.self, let string = try string(at: &position) as? Value { return string }
        if type == Bool.self, let bool = try bool(at: &position) as? Value { return bool }
        if type == Int.self, let integer = try integer(at: &position) as? Value { return integer }
        if type == Double.self, let double = try double(at: &position) as? Value { return double }
        let value = try Value(from: FragmentValueDecoder(input: self, position: position))
        position = try end(ofValueAt: position)
        return value
    }

    func string(at position: inout Int) throws -> String {
        try expect(.string, at: &position)
        return try tableString(at: &position)
    }

    func bool(at position: inout Int) throws -> Bool {
        let tag = try tag(at: position)
        guard tag == .yes || tag == .no else { throw DamagedFragment() }
        position += 1
        return tag == .yes
    }

    func integer(at position: inout Int) throws -> Int {
        try expect(.integer, at: &position)
        guard let integer = Int(exactly: try bytes.variable(at: &position).unzigzagged)
        else { throw DamagedFragment() }
        return integer
    }

    func double(at position: inout Int) throws -> Double {
        try expect(.double, at: &position)
        guard position + 8 <= bytes.count else { throw DamagedFragment() }
        let pattern = (0..<8).reduce(0) { $0 | UInt64(bytes[position + $1]) << (8 * UInt64($1)) }
        position += 8
        return Double(bitPattern: pattern)
    }

    private func expect(_ expected: FragmentFormat.Tag, at position: inout Int) throws {
        guard try tag(at: position) == expected else { throw DamagedFragment() }
        position += 1
    }
}

extension [UInt8] {
    fileprivate func variable(at position: inout Int) throws -> UInt64 {
        var value: UInt64 = 0
        var shift: UInt64 = 0
        while position < count, shift < 64 {
            let byte = self[position]
            position += 1
            value |= UInt64(byte & 0x7F) << shift
            if byte < 0x80 { return value }
            shift += 7
        }
        throw DamagedFragment()
    }
}

private struct FragmentValueDecoder: Decoder {
    let input: FragmentInput
    let position: Int
    var codingPath: [any CodingKey] { [] }
    var userInfo: [CodingUserInfoKey: Any] { [:] }

    func container<Key: CodingKey>(keyedBy type: Key.Type) throws -> KeyedDecodingContainer<Key> {
        KeyedDecodingContainer(ObjectDecoder<Key>(input: input, contents: try input.contents(.object, at: position)))
    }

    func unkeyedContainer() throws -> any UnkeyedDecodingContainer {
        try ArrayDecoder(input: input, contents: input.contents(.array, at: position))
    }

    func singleValueContainer() -> any SingleValueDecodingContainer {
        ScalarDecoder(input: input, position: position)
    }
}

/// Fields are usually asked for in the order they were written, so the search starts where the last one ended.
private final class ObjectDecoder<Key: CodingKey>: KeyedDecodingContainerProtocol {
    private let input: FragmentInput
    private let contents: Range<Int>
    private var next: Int

    var codingPath: [any CodingKey] { [] }

    init(input: FragmentInput, contents: Range<Int>) {
        self.input = input
        self.contents = contents
        self.next = contents.lowerBound
    }

    var allKeys: [Key] {
        var keys: [Key] = []
        var position = contents.lowerBound
        while position < contents.upperBound,
              let name = try? input.tableString(at: &position), let end = try? input.end(ofValueAt: position) {
            Key(stringValue: name).map { keys.append($0) }
            position = end
        }
        return keys
    }

    private func position(of key: Key) throws -> Int? {
        let name = key.stringValue
        return try position(of: name, in: next..<contents.upperBound)
            ?? position(of: name, in: contents.lowerBound..<next)
    }

    private func position(of name: String, in range: Range<Int>) throws -> Int? {
        var position = range.lowerBound
        while position < range.upperBound {
            if try input.tableString(at: &position) == name { return position }
            position = try input.end(ofValueAt: position)
        }
        return nil
    }

    private func required(_ key: Key) throws -> Int {
        guard let position = try position(of: key) else {
            throw DecodingError.keyNotFound(key, .init(codingPath: [], debugDescription: "missing field"))
        }
        return position
    }

    func contains(_ key: Key) -> Bool {
        (try? position(of: key)) != nil
    }

    func decodeNil(forKey key: Key) throws -> Bool {
        try input.tag(at: required(key)) == .null
    }

    func decode<Value: Decodable>(_ type: Value.Type, forKey key: Key) throws -> Value {
        var position = try required(key)
        let value = try input.value(type, at: &position)
        next = position
        return value
    }

    func decode(_ type: String.Type, forKey key: Key) throws -> String {
        var position = try required(key)
        let value = try input.string(at: &position)
        next = position
        return value
    }

    func decode(_ type: Bool.Type, forKey key: Key) throws -> Bool {
        var position = try required(key)
        let value = try input.bool(at: &position)
        next = position
        return value
    }

    func decode(_ type: Int.Type, forKey key: Key) throws -> Int {
        var position = try required(key)
        let value = try input.integer(at: &position)
        next = position
        return value
    }

    func nestedContainer<Nested: CodingKey>(
        keyedBy type: Nested.Type, forKey key: Key
    ) throws -> KeyedDecodingContainer<Nested> {
        try FragmentValueDecoder(input: input, position: required(key)).container(keyedBy: type)
    }

    func nestedUnkeyedContainer(forKey key: Key) throws -> any UnkeyedDecodingContainer {
        try FragmentValueDecoder(input: input, position: required(key)).unkeyedContainer()
    }

    func superDecoder() throws -> any Decoder {
        guard let position = try position(of: "super", in: contents) else { throw DamagedFragment() }
        return FragmentValueDecoder(input: input, position: position)
    }

    func superDecoder(forKey key: Key) throws -> any Decoder {
        try FragmentValueDecoder(input: input, position: required(key))
    }
}

private struct ArrayDecoder: UnkeyedDecodingContainer {
    private let input: FragmentInput
    private let end: Int
    private var position: Int
    private(set) var currentIndex = 0

    var codingPath: [any CodingKey] { [] }
    var count: Int? { nil }
    var isAtEnd: Bool { position >= end }

    init(input: FragmentInput, contents: Range<Int>) {
        self.input = input
        self.position = contents.lowerBound
        self.end = contents.upperBound
    }

    /// The next value's position, with the array moved past it.
    private mutating func advance() throws -> FragmentValueDecoder {
        guard !isAtEnd else { throw DamagedFragment() }
        let value = FragmentValueDecoder(input: input, position: position)
        position = try input.end(ofValueAt: position)
        currentIndex += 1
        return value
    }

    mutating func decodeNil() throws -> Bool {
        guard !isAtEnd, try input.tag(at: position) == .null else { return false }
        _ = try advance()
        return true
    }

    mutating func decode<Value: Decodable>(_ type: Value.Type) throws -> Value {
        guard !isAtEnd else { throw DamagedFragment() }
        let value = try input.value(type, at: &position)
        currentIndex += 1
        return value
    }

    mutating func nestedContainer<Nested: CodingKey>(
        keyedBy type: Nested.Type
    ) throws -> KeyedDecodingContainer<Nested> {
        try advance().container(keyedBy: type)
    }

    mutating func nestedUnkeyedContainer() throws -> any UnkeyedDecodingContainer {
        try advance().unkeyedContainer()
    }

    mutating func superDecoder() throws -> any Decoder {
        try advance()
    }
}

private struct ScalarDecoder: SingleValueDecodingContainer {
    let input: FragmentInput
    let position: Int
    var codingPath: [any CodingKey] { [] }

    func decodeNil() -> Bool {
        (try? input.tag(at: position)) == .null
    }

    /// Every integer but `Int` arrives here, from its own `init(from:)`.
    func decode<Value: Decodable>(_ type: Value.Type) throws -> Value {
        var position = position
        guard type != Int.self, let integerType = type as? any FixedWidthInteger.Type else {
            return try input.value(type, at: &position)
        }
        guard let value = integerType.init(exactly: try input.integer(at: &position)) as? Value
        else { throw DamagedFragment() }
        return value
    }
}
