import Foundation
import AcaiCore

struct ContractEquivalenceTolerance: Equatable {
    /// Lines the variation moves every declaration by; columns always have to stay put.
    var lineOffset = 0
    var ignoresLocations = false
    var ignoresDeclarationOrder = false

    /// ``lineOffset`` applies to the original's side alone, where it would otherwise cancel out.
    var variedSide: ContractEquivalenceTolerance {
        var tolerance = self
        tolerance.lineOffset = 0
        return tolerance
    }
}

struct ContractJSONRewriter {
    let tolerance: ContractEquivalenceTolerance
    let erasedPath = "<path>"

    /// `Relationship.origin` is the declaring file, which `Relationship`'s own `==` ignores.
    let pathKeys: Set<String> = ["filePath", "origin"]

    /// Members and modifiers are not listed: their source order is part of what is checked.
    let unorderedKeys: Set<String> = [
        "types", "relationships", "freestandingFunctions", "globalVariables", "parseDiagnostics"
    ]

    func rewritten(_ node: ContractJSON, key: String? = nil) -> ContractJSON {
        switch node {
        case .object(let fields):
            return .object(rewritten(fields: fields))
        case .array(let elements):
            return .array(rewritten(elements: elements, key: key))
        case .string where pathKeys.contains(key ?? ""):
            return .string(erasedPath)
        default:
            return node
        }
    }

    private func rewritten(elements: [ContractJSON], key: String?) -> [ContractJSON] {
        let rewritten = elements.map { self.rewritten($0, key: key) }
        if key == "filePaths" {
            return rewritten.isEmpty ? [] : [.string(erasedPath)]
        }
        guard tolerance.ignoresDeclarationOrder, unorderedKeys.contains(key ?? "") else { return rewritten }
        return rewritten.sorted { $0.canonicalText < $1.canonicalText }
    }

    private func rewritten(fields: [String: ContractJSON]) -> [String: ContractJSON] {
        var result = fields.reduce(into: [String: ContractJSON]()) { result, field in
            result[field.key] = rewritten(field.value, key: field.key)
        }
        let isLocation = fields["filePath"] != nil && fields["line"] != nil && fields["column"] != nil
        let isOrigin = fields["filePath"] != nil && fields["line"] != nil && !isLocation
        let lineKeys = isLocation ? ["line", "endLine"] : isOrigin ? ["line"] : ["originLine"]
        if tolerance.ignoresLocations {
            for key in lineKeys { result[key] = nil }
            if isLocation { result["column"] = nil }
            return result
        }
        for key in lineKeys {
            guard case .number(let value)? = result[key] else { continue }
            result[key] = .number(value + Double(tolerance.lineOffset))
        }
        return result
    }
}

struct ContractArtifactProjection: Equatable, CustomStringConvertible {
    let json: ContractJSON

    init(artifact: CodeArtifact, tolerance: ContractEquivalenceTolerance = .init()) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(artifact)
        let tree = try JSONDecoder().decode(ContractJSON.self, from: data)
        json = ContractJSONRewriter(tolerance: tolerance).rewritten(tree)
    }

    init(union artifacts: [CodeArtifact], tolerance: ContractEquivalenceTolerance) throws {
        guard var merged = artifacts.first else { throw ContractEquivalenceFailure.emptyUnion }
        for artifact in artifacts.dropFirst() {
            merged.types += artifact.types
            merged.relationships += artifact.relationships
            merged.freestandingFunctions += artifact.freestandingFunctions
            merged.globalVariables += artifact.globalVariables
            merged.metadata.filePaths += artifact.metadata.filePaths
            merged.metadata.parseDiagnostics += artifact.metadata.parseDiagnostics
        }
        try self.init(artifact: merged, tolerance: tolerance)
    }

    var description: String { json.canonicalText }
}

enum ContractEquivalenceFailure: Error, CustomStringConvertible {
    case emptyUnion
    case noDisjointPartner(feature: String, language: String)

    var description: String {
        switch self {
        case .emptyUnion:
            return "a joined snippet was compared against no artifacts at all"
        case .noDisjointPartner(let feature, let language):
            return "no other \(language) snippet declares names disjoint from '\(feature)', so the "
                + "join variation has nothing to append; it is skipped for this snippet."
        }
    }
}
