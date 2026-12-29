import Foundation
import Testing
@testable import AcaiCore

@Suite("Fragment coding", .timeLimit(.minutes(1)))
struct FragmentCodingTests {

    private struct Everything: Codable, Equatable {
        enum Choice: Codable, Equatable {
            case plain
            case payload(String, count: Int)
        }

        var text = "Açaí \u{0} 🍇"
        var empty = ""
        var integers = [0, 1, -1, 127, -128, 128, .max, .min]
        var small: UInt8 = 255
        var wide: Int64 = .min
        var double = -0.1
        var date = Date(timeIntervalSinceReferenceDate: 788_918_400.123_456_7)
        var flags = [true, false]
        var missing: String?
        var present: String? = "present"
        var sparse: [Int?] = [nil, 1, nil]
        var nested: [String: [Choice]] = ["a": [.plain, .payload("x", count: 2)], "b": []]
        var tail = 7
    }

    private struct Renamed: Codable, Equatable {
        var tail: Int
        var text: String
        var added: String?
    }

    @Test func everyKindOfValueSurvives() throws {
        let value = Everything()
        #expect(try FragmentDecoder().decode(Everything.self, from: FragmentEncoder().encode(value)) == value)
    }

    @Test func fieldsAreFoundByNameInAnyOrder() throws {
        let data = try FragmentEncoder().encode(Everything())
        let decoded = try FragmentDecoder().decode(Renamed.self, from: data)
        #expect(decoded == Renamed(tail: 7, text: Everything().text, added: nil))
    }

    @Test func aMissingFieldOrAnotherTypeThrows() throws {
        let data = try FragmentEncoder().encode(Renamed(tail: 1, text: "x", added: nil))
        #expect(throws: DecodingError.self) { try FragmentDecoder().decode(Everything.self, from: data) }
        #expect(throws: (any Error).self) { try FragmentDecoder().decode([String].self, from: data) }
    }

    @Test func aNumberTooLargeToStoreThrowsInsteadOfWrapping() {
        #expect(throws: (any Error).self) { try FragmentEncoder().encode([UInt64.max]) }
    }

    /// Whatever a crash or a full disk leaves behind must read as damaged, never trap.
    @Test func damagedBytesNeverTrap() throws {
        let data = try FragmentEncoder().encode(Everything())
        for length in 0..<data.count {
            let cut = data.prefix(length)
            #expect(throws: (any Error).self) { try FragmentDecoder().decode(Everything.self, from: cut) }
        }
        for index in data.indices {
            for replacement in [0x00, 0x7F, 0x80, 0xFF] as [UInt8] {
                var damaged = data
                damaged[index] = replacement
                _ = try? FragmentDecoder().decode(Everything.self, from: damaged)
            }
        }
        var otherVersion = data
        otherVersion[0] = FragmentFormat.version + 1
        #expect(throws: (any Error).self) { try FragmentDecoder().decode(Everything.self, from: otherVersion) }
    }
}
