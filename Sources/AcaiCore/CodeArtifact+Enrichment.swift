// Enrichment passes over a merged `CodeArtifact`, run after per-file parsing + merging (see
// `AnalysisService`). Each pass is pure and order-tolerant; `enriched()` chains them in order.

extension CodeArtifact {

    /// `resolver` supplies each type's language classification, resolved *per type* from its `sourceLanguage`
    /// so a polyglot artifact applies each language's own rules rather than one dominant config. Injected
    /// rather than hard-coded to stay language-agnostic; required, with no empty default. Idempotent.
    public func enriched(using resolver: LanguageConfigurationResolver) -> CodeArtifact {
        enriched(using: resolver, counting: nil, on: ConcurrentShardExecutor.standard)
    }

    func enriched(
        using resolver: LanguageConfigurationResolver, counting counter: TypeFlattenCounter?,
        on executor: any ShardExecutor
    ) -> CodeArtifact {
        enrichedAndIndexed(using: resolver, counting: counter, on: executor).artifact
    }

    /// The enriched artifact with the one index its passes shared, which still describes its types.
    func enrichedAndIndexed(
        using resolver: LanguageConfigurationResolver, counting counter: TypeFlattenCounter?,
        on executor: any ShardExecutor = ConcurrentShardExecutor.standard
    ) -> (artifact: CodeArtifact, index: ArtifactIndex) {
        let merged = resolvingExtensions(counting: counter).resolvingDeferredFieldReads(on: executor)
        let modules = ModuleMap(artifact: merged)
        var index = ArtifactIndex(types: merged.types, counting: counter)
        let enriched = merged
            .resolvingRelationshipNames(in: &index, modules: modules, on: executor)
            .reclassifyingRelationshipKinds(in: index)
            .inferringStructuralEdges(using: resolver, in: index, modules: modules, on: executor)
            // Inference synthesises edges from member and supertype names, so those endpoints need
            // the same resolution — and the same ambiguity reporting — the parsed edges got above.
            // Resolving an already-canonical endpoint is a no-op, so this only adds the diagnostics a
            // single pass would otherwise leave to the next one.
            .resolvingRelationshipNames(in: &index, modules: modules, on: executor)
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
        return resolvingRelationshipNames(
            in: &index, modules: ModuleMap(artifact: self), on: ConcurrentShardExecutor.standard)
    }

    private func resolvingRelationshipNames(
        in index: inout ArtifactIndex, modules: ModuleMap, on executor: any ShardExecutor
    ) -> CodeArtifact {
        var copy = self
        // Edges are looked up through the supertypes, so those come first.
        let ambiguousSupertypes = index.resolveInheritedTypeNames(modules: modules, relationships: relationships)
        var reporter = AmbiguityReporter(recorded: metadata.parseDiagnostics)

        let resolutions = executor.map(relationships) { [index] in $0.resolvingEndpoints(in: index, modules: modules) }
        copy.relationships = resolutions.map(\.edge)
        for resolution in resolutions {
            for name in resolution.ambiguousNames {
                reporter.recordEdge(name, from: resolution.edge.source, at: resolution.location)
            }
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
            using: resolver, in: ArtifactIndex(types: types), modules: ModuleMap(artifact: self),
            on: ConcurrentShardExecutor.standard)
    }

    private func inferringStructuralEdges(
        using resolver: LanguageConfigurationResolver, in index: ArtifactIndex, modules: ModuleMap,
        on executor: any ShardExecutor
    ) -> CodeArtifact {
        let edges = executor.map(index.types) { type in
            let inference = StructuralEdgeInference(
                configuration: resolver.configuration(for: type),
                resolveId: { name, location in
                    index.resolve(name, at: index.site(in: type, filePath: location?.filePath, modules: modules))
                        .canonicalName
                })
            return inference.edges(for: type)
        }

        var copy = self
        copy.relationships = relationships + edges.joined()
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
        resolvingCallSiteReceivers(on: ConcurrentShardExecutor.standard)
    }

    func resolvingCallSiteReceivers(on executor: any ShardExecutor) -> CodeArtifact {
        let resolver = CallSiteReceiverResolver(index: ArtifactIndex(types: types))
        var copy = self
        copy.types = executor.map(types, resolver.resolvingReceivers)
        copy.freestandingFunctions = executor.map(freestandingFunctions) {
            resolver.resolvingReceivers(of: $0, owningTypeID: nil)
        }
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
    struct EndpointResolution: Sendable {
        let edge: Relationship
        /// Shared by several declared types and left as written; an external name is not one of them.
        let ambiguousNames: [String]
        let location: SourceLocation?
    }

    func resolvingEndpoints(in index: ArtifactIndex, modules: ModuleMap) -> EndpointResolution {
        let owner = index.type(id: source)
        let sourceIdentity = owner.map { .resolved(TypeID($0.id)) } ?? index.identity.resolve(source)
        let targetIdentity = index.resolveTarget(of: self, modules: modules)
        var resolved = self
        resolved.source = sourceIdentity.canonicalName
        resolved.target = targetIdentity.canonicalName
        return EndpointResolution(
            edge: resolved,
            ambiguousNames: [sourceIdentity, targetIdentity].compactMap {
                if case .ambiguous(let name) = $0 { name } else { nil }
            },
            location: referenceLocation(declaredAt: owner?.location))
    }

    func referenceLocation(declaredAt declaration: SourceLocation?) -> SourceLocation? {
        guard let origin else { return declaration }
        if let originLine { return SourceLocation(filePath: origin, line: originLine, column: 0) }
        return declaration?.filePath == origin ? declaration : SourceLocation(filePath: origin, line: 0, column: 0)
    }
}
