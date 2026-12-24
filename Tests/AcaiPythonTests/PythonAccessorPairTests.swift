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

    @Test func aGetterWhoseReceiverIsNotSelfIsStillAGetter() {
        let source = """
        class Rect:
            @property
            def width(this) -> float:
                return this._width
        """
        let width = members(named: "width", in: source)
        #expect(width.count == 1)
        #expect(width.first?.modifiers.contains(.readonly) == true)
        #expect(width.first?.type?.name == "float")
    }

    @Test func aSetterWhoseReceiverIsNotSelfIsTypedFromItsValue() {
        let source = """
        class Rect:
            @property
            def width(this):
                return this._width

            @width.setter
            def width(this, value: float):
                this._width = value
        """
        let width = members(named: "width", in: source)
        #expect(width.count == 1)
        #expect(width.first?.modifiers.contains(.readonly) == false)
        #expect(width.first?.type?.name == "float")
    }

    @Test func theSettersDecoratorsAreKept() {
        let source = """
        class Rect:
            @property
            def width(self) -> float:
                return self._width

            @width.setter
            @validated
            def width(self, value: float) -> None:
                self._width = value
        """
        let width = members(named: "width", in: source)
        #expect(width.first?.annotations.contains(Annotation(name: "validated")) == true)
        #expect(width.first?.annotations.contains(Annotation(name: "setter")) == true)
    }

    @Test func aDeleterFoldsIntoItsProperty() {
        let source = """
        class Rect:
            @property
            def width(self) -> float:
                return self._width

            @width.deleter
            def width(self) -> None:
                self.release()
        """
        let width = members(named: "width", in: source)
        #expect(width.count == 1)
        #expect(width.first?.kind == .property)
        #expect(width.first?.modifiers.contains(.readonly) == true)
        #expect(width.first?.callSites.map(\.methodName).contains("release") == true)
    }

    @Test func anInstanceAttributeAssignedThroughAPropertyIsThatProperty() {
        let source = """
        class Rect:
            def __init__(self, width: float):
                self.width = width

            @property
            def width(self) -> float:
                return self._width

            @width.setter
            def width(self, value: float) -> None:
                self._width = value
        """
        let width = members(named: "width", in: source)
        #expect(width.count == 1)
        #expect(width.first?.isComputed == true)
        #expect(width.first?.modifiers.contains(.readonly) == false)
    }

    @Test func aCachedPropertyIsWritable() {
        let source = """
        import functools

        class Rect:
            @functools.cached_property
            def area(self) -> float:
                return 1.0
        """
        let area = members(named: "area", in: source)
        #expect(area.count == 1)
        #expect(area.first?.kind == .property)
        #expect(area.first?.modifiers.contains(.readonly) == false)
    }

    @Test func enumPropertiesFoldLikeClassProperties() {
        let source = """
        from enum import Enum

        class Color(Enum):
            RED = 1

            @property
            def label(self) -> str:
                return self._label

            @label.setter
            def label(self, value: str) -> None:
                self._label = value
        """
        let label = members(named: "label", in: source)
        #expect(label.count == 1)
        #expect(label.first?.modifiers.contains(.readonly) == false)
    }

    @Test func aFoldedPropertyCountsItsBasePathOnce() {
        let source = """
        class Rect:
            @property
            def width(self) -> float:
                if self._width:
                    return self._width
                return 0.0

            @width.setter
            def width(self, value: float) -> None:
                if value > 0:
                    self._width = value
        """
        #expect(members(named: "width", in: source).first?.cyclomaticComplexity == 3)
    }
}
