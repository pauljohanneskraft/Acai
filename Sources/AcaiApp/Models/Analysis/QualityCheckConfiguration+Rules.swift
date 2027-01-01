import Foundation
import AcaiQuality
import Yams

extension QualityCheckConfiguration {
    func loadRules() throws -> QualityRules {
        try ScopedResourceAccess(path: rulesPath, bookmark: securityScopedBookmark).withResolvedURL { url in
            let yaml = try String(contentsOf: url, encoding: .utf8)
            do {
                return try YAMLDecoder().decode(QualityRules.self, from: yaml)
            } catch {
                if let refusal = UnsupportedRulesVersion(unwrapping: error) { throw refusal }
                throw error
            }
        }
    }
}
