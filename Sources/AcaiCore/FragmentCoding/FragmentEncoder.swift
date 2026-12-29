import Foundation

struct FragmentEncoder {
    func encode(_ value: some Encodable) throws -> Data {
        let output = FragmentOutput()
        try output.write(value, codingPath: [])
        output.close(to: 0)
        return output.data
    }
}

/// Values are appended as they are encoded, so a container is closed as soon as an outer one is written to.
private final class FragmentOutput {
    private var body: [UInt8] = []
    private var strings: [String: Int] = [:]
    private var stringTable: [UInt8] = []
    /// Where the length of each container still being written goes.
    private var openLengths: [Int] = []

    var depth: Int { openLengths.count }

    var data: Data {
        var head: [UInt8] = [FragmentFormat.version]
        head.append(variable: UInt64(strings.count))
        return Data(head + stringTable + body)
    }

    func open(_ tag: FragmentFormat.Tag) -> Int {
        body.append(tag.rawValue)
        openLengths.append(body.count)
        body.append(contentsOf: [0, 0, 0, 0])
        return depth
    }

    func close(to depth: Int) {
        while openLengths.count > depth {
            let start = openLengths.removeLast()
            let length = UInt32(body.count - start - 4)
            for byte in 0..<4 {
                body[start + byte] = UInt8(truncatingIfNeeded: length >> (8 * UInt32(byte)))
            }
        }
    }

    func write(key: String) {
        body.append(variable: UInt64(index(of: key)))
    }

    func writeNil() {
        body.append(FragmentFormat.Tag.null.rawValue)
    }

    func write<Value: Encodable>(_ value: Value, codingPath: [any CodingKey]) throws {
        if Value.self == String.self, let string = value as? String {
            body.append(FragmentFormat.Tag.string.rawValue)
            body.append(variable: UInt64(index(of: string)))
        } else if Value.self == Bool.self, let bool = value as? Bool {
            body.append((bool ? FragmentFormat.Tag.yes : .no).rawValue)
        } else if Value.self == Int.self, let integer = value as? Int {
            write(Int64(integer))
        } else if Value.self == Double.self, let double = value as? Double {
            body.append(FragmentFormat.Tag.double.rawValue)
            for byte in 0..<8 {
                body.append(UInt8(truncatingIfNeeded: double.bitPattern >> (8 * UInt64(byte))))
            }
        } else {
            let depth = depth
            try value.encode(to: FragmentValueEncoder(output: self, codingPath: codingPath))
            close(to: depth)
        }
    }

    func write(_ integer: Int64) {
        body.append(FragmentFormat.Tag.integer.rawValue)
        body.append(variable: UInt64(zigzag: integer))
    }

    private func index(of string: String) -> Int {
        if let known = strings[string] { return known }
        let index = strings.count
        strings[string] = index
        stringTable.append(variable: UInt64(string.utf8.count))
        stringTable.append(contentsOf: string.utf8)
        return index
    }
}

extension [UInt8] {
    fileprivate mutating func append(variable value: UInt64) {
        var rest = value
        while rest >= 0x80 {
            append(UInt8(truncatingIfNeeded: rest) | 0x80)
            rest >>= 7
        }
        append(UInt8(rest))
    }
}

private struct FragmentValueEncoder: Encoder {
    let output: FragmentOutput
    let codingPath: [any CodingKey]
    var userInfo: [CodingUserInfoKey: Any] { [:] }

    func container<Key: CodingKey>(keyedBy type: Key.Type) -> KeyedEncodingContainer<Key> {
        KeyedEncodingContainer(ObjectEncoder<Key>(
            output: output, codingPath: codingPath, depth: output.open(.object)))
    }

    func unkeyedContainer() -> any UnkeyedEncodingContainer {
        ArrayEncoder(output: output, codingPath: codingPath, depth: output.open(.array))
    }

    func singleValueContainer() -> any SingleValueEncodingContainer {
        ScalarEncoder(output: output, codingPath: codingPath)
    }
}

private struct ObjectEncoder<Key: CodingKey>: KeyedEncodingContainerProtocol {
    let output: FragmentOutput
    let codingPath: [any CodingKey]
    let depth: Int

    private func begin(_ key: Key) {
        output.close(to: depth)
        output.write(key: key.stringValue)
    }

    func encodeNil(forKey key: Key) {
        begin(key)
        output.writeNil()
    }

    func encode<Value: Encodable>(_ value: Value, forKey key: Key) throws {
        begin(key)
        try output.write(value, codingPath: codingPath)
    }

    func nestedContainer<Nested: CodingKey>(
        keyedBy type: Nested.Type, forKey key: Key
    ) -> KeyedEncodingContainer<Nested> {
        begin(key)
        return FragmentValueEncoder(output: output, codingPath: codingPath).container(keyedBy: type)
    }

    func nestedUnkeyedContainer(forKey key: Key) -> any UnkeyedEncodingContainer {
        begin(key)
        return FragmentValueEncoder(output: output, codingPath: codingPath).unkeyedContainer()
    }

    func superEncoder() -> any Encoder {
        output.close(to: depth)
        output.write(key: "super")
        return FragmentValueEncoder(output: output, codingPath: codingPath)
    }

    func superEncoder(forKey key: Key) -> any Encoder {
        begin(key)
        return FragmentValueEncoder(output: output, codingPath: codingPath)
    }
}

private struct ArrayEncoder: UnkeyedEncodingContainer {
    let output: FragmentOutput
    let codingPath: [any CodingKey]
    let depth: Int
    private(set) var count = 0

    init(output: FragmentOutput, codingPath: [any CodingKey], depth: Int) {
        self.output = output
        self.codingPath = codingPath
        self.depth = depth
    }

    private mutating func begin() {
        output.close(to: depth)
        count += 1
    }

    mutating func encodeNil() {
        begin()
        output.writeNil()
    }

    mutating func encode<Value: Encodable>(_ value: Value) throws {
        begin()
        try output.write(value, codingPath: codingPath)
    }

    mutating func nestedContainer<Nested: CodingKey>(keyedBy type: Nested.Type) -> KeyedEncodingContainer<Nested> {
        begin()
        return FragmentValueEncoder(output: output, codingPath: codingPath).container(keyedBy: type)
    }

    mutating func nestedUnkeyedContainer() -> any UnkeyedEncodingContainer {
        begin()
        return FragmentValueEncoder(output: output, codingPath: codingPath).unkeyedContainer()
    }

    mutating func superEncoder() -> any Encoder {
        begin()
        return FragmentValueEncoder(output: output, codingPath: codingPath)
    }
}

private struct ScalarEncoder: SingleValueEncodingContainer {
    let output: FragmentOutput
    let codingPath: [any CodingKey]

    func encodeNil() {
        output.writeNil()
    }

    /// Every integer but `Int` arrives here, from its own `encode(to:)`.
    func encode<Value: Encodable>(_ value: Value) throws {
        guard Value.self != Int.self, let integer = value as? any FixedWidthInteger else {
            return try output.write(value, codingPath: codingPath)
        }
        guard let number = Int64(exactly: integer) else { throw FragmentCodingUnsupported(codingPath: codingPath) }
        output.write(number)
    }
}
