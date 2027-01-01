import ArgumentParser
import Foundation
import AcaiCore
import AcaiQuality
import Yams

extension QualityRules {
    /// Decodes a rules file, wrapping decode errors in a `ValidationError` so the CLI surfaces a
    /// clean message rather than a raw dump.
    init(yaml: String) throws {
        do {
            self = try YAMLDecoder().decode(QualityRules.self, from: yaml)
        } catch {
            if let refusal = UnsupportedRulesVersion(unwrapping: error) {
                throw ValidationError(refusal.description)
            }
            if let decoding = error as? DecodingError {
                throw ValidationError("Invalid rules file: \(decoding.readableDescription)")
            }
            throw ValidationError("Invalid rules file: \(error)")
        }
    }

    init(contentsOf path: String) throws {
        try self.init(yaml: String(contentsOf: URL(fileURLWithPath: path), encoding: .utf8))
    }
}
