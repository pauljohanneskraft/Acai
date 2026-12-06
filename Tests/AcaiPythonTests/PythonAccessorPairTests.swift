import Testing
@testable import AcaiPython
@testable import AcaiCore

@Suite("Python: accessor pairs and class methods")
struct PythonAccessorPairTests {
    let parser = PythonCodeParser()

    private func members(named name: String, in source: String) -> [Member] {
        parser.parse(source: source, fileName: "test.py").types[0].members.filter { $0.name == name }
    }

    @Test func propertyAndSetterCollapseIntoOneProperty() {
        let source = """
        class Rect:
            def __init__(self, width: float):
                self._width = width

            @property
            def width(self) -> float:
                return self._width

            @width.setter
            def width(self, value: float) -> None:
                self._width = value
        """
        let width = members(named: "width", in: source)
        #expect(width.count == 1)
        #expect(width.first?.kind == .property)
        #expect(width.first?.isComputed == true)
        #expect(width.first?.type?.name == "float")
        #expect(width.first?.modifiers.contains(.readonly) == false)
        #expect(width.first?.parameters.isEmpty == true)
        // The getter is declared first, so the property reports the getter's line.
        #expect(width.first?.location?.line == 6)
    }

    @Test func propertyWithoutASetterIsReadonly() {
        let source = """
        class Rect:
            @property
            def width(self) -> float:
                return 1.0
        """
        let width = members(named: "width", in: source)
        #expect(width.count == 1)
        #expect(width.first?.modifiers.contains(.readonly) == true)
        #expect(width.first?.type?.name == "float")
    }

    @Test func setterWithoutAGetterIsTypedFromItsParameter() {
        let source = """
        class Rect:
            @width.setter
            def width(self, value: float) -> None:
                self._width = value
        """
        let width = members(named: "width", in: source)
        #expect(width.count == 1)
        #expect(width.first?.kind == .property)
        #expect(width.first?.type?.name == "float")
        #expect(width.first?.modifiers.contains(.readonly) == false)
        #expect(width.first?.parameters.isEmpty == true)
    }

    /// The getter carries no annotation, so the setter's parameter is the only stated type.
    @Test func anUntypedGetterTakesTheSettersParameterType() {
        let source = """
        class Rect:
            @property
            def width(self):
                return self._width

            @width.setter
            def width(self, value: float) -> None:
                self._width = value
        """
        let width = members(named: "width", in: source)
        #expect(width.count == 1)
        #expect(width.first?.type?.name == "float")
    }

    @Test func classmethodCarriesTheClassModifier() {
        let source = """
        class Rect:
            @classmethod
            def square(cls, side: float) -> "Rect":
                return cls(side, side)

            @staticmethod
            def unit() -> "Rect":
                return Rect(1.0)
        """
        let square = members(named: "square", in: source).first
        #expect(square?.modifiers.contains(.class) == true)
        #expect(square?.modifiers.contains(.static) == false)
        let unit = members(named: "unit", in: source).first
        #expect(unit?.modifiers.contains(.static) == true)
        #expect(unit?.modifiers.contains(.class) == false)
    }

    @Test func bothAccessorBodiesContributeTheirCalls() {
        let source = """
        class Rect:
            @property
            def width(self) -> float:
                return self.measure()

            @width.setter
            def width(self, value: float) -> None:
                self.validate(value)

            def measure(self) -> float:
                return 1.0

            def validate(self, value: float) -> None:
                pass
        """
        let width = members(named: "width", in: source)
        #expect(width.count == 1)
        let called = Set(width.first?.callSites.map(\.methodName) ?? [])
        #expect(called.contains("measure"))
        #expect(called.contains("validate"))
    }
}
