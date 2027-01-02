import ArgumentParser
import AcaiCore
import AcaiLibrary

/// One side of a `diff`: a stored artifact reference, or a source directory to analyze.
struct DiffSide: Sendable {
    let ref: String?
    let source: String?
    let language: [LanguageOption]
    var store: FragmentStore?
    let generated: GeneratedScope

    func validate(named name: String) throws {
        if ref == nil && source == nil {
            throw ValidationError("Specify the \(name) side: a positional artifact or --source-\(name).")
        }
        if ref != nil && source != nil {
            throw ValidationError(
                "For the \(name) side, give either a positional artifact or --source-\(name), not both.")
        }
    }

    func artifact(sharing parses: SharedParses) async throws -> CodeArtifact {
        let artifact = try await ArtifactRequest(
            from: ref, source: source, language: language, store: store,
            service: AnalysisService.standard.sharing(parses)
        ).resolve()
        return generated.applied(to: artifact)
    }
}

/// Both sides of a `diff`, resolved concurrently, parsing a file both sides hold unchanged only once.
struct DiffSides: Sendable {
    typealias Load = @Sendable (DiffSide, SharedParses) async throws -> CodeArtifact

    let old: DiffSide
    let new: DiffSide
    let load: Load

    init(old: DiffSide, new: DiffSide, load: @escaping Load = { try await $0.artifact(sharing: $1) }) {
        self.old = old
        self.new = new
        self.load = load
    }

    func resolved() async throws -> (old: CodeArtifact, new: CodeArtifact) {
        let parses = SharedParses()
        async let oldArtifact = load(old, parses)
        async let newArtifact = load(new, parses)
        return (old: try await oldArtifact, new: try await newArtifact)
    }
}
