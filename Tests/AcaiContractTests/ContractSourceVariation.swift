import Foundation
import AcaiCore

struct ContractSnippet {
    let feature: String
    let language: ContractFeatureCorpus.Language
    let source: String
    let fileName: String
    var parser: any CodeParser

    var stem: String { fileName.components(separatedBy: ".").first ?? language.stem }
}

struct ContractVariedSource {
    var source: String
    var fileName: String
    /// The partner artifacts a joined snippet has to yield besides the original's.
    var appended: [CodeArtifact] = []
}

protocol ContractSourceVariation: Sendable, CustomStringConvertible {
    var name: String { get }
    var kind: String { get }
    var tolerance: ContractEquivalenceTolerance { get }

    func original(of snippet: ContractSnippet) -> ContractSnippet
    func varied(_ snippet: ContractSnippet) -> ContractVariedSource
}

extension ContractSourceVariation {
    var description: String { name }
    var kind: String { name }
    var tolerance: ContractEquivalenceTolerance { .init() }

    func original(of snippet: ContractSnippet) -> ContractSnippet { snippet }
}

/// Both sides use the same parser and extension, so only the case of the name differs.
struct ContractUppercaseExtension: ContractSourceVariation {
    let route: ContractFeatureCorpus.Route

    let kind = "uppercase extension"

    var name: String { "uppercase .\(route.fileExtension.uppercased()) via \(type(of: route.parser))" }

    func original(of snippet: ContractSnippet) -> ContractSnippet {
        ContractSnippet(
            feature: snippet.feature, language: snippet.language, source: snippet.source,
            fileName: "\(snippet.stem).\(route.fileExtension)", parser: route.parser)
    }

    func varied(_ snippet: ContractSnippet) -> ContractVariedSource {
        ContractVariedSource(
            source: snippet.source, fileName: "\(snippet.stem).\(route.fileExtension.uppercased())")
    }
}

struct ContractCarriageReturnLineEndings: ContractSourceVariation {
    let name = "CRLF line endings"

    func varied(_ snippet: ContractSnippet) -> ContractVariedSource {
        let unixEndings = snippet.source.replacingOccurrences(of: "\r\n", with: "\n")
        return ContractVariedSource(
            source: unixEndings.replacingOccurrences(of: "\n", with: "\r\n"), fileName: snippet.fileName)
    }
}

struct ContractLeadingComment: ContractSourceVariation {
    let name = "a leading comment holding é and 🧪"
    var tolerance: ContractEquivalenceTolerance { .init(lineOffset: 1) }

    func varied(_ snippet: ContractSnippet) -> ContractVariedSource {
        ContractVariedSource(
            source: "\(snippet.language.lineComment) é 🧪\n\(snippet.source)", fileName: snippet.fileName)
    }
}

/// No blank line after a comment, where it would detach a doc comment from its declaration.
struct ContractBlankLinesAndTrailingWhitespace: ContractSourceVariation {
    let name = "extra blank lines and trailing whitespace"
    var tolerance: ContractEquivalenceTolerance { .init(ignoresLocations: true) }

    func varied(_ snippet: ContractSnippet) -> ContractVariedSource {
        var lines: [String] = []
        for line in snippet.source.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else {
                lines.append(line)
                continue
            }
            lines.append("\(line)  ")
            let isComment = ["/*", "*", "//", snippet.language.lineComment].contains { trimmed.hasPrefix($0) }
            if !isComment { lines.append("") }
        }
        return ContractVariedSource(source: lines.joined(separator: "\n"), fileName: snippet.fileName)
    }
}

struct ContractJoinPartner: Sendable {
    let feature: String
    let source: String
    let artifact: CodeArtifact
}

struct ContractJoinedSnippet: ContractSourceVariation {
    let partner: ContractJoinPartner
    let partnerComesFirst: Bool

    let kind = "joined snippet"

    var name: String {
        "joined \(partnerComesFirst ? "after" : "before") \(partner.feature)"
    }

    var tolerance: ContractEquivalenceTolerance {
        .init(ignoresLocations: true, ignoresDeclarationOrder: true)
    }

    func varied(_ snippet: ContractSnippet) -> ContractVariedSource {
        let parts = partnerComesFirst ? [partner.source, snippet.source] : [snippet.source, partner.source]
        return ContractVariedSource(
            source: parts.map { $0.hasSuffix("\n") ? $0 : "\($0)\n" }.joined(separator: "\n"),
            fileName: snippet.fileName,
            appended: [partner.artifact])
    }
}

struct ContractDisjointPartner {
    let feature: String
    let language: ContractFeatureCorpus.Language
    let corpus: ContractFeatureCorpus

    func resolved() throws -> ContractJoinPartner {
        let own = try corpus.snippet(feature: feature, language: language)
        let ownNames = names(in: try corpus.artifact(feature: feature, language: language))
        for candidateFeature in corpus.features where candidateFeature != feature {
            guard let candidate = try? corpus.snippet(feature: candidateFeature, language: language),
                  let artifact = try? corpus.artifact(feature: candidateFeature, language: language),
                  !artifact.metadata.hasParseErrors else { continue }
            let candidateNames = names(in: artifact)
            guard candidateNames.isDisjoint(with: ownNames),
                  !candidateNames.contains(where: { own.source.contains($0) }),
                  !ownNames.contains(where: { candidate.source.contains($0) }) else { continue }
            return ContractJoinPartner(
                feature: candidateFeature, source: candidate.source, artifact: artifact)
        }
        throw ContractEquivalenceFailure.noDisjointPartner(feature: feature, language: language.stem)
    }

    /// Relationship endpoints count too, so a name one snippet merely references is not declared by the other.
    private func names(in artifact: CodeArtifact) -> Set<String> {
        var names = Set(artifact.freestandingFunctions.map(\.name) + artifact.globalVariables.map(\.name))
        names.formUnion(artifact.relationships.flatMap { [$0.source, $0.target] })
        var pending = artifact.types
        while let type = pending.popLast() {
            names.formUnion([type.name, type.qualifiedName, type.id])
            names.formUnion(type.members.map(\.name))
            names.formUnion(type.enumCases.map(\.name))
            pending.append(contentsOf: type.nestedTypes)
        }
        return names.filter { !$0.isEmpty }
    }
}
