import Testing
@testable import AcaiCore
@testable import AcaiJS

@Suite("JS exports")
struct JSExportTests {
    @Test(arguments: [
        ("export { Late };", ["Late"]),
        ("export { Late as Early, Shown };", ["Late", "Shown"]),
        ("export default Late;", ["Late"]),
        ("export { Late } from './other';", []),
        ("module.exports = Late;", ["Late"]),
        ("module.exports = { Late, other: Shown };", ["Late", "Shown"]),
        ("module.exports.Late = Late;", ["Late"]),
        ("exports.Late = Late;", ["Late"]),
        ("exports = module.exports = Late;", ["Late"]),
        ("exports.One = exports.Late = Late;", ["Late"]),
        ("module.exports = settings.late = Late;", ["Late"]),
        ("settings.late = settings.Late = Late;", []),
        ("settings.Late = Late;", []),
        ("module.exports['Late'] = Late;", ["Late"]),
        ("exports['Late'] = Late;", ["Late"]),
        ("export default connect(state)(Late);", ["Late"]),
        ("export default (Late);", ["Late"]),
        ("module.exports = Object.freeze({ Late });", ["Late"]),
        ("settings.late = freeze(Late);", [])
    ])
    func aTypeExportedApartFromItsDeclarationIsPublic(statement: String, exported: [String]) {
        let artifact = JSCodeParser(isTypeScript: false).parse(
            source: "class Late {}\nclass Shown {}\nclass Hidden {}\n\(statement)", fileName: "a.js")
        #expect(artifact.types.filter { $0.accessLevel == .public }.map(\.name) == exported)
    }

    @Test func anExportedClassExpressionIsPublic() {
        let artifact = JSCodeParser(isTypeScript: false).parse(
            source: "export const Shown = class {};\nconst Hidden = class {};", fileName: "a.js")
        #expect(artifact.types.map(\.accessLevel) == [.public, .internal])
    }

    @Test func aTypeScriptExportAssignmentIsPublic() {
        let artifact = JSCodeParser(isTypeScript: true).parse(
            source: "interface Shape {}\nexport = Shape;", fileName: "a.ts")
        #expect(artifact.types.map(\.accessLevel) == [.public])
    }

    @Test(arguments: [
        ("global.d.ts", "interface A {}", ["A"]),
        ("global.d.ts", "declare class A {}", ["A"]),
        ("global.d.ts", "declare namespace A { class B {} export namespace C { enum D {} } }", ["A", "B", "C", "D"]),
        ("module.d.ts", "interface A {}\nexport interface B {}", ["A", "B"]),
        ("module.d.ts", "interface A {}\ninterface B {}\nexport { B };", ["B"]),
        ("module.d.ts", "interface A {}\nexport interface B {}\nexport {};", ["B"]),
        ("a.ts", "export declare namespace A { class B {} }", ["A", "B"]),
        ("a.ts", "declare class A {}", []),
        ("a.ts", "export namespace A { class B {}\nexport class C {} }", ["A", "C"])
    ])
    func whatAnAmbientBodyDeclaresIsPublic(fileName: String, source: String, exported: [String]) {
        let artifact = JSCodeParser(isTypeScript: true).parse(source: source, fileName: fileName)
        #expect(artifact.flattened().filter { $0.accessLevel == .public }.map(\.name) == exported)
    }
}
