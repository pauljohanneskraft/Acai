/// A seed-free 128-bit FNV-1a digest, so the same input has the same name in every process.
struct ContentDigest: Hashable, Sendable {
    private var high: UInt64 = 0x6c62_272e_07bb_0142
    private var low: UInt64 = 0x62b8_2175_6295_c58d

    init(of parts: String...) {
        for part in parts { combine(part) }
    }

    /// Prefixed with its length, so moving a character from one part to the next changes the digest.
    mutating func combine(_ part: some StringProtocol) {
        combine(part.utf8)
    }

    mutating func combine(_ bytes: some Collection<UInt8>) {
        var count = UInt64(bytes.count)
        for _ in 0..<8 {
            mix(UInt8(truncatingIfNeeded: count))
            count >>= 8
        }
        let mixed: Void? = bytes.withContiguousStorageIfAvailable { buffer in
            for byte in buffer { mix(byte) }
        }
        guard mixed == nil else { return }
        for byte in bytes { mix(byte) }
    }

    /// Multiplies by the FNV prime, 2^88 + 0x13B.
    private mutating func mix(_ byte: UInt8) {
        let mixed = low ^ UInt64(byte)
        let product = mixed.multipliedFullWidth(by: 0x13B)
        high = high &* 0x13B &+ product.high &+ (mixed << 24)
        low = product.low
    }
}

extension ContentDigest: Codable {
    var hex: String { high.paddedHex + low.paddedHex }

    init?(hex: String) {
        guard hex.utf8.count == 32,
              let high = UInt64(hex.prefix(16), radix: 16),
              let low = UInt64(hex.suffix(16), radix: 16)
        else { return nil }
        self.high = high
        self.low = low
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let digest = ContentDigest(hex: try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "not a digest")
        }
        self = digest
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(hex)
    }
}

extension UInt64 {
    fileprivate var paddedHex: String {
        let digits = String(self, radix: 16)
        return String(repeating: "0", count: 16 - digits.count) + digits
    }
}
