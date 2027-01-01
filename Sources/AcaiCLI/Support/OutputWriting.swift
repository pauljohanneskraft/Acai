extension String {
    func writeOutput(to path: String?, label: String) throws {
        try RenderedReport.text(self).writeOutput(to: path, label: label)
    }
}
