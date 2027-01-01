import CoreGraphics
import Foundation
import SwiftUI
import Testing
import AcaiCore
import AcaiTestSupport
@testable import AcaiApp

@Suite("Layout-backed canvas actions", .timeLimit(.minutes(1)))
@MainActor
struct LayoutBackedCanvasActionsTests {
    private let browser: ProjectBrowserViewModel
    private let diagram: GeneratedDiagram
    private let model: PackageDiagramViewModel
    private let scale = Locked<CGFloat>(1)
    private let offset = Locked<CGPoint>(.zero)
    private let viewportSize = Locked<CGSize>(.zero)

    init() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("acai-canvas-actions-tests-\(UUID().uuidString)", isDirectory: true)
        let store = ProjectStore(
            baseDir: tempDir, analysisStore: AnalysisStore(directory: tempDir.appendingPathComponent("analysis-store")))
        let codebase = Codebase(id: UUID(), name: "C", directoryPath: tempDir.path)
        let project = Project(id: UUID(), title: "P", subtitle: "", codebases: [codebase])
        let artifact = CodeArtifact(
            metadata: .init(sourceLanguage: .swift),
            types: ["ModuleA", "ModuleB"].map { module in
                TypeDeclaration(
                    id: "\(module).T", name: "T", qualifiedName: "\(module).T", kind: .class, accessLevel: .public,
                    location: .init(filePath: "Sources/\(module)/T.swift", line: 1, column: 1)
                )
            }
        )
        store.projects = [project]
        store.artifacts[codebase.id] = artifact
        browser = ProjectBrowserViewModel(store: store)
        let id = try #require(
            browser.diagrams.add(to: project.id, codebaseID: codebase.id, content: .packageDiagram))
        diagram = try #require(store.generatedDiagrams[id])
        model = PackageDiagramViewModel(artifact: artifact)
    }

    private var actions: LayoutBackedCanvasActions<PackageDiagramViewModel> {
        LayoutBackedCanvasActions(
            browser: browser, diagram: diagram, model: model,
            scale: binding(scale), offset: binding(offset), viewportSize: binding(viewportSize)
        )
    }

    private func binding<Value: Sendable>(_ box: Locked<Value>) -> Binding<Value> {
        Binding(get: { box.value }, set: { box.value = $0 })
    }

    private var stored: GeneratedDiagram? { browser.store.generatedDiagrams[diagram.id] }

    @Test func savingStoresTheDraggedPositionsAndTheCanvas() throws {
        let id = try #require(model.allNodeIDs.first)
        model.moveNode(id, to: CGPoint(x: 12, y: 34))
        scale.value = 0.5
        offset.value = CGPoint(x: 7, y: 8)

        actions.savePositions()

        #expect(stored?.nodePositions.mapValues(\.cgPoint) == [id: CGPoint(x: 12, y: 34)])
        #expect(stored?.canvasScale == 0.5)
        #expect(stored?.canvasOffsetX == 7)
        #expect(stored?.canvasOffsetY == 8)
    }

    @Test func fittingUsesTheViewportOfTheMomentItRuns() throws {
        let fitToView = actions.fitToView
        let viewport = CGSize(width: 1000, height: 800)
        viewportSize.value = viewport

        fitToView()

        let expected = try #require(FitToView(
            nodeIDs: model.allNodeIDs, rect: { model.nodeRect($0) }, viewport: viewport
        ).transform)
        #expect(scale.value == expected.scale)
        #expect(offset.value == expected.offset)
        #expect(stored?.canvasOffsetX == Double(expected.offset.x))
    }

    @Test func fittingBeforeTheFirstLayoutChangesNothing() {
        offset.value = CGPoint(x: 7, y: 8)

        actions.fitToView()

        #expect(offset.value == CGPoint(x: 7, y: 8))
        #expect(stored?.canvasOffsetX == diagram.canvasOffsetX)
    }

    @Test func exportingNamesTheImageAfterTheDiagram() {
        actions.exportImage()

        #expect(browser.pendingExport?.filename == "\(diagram.name).png")
    }

    @Test func theFreeformCopyKeepsNodesThatWereNeverDragged() async throws {
        let dragged = try #require(model.allNodeIDs.first)
        model.moveNode(dragged, to: CGPoint(x: 912, y: 834))
        let expected = Set(model.allNodeIDs.compactMap { model.nodePosition($0) }.map { "\($0.x) \($0.y)" })

        actions.saveAsFreeform()
        await browser.pendingOpen?.value

        let copy = try #require(browser.store.freeformDiagrams.values.first)
        #expect(copy.nodes.count == 2)
        #expect(Set(copy.nodes.map { "\($0.positionX) \($0.positionY)" }) == expected)
    }
}
