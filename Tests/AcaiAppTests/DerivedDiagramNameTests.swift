import Testing
@testable import AcaiApp

@Suite("Derived diagram name")
struct DerivedDiagramNameTests {
    @Test("Each name is looked up in the catalog, with the original as its argument")
    func namesAreCatalogIdentifiers() {
        #expect(DerivedDiagramName.copy(of: "Sketch").title.key == "DerivedDiagramName.Copy %@")
        #expect(DerivedDiagramName.selection(of: "Sketch").title.key == "DerivedDiagramName.Selection %@")
        #expect(DerivedDiagramName.cycle(through: "A ↔ B").title.key == "DerivedDiagramName.Cycle %@")
    }

    @Test("The stored text keeps the original's name")
    func theTextNamesTheOriginal() {
        #expect(DerivedDiagramName.copy(of: "Sketch").text.contains("Sketch"))
    }
}
