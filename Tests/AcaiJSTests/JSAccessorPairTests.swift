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

    @Test func aStaticAndAnInstanceGetterOfOneNameStayApart() {
        let source = """
        class Box {
            static get size(): number { return 1 }
            get size(): string { return "one" }
        }
        """
        let size = members(named: "size", in: source)
        #expect(size.count == 2)
        #expect(Set(size.map { $0.modifiers.contains(.static) }) == [true, false])
    }

    @Test func aFoldedPropertyCountsItsBasePathOnce() {
        let source = """
        class Box {
            get width(): number { if (this.w) { return this.w } return 0 }
            set width(value: number) { if (value > 0) { this.w = value } }
        }
        """
        #expect(members(named: "width", in: source).first?.cyclomaticComplexity == 3)
    }

    @Test func abstractAccessorsFold() {
        let source = """
        abstract class Box {
            abstract get width(): number;
            abstract set width(value: number);
        }
        """
        let width = members(named: "width", in: source)
        #expect(width.count == 1)
        #expect(width.first?.kind == .property)
        #expect(width.first?.modifiers.contains(.readonly) == false)
        #expect(width.first?.modifiers.contains(.abstract) == true)
    }

    @Test func interfaceAccessorsFold() {
        let source = """
        interface Box {
            get width(): number;
            set width(value: number);
            get height(): number;
        }
        """
        let members = typescript.parse(source: source, fileName: "box.ts").types[0].members
        #expect(members.map(\.name) == ["width", "height"])
        #expect(members.allSatisfy { $0.kind == .property && $0.isComputed })
        #expect(members.first?.modifiers.contains(.readonly) == false)
        #expect(members.last?.modifiers.contains(.readonly) == true)
    }

    @Test func declaredClassAccessorsFold() {
        let source = """
        declare class Box {
            get width(): number;
            set width(value: number);
        }
        """
        let width = members(named: "width", in: source)
        #expect(width.count == 1)
        #expect(width.first?.kind == .property)
        #expect(width.first?.type?.name == "number")
    }
}
