import AcaiCore

struct FidelityViolation: Sendable, Equatable, CustomStringConvertible {
    enum Rule: String, Sendable {
        case location
        case identity
        case type
    }

    let rule: Rule
    let declaration: String
    let detail: String

    var description: String { "[\(rule.rawValue)] \(declaration) — \(detail)" }
}

struct LanguageAllowance: Sendable {
    enum Kind: Sendable {
        /// The reported name, or its tail, where the source never writes it; `keyword` must be in the span.
        case substitutedName(suffix: String, keyword: String)
        /// A character that may follow a type in the source without the reference recording it.
        case unmodelledTypeSuffix(Character)
        case sugaredGenericCollections(array: String, dictionary: String)
        case fieldTypeForwardedToConstructorParameter
        case optionalSpelling(prefix: String, suffix: String)
        case genericArgumentBrackets(open: String, close: String)
        /// A union collapsed to its first member, the rest as arguments, written `open` A `separator` B `close`.
        case unionSpelling(open: String, separator: String, close: String)
        case referenceWrapper(prefix: String, suffix: String)
    }

    let kind: Kind
    let reason: String
}

struct DeclaredLanguageDifference: Sendable {
    var allowances: [LanguageAllowance] = []

    func removing(at index: Int) -> DeclaredLanguageDifference {
        var copy = self
        copy.allowances.remove(at: index)
        return copy
    }

    var substitutedNames: [(suffix: String, keyword: String)] {
        allowances.compactMap {
            guard case let .substitutedName(suffix, keyword) = $0.kind else { return nil }
            return (suffix, keyword)
        }
    }

    func allowsUnmodelledSuffix(_ character: Character) -> Bool {
        allowances.contains {
            guard case let .unmodelledTypeSuffix(suffix) = $0.kind else { return false }
            return suffix == character
        }
    }

    var sugaredCollections: [(array: String, dictionary: String)] {
        allowances.compactMap {
            guard case let .sugaredGenericCollections(array, dictionary) = $0.kind else { return nil }
            return (array, dictionary)
        }
    }

    var forwardsFieldTypesToConstructorParameters: Bool {
        allowances.contains {
            guard case .fieldTypeForwardedToConstructorParameter = $0.kind else { return false }
            return true
        }
    }

    var optionalSpellings: [(prefix: String, suffix: String)] {
        [("", "?")] + allowances.compactMap {
            guard case let .optionalSpelling(prefix, suffix) = $0.kind else { return nil }
            return (prefix, suffix)
        }
    }

    var genericArgumentBrackets: [(open: String, close: String)] {
        [("<", ">")] + allowances.compactMap {
            guard case let .genericArgumentBrackets(open, close) = $0.kind else { return nil }
            return (open, close)
        }
    }

    var unionSpellings: [(open: String, separator: String, close: String)] {
        allowances.compactMap {
            guard case let .unionSpelling(open, separator, close) = $0.kind else { return nil }
            return (open, separator, close)
        }
    }

    var referenceWrappers: [(prefix: String, suffix: String)] {
        allowances.compactMap {
            guard case let .referenceWrapper(prefix, suffix) = $0.kind else { return nil }
            return (prefix, suffix)
        }
    }
}
