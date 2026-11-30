import AcaiCore

/// Synthetic artifacts for the sequence-diagram suites, which trace calls between types rather than
/// read real sources.
struct SequenceDiagramFixture {

    func method(_ name: String, calls: [CallSite] = []) -> Member {
        Member(name: name, kind: .method, accessLevel: .internal, callSites: calls)
    }

    func initializer(_ name: String, calls: [CallSite] = []) -> Member {
        Member(name: name, kind: .initializer, accessLevel: .internal, callSites: calls)
    }

    func type(_ name: String, kind: TypeKind = .class, accessLevel: AccessLevel = .internal,
              members: [Member]) -> TypeDeclaration {
        TypeDeclaration(id: name, name: name, qualifiedName: name, kind: kind, accessLevel: accessLevel,
                        members: members)
    }

    func artifact(types: [TypeDeclaration], freeFunctions: [Member]) -> CodeArtifact {
        CodeArtifact(
            metadata: .init(sourceLanguage: .swift, filePaths: ["Test.swift"]),
            types: types,
            freestandingFunctions: freeFunctions
        )
    }

    func artifact(types: [TypeDeclaration], relationships: [Relationship] = []) -> CodeArtifact {
        CodeArtifact(
            metadata: .init(sourceLanguage: .swift, filePaths: ["Test.swift"]),
            types: types,
            relationships: relationships
        )
    }
}
