import Testing
@testable import AcaiJS
@testable import AcaiCore

@Suite("JS/TS accessor pairs")
struct JSAccessorPairTests {
    let typescript = JSCodeParser(isTypeScript: true)
    let javascript = JSCodeParser(isTypeScript: false)

    private func members(named name: String, in source: String, file: String = "box.ts") -> [Member] {
        let parser = file.hasSuffix(".ts") ? typescript : javascript
        return parser.parse(source: source, fileName: file).types[0].members.filter { $0.name == name }
    }

    @Test func getterAndSetterCollapseIntoOneProperty() {
        let source = """
        class Box {
            private _width: number = 0
            get width(): number { return this._width }
            set width(value: number) { this._width = value }
        }
        """
        let width = members(named: "width", in: source)
        #expect(width.count == 1)
        #expect(width.first?.kind == .property)
        #expect(width.first?.isComputed == true)
        #expect(width.first?.type?.name == "number")
        #expect(width.first?.modifiers.contains(.readonly) == false)
        // The getter is declared first, so the property reports the getter's line.
        #expect(width.first?.location?.line == 3)
        #expect(width.first?.parameters.isEmpty == true)
    }

    @Test func getterWithoutASetterIsReadonly() {
        let source = """
        class Box {
            private _width: number = 0
            get width(): number { return this._width }
        }
        """
        let width = members(named: "width", in: source)
        #expect(width.count == 1)
        #expect(width.first?.modifiers.contains(.readonly) == true)
        #expect(width.first?.type?.name == "number")
    }

    @Test func setterWithoutAGetterIsTypedFromItsParameter() {
        let source = """
        class Box {
            private _width: number = 0
            set width(value: number) { this._width = value }
        }
        """
        let width = members(named: "width", in: source)
        #expect(width.count == 1)
        #expect(width.first?.kind == .property)
        #expect(width.first?.type?.name == "number")
        #expect(width.first?.modifiers.contains(.readonly) == false)
        #expect(width.first?.parameters.isEmpty == true)
    }

    /// The getter states no type, so the setter's parameter is the only one the source gives.
    @Test func anUntypedGetterTakesTheSettersParameterType() {
        let source = """
        class Box {
            private _width = 0
            get width() { return this._width }
            set width(value: number) { this._width = value }
        }
        """
        let width = members(named: "width", in: source)
        #expect(width.count == 1)
        #expect(width.first?.type?.name == "number")
    }

    @Test func plainJavaScriptAccessorsCollapseToo() {
        let source = """
        class Box {
            get width() { return this._width }
            set width(value) { this._width = value }
        }
        """
        let width = members(named: "width", in: source, file: "box.js")
        #expect(width.count == 1)
        #expect(width.first?.isComputed == true)
        #expect(width.first?.modifiers.contains(.readonly) == false)
    }

    /// Both bodies belong to the one property, so neither accessor's calls are lost.
    @Test func bothAccessorBodiesContributeTheirCalls() {
        let source = """
        class Box {
            get width() { return this.measure() }
            set width(value) { this.validate(value) }
            measure() { return 1 }
            validate(v) { return v }
        }
        """
        let width = members(named: "width", in: source, file: "box.js")
        #expect(width.count == 1)
        let called = Set(width.first?.callSites.map(\.methodName) ?? [])
        #expect(called.contains("measure"))
        #expect(called.contains("validate"))
    }
}
