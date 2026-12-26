import Foundation

extension ProjectStore {
    private func projectURL(_ projectID: UUID) -> URL {
        projectsDir.appendingPathComponent("\(projectID.uuidString).json")
    }

    func saveProject(_ project: Project) {
        let hadDebouncedEdit = unsavedProjectIDs.remove(project.id) != nil
        do {
            try writer.write(project, to: projectURL(project.id))
        } catch {
            report(.app("Error.ProjectStore.SaveProject \(project.title) \(error.localizedDescription)"))
        }
        if hadDebouncedEdit { debouncedEditSaves.send() }
    }

    func saveProject(id: UUID) {
        guard let project = projects.first(where: { $0.id == id }) else { return }
        saveProject(project)
    }

    /// Saves the project once the edits stop, unless it was saved in the meantime.
    func saveProjectDebounced(id: UUID) {
        unsavedProjectIDs.insert(id)
        projectSaveDebounce.schedule(id) { [weak self] in
            guard let self, unsavedProjectIDs.contains(id) else { return }
            saveProject(id: id)
        }
    }

    /// Synchronous, for an app about to be suspended or terminated.
    func saveUnsavedProjects() {
        for id in unsavedProjectIDs { saveProject(id: id) }
    }

    func deleteProjectFile(_ id: UUID) {
        try? FileManager.default.removeItem(at: projectURL(id))
    }
}
