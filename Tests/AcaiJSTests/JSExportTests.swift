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
        ("settings.late = freeze(Late);", []),
        ("exports.default = Late, exports.Shown = Shown;", ["Late", "Shown"]),
        ("settings.late = Late, exports.Shown = Shown;", ["Shown"])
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

    @Test(arguments: [
        "export = Shape;", "export default Shape as Other;", "export default Shape satisfies Other;",
        "export default Shape!;", "export default <Other>Shape;"
    ])
    func aTypeScriptExportAssignmentIsPublic(statement: String) {
        let artifact = JSCodeParser(isTypeScript: true).parse(
            source: "class Shape {}\n\(statement)", fileName: "a.ts")
        #expect(artifact.types.map(\.accessLevel) == [.public])
    }

    @Test(arguments: [
        ("global.d.ts", "interface A {}", ["A"]),
        ("global.d.ts", "declare class A {}", ["A"]),
        ("global.d.ts", "declare namespace A { class B {} export namespace C { enum D {} } }", ["A", "B", "C", "D"]),
        ("module.d.ts", "interface A {}\nexport interface B {}", ["A", "B"]),
        ("module.d.ts", "export as namespace Lib;\ninterface A {}\nexport interface B {}", ["A", "B"]),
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
