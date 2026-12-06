import CoreGraphics
import Testing
import AcaiCore
import AcaiDiagram
import AcaiQuality
import AcaiRender
@testable import AcaiApp

@Suite("Diagram Layout Caching")
@MainActor
struct DiagramLayoutCachingTests {

    /// A marquee over the whole canvas, a fit, and one frame lookup per node — the three readers
    /// that each used to cost a layout of their own.
    private func readEveryFrame<Model: LayoutBackedCanvas>(of model: Model) {
        model.selectNodes(in: CGRect(x: -100_000, y: -100_000, width: 200_000, height: 200_000))
        _ = FitToView(nodeIDs: model.allNodeIDs, rect: { model.nodeRect($0) }).transform
        for id in model.allNodeIDs {
            _ = model.nodeFrame(id)
        }
    }

    // MARK: - Call graph

    /// `A.run` calls `B.work`, so the graph has two nodes to lay out.
    private func callGraphArtifact() -> CodeArtifact {
        CodeArtifact(
            metadata: .init(sourceLanguage: .swift, filePaths: ["A.swift"]),
            types: [
                TypeDeclaration(
                    id: "A", name: "A", qualifiedName: "A", kind: .class,
                    accessLevel: .public,
                    members: [
                        Member(name: "run", kind: .method, accessLevel: .internal, callSites: [
                            CallSite(receiver: .type("B"), methodName: "work")
                        ])
                    ],
                    location: SourceLocation(filePath: "Core/A.swift", line: 1, column: 1)
                ),
                TypeDeclaration(
                    id: "B", name: "B", qualifiedName: "B", kind: .class,
                    accessLevel: .public,
                    members: [Member(name: "work", kind: .method, accessLevel: .internal)],
                    location: SourceLocation(filePath: "Core/B.swift", line: 1, column: 1)
                )
            ]
        )
    }

    @Test func callGraphMarqueeFitAndEveryFrameCostOneLayout() throws {
        let model = CallGraphViewModel(artifact: callGraphArtifact(), scope: .wholeCodebase)
        #expect(model.allNodeIDs.count == 2)
        readEveryFrame(of: model)
        #expect(model.layoutStore.buildCount == 1)

        model.moveNode(try #require(model.allNodeIDs.first), to: CGPoint(x: 40, y: 50))
        _ = model.nodeFrame(try #require(model.allNodeIDs.first))
        #expect(model.layoutStore.buildCount == 2)
    }

    // MARK: - Package diagram

    /// `ModuleA` depends on `ModuleB`, so the diagram has two module nodes to lay out.
    private func packageArtifact() -> CodeArtifact {
        CodeArtifact(
            metadata: .init(sourceLanguage: .swift),
            types: [
                TypeDeclaration(
                    id: "A", name: "A", qualifiedName: "A", kind: .class,
                    accessLevel: .public,
                    location: .init(filePath: "Sources/ModuleA/A.swift", line: 1, column: 1)
                ),
                TypeDeclaration(
                    id: "B", name: "B", qualifiedName: "B", kind: .protocol,
                    accessLevel: .public,
                    location: .init(filePath: "Sources/ModuleB/B.swift", line: 1, column: 1)
                )
            ],
            relationships: [Relationship(kind: .conformance, source: "A", target: "B")]
        )
    }

    @Test func packageMarqueeFitAndEveryFrameCostOneLayout() throws {
        let model = PackageDiagramViewModel(artifact: packageArtifact())
        #expect(model.allNodeIDs.count == 2)
        readEveryFrame(of: model)
        #expect(model.layoutStore.buildCount == 1)

        model.moveNode(try #require(model.allNodeIDs.first), to: CGPoint(x: 40, y: 50))
        _ = model.nodeFrame(try #require(model.allNodeIDs.first))
        #expect(model.layoutStore.buildCount == 2)
    }

    // MARK: - State diagram

    /// `Loader.state` moves idle → loading → loaded, so the diagram has several states to lay out.
    private func stateArtifact() -> CodeArtifact {
        let stateProperty = Member(
            name: "state", kind: .property,
            accessLevel: .internal,
            type: TypeReference(name: "State"),
            initialValue: .init(kind: .enumCase, text: "idle")
        )
        let load = Member(
            name: "load", kind: .method,
            accessLevel: .internal,
            assignments: [
                .init(targetName: "state", op: .assign, value: .init(kind: .enumCase, text: "loading")),
                .init(targetName: "state", op: .assign, value: .init(kind: .enumCase, text: "loaded"))
            ]
        )
        return CodeArtifact(
            metadata: .init(sourceLanguage: .swift),
            types: [TypeDeclaration(
                id: "Loader", name: "Loader", qualifiedName: "Loader", kind: .class,
                accessLevel: .public,
                members: [stateProperty, load]
            )]
        )
    }

    @Test func stateMarqueeFitAndEveryFrameCostOneLayout() throws {
        let model = StateDiagramViewModel(
            artifact: stateArtifact(),
            configuration: StateDiagramConfiguration(typeName: "Loader", variableName: "state")
        )
        #expect(model.allNodeIDs.count >= 2)
        readEveryFrame(of: model)
        #expect(model.layoutStore.buildCount == 1)

        model.moveNode(try #require(model.allNodeIDs.first), to: CGPoint(x: 40, y: 50))
        _ = model.nodeFrame(try #require(model.allNodeIDs.first))
        #expect(model.layoutStore.buildCount == 2)
    }

    // MARK: - Sequence diagram

    /// `Service.run` calls `Repository.save`, so a trace from `Service.run` has two participants.
    private func sequenceArtifact() -> CodeArtifact {
        CodeArtifact(
            metadata: .init(sourceLanguage: .swift, filePaths: ["Service.swift"]),
            types: [
                TypeDeclaration(
                    id: "Service", name: "Service", qualifiedName: "Service", kind: .class,
                    accessLevel: .public,
                    members: [
                        Member(name: "run", kind: .method, accessLevel: .internal, callSites: [
                            CallSite(receiver: .type("Repository"), methodName: "save")
                        ])
                    ]
                ),
                TypeDeclaration(
                    id: "Repository", name: "Repository", qualifiedName: "Repository", kind: .class,
                    accessLevel: .public,
                    members: [Member(name: "save", kind: .method, accessLevel: .internal)]
                )
            ]
        )
    }

    @Test func sequenceMarqueeFitAndEveryFrameCostOneLayout() throws {
        let model = SequenceDiagramViewModel(
            artifact: sequenceArtifact(),
            configuration: SequenceDiagramConfiguration(entryTypeName: "Service", entryMethodName: "run")
        )
        #expect(model.allNodeIDs.count == 2)
        readEveryFrame(of: model)
        #expect(model.layoutStore.buildCount == 1)

        model.moveNode(try #require(model.allNodeIDs.first), to: CGPoint(x: 40, y: 50))
        _ = model.nodeFrame(try #require(model.allNodeIDs.first))
        #expect(model.layoutStore.buildCount == 2)
    }
}
