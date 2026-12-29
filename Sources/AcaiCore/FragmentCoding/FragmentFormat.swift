/// The compact binary form of a stored fragment: this version byte, a table of every distinct string, then
/// one value. Object fields carry their coding key, so a field added or dropped reads as in JSON.
enum FragmentFormat {
    static let version: UInt8 = 1

    /// The first byte of each value.
    enum Tag: UInt8 {
        /// Payload: none.
        case null, no, yes
        /// Payload: a variable-length number, sign in the lowest bit.
        case integer
        /// Payload: the bit pattern, little-endian.
        case double
        /// Payload: an index into the string table.
        case string
        /// Payload: a four-byte length, then the values; an object's are each preceded by the index of their key.
        case array, object
    }
}

struct FragmentCodingUnsupported: Error {
    let codingPath: [any CodingKey]
}

extension UInt64 {
    /// Small magnitudes of either sign become small numbers.
    init(zigzag value: Int64) {
        self = UInt64(bitPattern: (value << 1) ^ (value >> 63))
    }

    var unzigzagged: Int64 {
        Int64(bitPattern: self >> 1) ^ -Int64(bitPattern: self & 1)
    }
}
