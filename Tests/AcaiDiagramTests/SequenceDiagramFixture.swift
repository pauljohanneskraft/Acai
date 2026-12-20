import AcaiCore

struct SequenceDiagramFixture {

    func method(_ name: String, calls: [CallSite] = []) -> Member {
        Member(name: name, kind: .method, accessLevel: .internal, callSites: calls)
    }

    func initializer(_ name: String, parameterCount: Int = 0, calls: [CallSite] = []) -> Member {
        Member(
            name: name, kind: .initializer, accessLevel: .internal,
            parameters: (0..<parameterCount).map { Parameter(internalName: "p\($0)") }, callSites: calls)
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
