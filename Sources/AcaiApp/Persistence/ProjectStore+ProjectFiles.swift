import Foundation

extension ProjectStore {
    private func projectURL(_ projectID: UUID) -> URL {
        projectsDir.appendingPathComponent("\(projectID.uuidString).json")
    }

    func saveProject(_ project: Project) {
        unsavedProjectIDs.remove(project.id)
        do {
            try writer.write(project, to: projectURL(project.id))
        } catch {
            report(.app("Error.ProjectStore.SaveProject \(project.title) \(error.localizedDescription)"))
        }
    }

    /// Does nothing when the project no longer exists.
    func saveProject(id: UUID) {
        guard let project = projects.first(where: { $0.id == id }) else { return }
        saveProject(project)
    }

    /// Runs `persist` once the edits stop, unless the project was saved in the meantime.
    func saveProjectDebounced(id: UUID, persist: @escaping @MainActor () -> Void) {
        unsavedProjectIDs.insert(id)
        projectSaveDebounce.schedule(id) { [weak self] in
            guard let self, unsavedProjectIDs.contains(id) else { return }
            persist()
            // `persist` belongs to a window, which may have closed since.
            if unsavedProjectIDs.contains(id) { saveProject(id: id) }
        }
    }

    /// Synchronous, for an app about to be suspended or terminated.
    func saveUnsavedProjects() {
        for id in unsavedProjectIDs { saveProject(id: id) }
    }

    func deleteProjectFile(_ id: UUID) {
        unsavedProjectIDs.remove(id)
        try? FileManager.default.removeItem(at: projectURL(id))
    }
}
