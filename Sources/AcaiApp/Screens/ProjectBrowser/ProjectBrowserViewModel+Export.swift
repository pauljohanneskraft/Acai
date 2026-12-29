import Foundation
import SwiftUI
import AcaiLibrary
import AcaiCore
import AcaiDiagram
import UniformTypeIdentifiers

@MainActor
protocol DiagramImageExporting {
    func exportPNGData(scale: CGFloat) throws -> Data
}

/// The payload behind the single `.fileExporter` modifier in `ProjectBrowserView`, shared by
/// image/DOT/Mermaid export.
struct PendingExport: Identifiable {
    let id = UUID()
    let filename: String
    let contentType: UTType
    let data: Data
}

/// Wraps raw bytes so `PendingExport`'s PNG/DOT/Mermaid payloads can all drive the same
/// `.fileExporter` call regardless of content type.
struct ExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

// MARK: - DOT Export & Freeform Diagram Conversion

extension ProjectBrowserViewModel {

    /// Shared by every generated-diagram view so the render/error handling lives in one place.
    func exportImage(named name: String, using exporter: any DiagramImageExporting) {
        do {
            let data = try exporter.exportPNGData(scale: 2)
            pendingExport = PendingExport(filename: "\(name).png", contentType: .png, data: data)
        } catch {
            store.report(.app("Error.ProjectBrowserViewModel.ImageExportFailed \(error.localizedDescription)"))
        }
    }

    // MARK: DOT Export

    func generateDOT(for codebaseID: UUID) async -> String {
        guard let codebase = codebase(for: codebaseID) else { return "digraph Acai { }" }

        if let artifact = artifact(for: codebaseID) {
            return ClassDiagramDOTRenderer(options: exportOptions(for: artifact))
                .generate(from: hidingGeneratedTypes(artifact))
        }

        do {
            let access = ScopedResourceAccess(path: codebase.directoryPath, bookmark: codebase.securityScopedBookmark)
            return try await access.withResolvedURL { url in
                let artifact = try await AnalysisService.standard.analyzeProject(at: url, allowedLanguages: [])
                return ClassDiagramDOTRenderer(options: exportOptions(for: artifact))
                    .generate(from: hidingGeneratedTypes(artifact))
            }
        } catch {
            store.report(.app("Error.ProjectBrowserViewModel.DOTAnalysisFailed \(error.localizedDescription)"))
            return "digraph Acai { label=\"No analysis available\" }"
        }
    }

    private func exportOptions(for artifact: CodeArtifact) -> ClassDiagramOptions {
        ClassDiagramOptions(
            theme: DiagramThemeSelection.currentExportTheme,
            languages: artifact.standardLanguageResolver
        )
    }

    private func hidingGeneratedTypes(_ artifact: CodeArtifact) -> CodeArtifact {
        artifact.filteringGeneratedTypes(using: artifact.standardLanguageResolver)
    }

    func exportDOT(for codebaseID: UUID) async {
        let dot = await generateDOT(for: codebaseID)
        let name = codebase(for: codebaseID)?.name ?? "diagram"
        pendingExport = PendingExport(filename: "\(name).dot", contentType: .plainText, data: Data(dot.utf8))
    }

    // MARK: Mermaid Export

    func generateMermaid(for codebaseID: UUID) async -> String {
        guard let codebase = codebase(for: codebaseID) else { return "classDiagram\n" }

        if let artifact = artifact(for: codebaseID) {
            return ClassDiagramMermaidRenderer(options: exportOptions(for: artifact))
                .generate(from: hidingGeneratedTypes(artifact))
        }

        do {
            let access = ScopedResourceAccess(path: codebase.directoryPath, bookmark: codebase.securityScopedBookmark)
            return try await access.withResolvedURL { url in
                let artifact = try await AnalysisService.standard.analyzeProject(at: url, allowedLanguages: [])
                return ClassDiagramMermaidRenderer(options: exportOptions(for: artifact))
                    .generate(from: hidingGeneratedTypes(artifact))
            }
        } catch {
            store.report(
                .app("Error.ProjectBrowserViewModel.MermaidAnalysisFailed \(error.localizedDescription)"))
            return "classDiagram\n"
        }
    }

    func exportMermaid(for codebaseID: UUID) async {
        let mermaid = await generateMermaid(for: codebaseID)
        let name = codebase(for: codebaseID)?.name ?? "diagram"
        pendingExport = PendingExport(filename: "\(name).mmd", contentType: .plainText, data: Data(mermaid.utf8))
    }

    // MARK: Codebase Atlas Export

    /// Routed through `store.activityCenter.run` (same as `reindex`) so it shows up as the
    /// codebase row's spinner.
    @discardableResult
    func exportAtlas(for codebaseID: UUID) async -> OperationOutcome {
        guard let codebase = codebase(for: codebaseID) else { return .cancelled }
        guard let artifact = artifact(for: codebaseID) else {
            store.report(.app("Error.ProjectBrowserViewModel.AtlasNotIndexed \(codebase.name)"))
            return .failed
        }
        await ensureAnalysisLoaded(codebaseID: codebaseID)
        guard let analysis = analysis(for: codebaseID) else {
            store.report(.app("Error.ProjectBrowserViewModel.AtlasAnalysisNotReady \(codebase.name)"))
            return .failed
        }
        guard let projectID = projectID(for: codebaseID) else { return .cancelled }

        let diagrams = generatedDiagramsForProject(projectID).filter { $0.codebaseID == codebaseID }
        let export = CodebaseAtlasExport(
            codebase: codebase, artifact: artifact, diagrams: diagrams, analysis: analysis)

        do {
            let data = try await store.activityCenter.run(
                title: .app("Activity.ExportingAtlas \(codebase.name)"),
                kind: .other(systemImage: "doc.richtext"),
                subject: .codebase(codebaseID),
                resumption: .exportAtlas(codebaseID: codebaseID)
            ) {
                try await export.build()
            }
            // Cancelled before finishing: don't queue a result we discarded.
            guard let data else { return .cancelled }
            pendingExport = PendingExport(filename: "\(codebase.name).pdf", contentType: .pdf, data: data)
            return .completed
        } catch {
            store.report(.app("Error.ProjectBrowserViewModel.AtlasExportFailed \(error.localizedDescription)"))
            return .failed
        }
    }

    // MARK: Save as Freeform Diagram

    func saveAsFreeformDiagram(
        id diagramId: UUID,
        positions: [String: CGPoint],
        scale: CGFloat,
        offset: CGPoint
    ) {
        guard let diagram = generatedDiagram(for: diagramId),
              let pIdx = store.projects.firstIndex(where: { $0.generatedDiagramIDs.contains(diagramId) }),
              let semantic = store.artifact(for: diagram.codebaseID) else { return }

        // Flatten to the same node ids the diagram was rendered with — the `positions` dict is keyed
        // by them. Generated-type filtering stays conditional on the diagram's own configuration.
        var artifact = CodebaseAnalyzer().flattenedForDisplay(semantic)

        // Sequence diagrams have no class configuration; default to hiding generated types.
        let hideGeneratedTypes = diagram.classConfiguration?.hideGeneratedTypes ?? true
        if hideGeneratedTypes {
            artifact = artifact.filteringGeneratedTypes(using: artifact.standardLanguageResolver)
        }
        let freeformDiagram = diagram.convertToFreeform(
            artifact: artifact,
            positions: positions,
            scale: scale,
            offset: offset
        )
        store.projects[pIdx].freeformDiagramIDs.append(freeformDiagram.id)
        store.saveFreeformDiagram(freeformDiagram)
        persistChanges(to: store.projects[pIdx].id)
        open(.freeformDiagram(freeformDiagram.id))
    }
}

extension ClassDiagramViewModel: DiagramImageExporting {}
extension SequenceDiagramViewModel: DiagramImageExporting {}
extension StateDiagramViewModel: DiagramImageExporting {}
extension PackageDiagramViewModel: DiagramImageExporting {}
extension CallGraphViewModel: DiagramImageExporting {}
extension FreeformDiagramViewModel: DiagramImageExporting {}
