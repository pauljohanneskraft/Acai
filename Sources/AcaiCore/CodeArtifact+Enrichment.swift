// Enrichment passes over a merged `CodeArtifact`, run after per-file parsing + merging (see
// `AnalysisService`). Each pass is pure and order-tolerant; `enriched()` chains them in order.

extension CodeArtifact {

    /// `resolver` supplies each type's language classification, resolved *per type* from its `sourceLanguage`
    /// so a polyglot artifact applies each language's own rules rather than one dominant config. Injected
    /// rather than hard-coded to stay language-agnostic; required, with no empty default. Idempotent.
    public func enriched(using resolver: LanguageConfigurationResolver) -> CodeArtifact {
        enriched(using: resolver, counting: nil)
    }

    func enriched(
        using resolver: LanguageConfigurationResolver, counting counter: TypeFlattenCounter?
    ) -> CodeArtifact {
        enrichedAndIndexed(using: resolver, counting: counter).artifact
    }

    /// The enriched artifact with the one index its passes shared, which still describes its types.
    func enrichedAndIndexed(
        using resolver: LanguageConfigurationResolver, counting counter: TypeFlattenCounter?
    ) -> (artifact: CodeArtifact, index: ArtifactIndex) {
        let modules = ModuleMap(artifact: self)
        let merged = resolvingExtensions(modules: modules, counting: counter).resolvingDeferredFieldReads()
        var index = ArtifactIndex(types: merged.types, counting: counter)
        let enriched = merged
            .resolvingRelationshipNames(in: &index, modules: modules)
            .reclassifyingRelationshipKinds(in: index)
            .inferringStructuralEdges(using: resolver, in: index, modules: modules)
            // Inference synthesises edges from member and supertype names, so those endpoints need
            // the same resolution — and the same ambiguity reporting — the parsed edges got above.
            // Resolving an already-canonical endpoint is a no-op, so this only adds the diagnostics a
            // single pass would otherwise leave to the next one.
            .resolvingRelationshipNames(in: &index, modules: modules)
            .deduplicatingRelationships()
        return (enriched, index)
    }

    /// Single-language convenience, for a parser's own config or a test fixture. Polyglot callers should
    /// use `enriched(using:)` with a real per-type resolver instead.
    public func enriched(configuration: LanguageConfiguration) -> CodeArtifact {
        enriched(using: LanguageConfigurationResolver(single: configuration))
    }

    // MARK: - Relationship name → id resolution

    /// Rewrites relationship `source`/`target` and `inheritedTypes` names to canonical type ids, recursing
    /// into `nestedTypes`. Runs in the language-agnostic pipeline so every language gets consistent
    /// qualified names, not just tree-sitter extractors that opt in.
    public func resolvingRelationshipNames() -> CodeArtifact {
        var index = ArtifactIndex(types: types)
        return resolvingRelationshipNames(in: &index, modules: ModuleMap(artifact: self))
    }

    private func resolvingRelationshipNames(in index: inout ArtifactIndex, modules: ModuleMap) -> CodeArtifact {
        var copy = self
        // Edges are looked up through the supertypes, so those come first.
        let ambiguousSupertypes = index.resolveInheritedTypeNames(modules: modules, relationships: relationships)
        var reporter = AmbiguityReporter(recorded: metadata.parseDiagnostics)

        copy.relationships = relationships.map { rel in
            var resolved = rel
            let owner = index.type(id: rel.source)
            let source = owner.map { .resolved(TypeID($0.id)) } ?? index.identity.resolve(rel.source)
            let target = index.resolveTarget(of: rel, modules: modules)
            resolved.source = source.canonicalName
            resolved.target = target.canonicalName
            // Only ambiguous names (shared by several declared types, left unresolved) are flagged;
            // genuinely external references (`.external`) are the normal case.
            let location = rel.referenceLocation(declaredAt: owner?.location)
            for endpoint in [source, target] {
                if case .ambiguous(let name) = endpoint {
                    reporter.recordEdge(name, from: resolved.source, at: location)
                }
            }
            return resolved
        }
        for (name, type) in ambiguousSupertypes { reporter.recordSupertype(name, of: type) }
        copy.types = index.applyingInheritedTypes(to: types)
        copy.metadata.parseDiagnostics.append(contentsOf: reporter.diagnostics)
        return copy
    }

    // MARK: - Inheritance vs conformance (in-codebase only)

    /// Reclassifies an `.inheritance` edge to `.conformance` when its target resolves
    /// to a `protocol`/`interface` declared in this codebase. External first-parents are
    /// left as-is.
    public func reclassifyingRelationshipKinds() -> CodeArtifact {
        reclassifyingRelationshipKinds(in: ArtifactIndex(types: types))
    }

    private func reclassifyingRelationshipKinds(in index: ArtifactIndex) -> CodeArtifact {
        let protocolIds = Set(
            index.types
                .filter { $0.kind == .protocol || $0.kind == .interface }
                .map(\.id))
        guard !protocolIds.isEmpty else { return self }
        var copy = self
        copy.relationships = relationships.map { rel in
            guard rel.kind == .inheritance, protocolIds.contains(rel.target) else { return rel }
            var resolved = rel
            resolved.kind = .conformance
            return resolved
        }
        return copy
    }

    // MARK: - Inferred structural edges

    /// Adds composition/aggregation edges from property types, dependency edges from
    /// method/initializer signatures, and a dependency edge for `typealias` targets.
    /// `resolver` classifies primitive/collection type names *per type* from its own language, so a
    /// polyglot artifact doesn't misclassify one language's collections under another's rules.
    public func inferringStructuralEdges(using resolver: LanguageConfigurationResolver) -> CodeArtifact {
        inferringStructuralEdges(
            using: resolver, in: ArtifactIndex(types: types), modules: ModuleMap(artifact: self))
    }

    private func inferringStructuralEdges(
        using resolver: LanguageConfigurationResolver, in index: ArtifactIndex, modules: ModuleMap
    ) -> CodeArtifact {
        var edges: [Relationship] = []
        for type in index.types {
            let inference = StructuralEdgeInference(
                configuration: resolver.configuration(for: type),
                resolveId: { name, location in
                    index.resolve(name, at: index.site(in: type, filePath: location?.filePath, modules: modules))
                        .canonicalName
                })
            edges.append(contentsOf: inference.edges(for: type))
        }

        var copy = self
        copy.relationships = relationships + edges
        return copy
    }

    // MARK: - Dedup + redundancy removal

    /// Removes exact-duplicate edges and weaker inferred edges where a stronger explicit
    /// relationship already covers the same pair.
    public func deduplicatingRelationships() -> CodeArtifact {
        var copy = self
        copy.relationships = RelationshipDeduplicator().reduced(relationships)
        return copy
    }

    // MARK: - Deferred call-site receiver resolution (cross-file + multi-hop)

    /// Promotes each deferred call-site receiver to `.type` where the merged project proves it.
    ///
    /// Unlike the rest of `enriched(using:)` (run per-language-group before the final merge), this needs
    /// every file project-wide, so `AnalysisService.analyzeProject` calls it once after all specs are
    /// merged. Idempotent.
    public func resolvingCallSiteReceivers() -> CodeArtifact {
        let resolver = CallSiteReceiverResolver(index: ArtifactIndex(types: types))

        func resolvingCallSites(of member: Member, owningTypeID: String?) -> [CallSite] {
            member.callSites.map { site in
                var copy = site
                copy.receiver = resolver.resolved(site.receiver, in: member, owningTypeID: owningTypeID)
                return copy
            }
        }
        func resolvingMembers(_ members: [Member], owningTypeID: String?) -> [Member] {
            members.map { member in
                var copy = member
                copy.callSites = resolvingCallSites(of: member, owningTypeID: owningTypeID)
                return copy
            }
        }
        func resolvingTypes(_ types: [TypeDeclaration]) -> [TypeDeclaration] {
            types.map { type in
                var copy = type
                copy.members = resolvingMembers(type.members, owningTypeID: type.id)
                copy.nestedTypes = resolvingTypes(type.nestedTypes)
                return copy
            }
        }

        var copy = self
        copy.types = resolvingTypes(types)
        // Freestanding functions have no enclosing type, so `.ownProperty` never applies here.
        copy.freestandingFunctions = resolvingMembers(freestandingFunctions, owningTypeID: nil)
        return copy
    }

    // MARK: - Flattening

    /// A flat list of every type incl. nested ones (nested copies have `nestedTypes`
    /// cleared). Ids are already fully qualified, so they remain unique.
    public func flattened() -> [TypeDeclaration] {
        types.flattenedTree(counting: nil)
    }
}

private extension Relationship {
    func referenceLocation(declaredAt declaration: SourceLocation?) -> SourceLocation? {
        guard let origin else { return declaration }
        if let originLine { return SourceLocation(filePath: origin, line: originLine, column: 0) }
        return declaration?.filePath == origin ? declaration : SourceLocation(filePath: origin, line: 0, column: 0)
    }
}
