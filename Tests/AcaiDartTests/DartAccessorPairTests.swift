import Testing
@testable import AcaiDart
@testable import AcaiCore

@Suite("Dart: accessor pairs")
struct DartAccessorPairTests {
    let parser = DartCodeParser()

    private func members(named name: String, in source: String) -> [Member] {
        parser.parse(source: source, fileName: "box.dart").types[0].members.filter { $0.name == name }
    }

    @Test func getterAndSetterCollapseIntoOneProperty() {
        let source = """
        class Box {
          double _width = 0;

          double get width => _width;

          set width(double value) {
            _width = value;
          }
        }
        """
        let width = members(named: "width", in: source)
        #expect(width.count == 1)
        #expect(width.first?.kind == .property)
        #expect(width.first?.type?.name == "double")
        #expect(width.first?.modifiers.contains(.readonly) == false)
        #expect(width.first?.parameters.isEmpty == true)
        #expect(width.first?.location?.line == 4)
    }

    @Test func getterWithoutASetterIsReadonly() {
        let source = """
        class Box {
          double get area => 1.0;
        }
        """
        #expect(members(named: "area", in: source).first?.modifiers.contains(.readonly) == true)
    }

    @Test func setterWithoutAGetterIsTypedFromItsParameter() {
        let source = """
        class Box {
          set width(double value) {}
        }
        """
        let width = members(named: "width", in: source)
        #expect(width.count == 1)
        #expect(width.first?.type?.name == "double")
        #expect(width.first?.modifiers.contains(.readonly) == false)
    }

    @Test func abstractAccessorsFold() {
        let source = """
        abstract class Box {
          double get width;
          set width(double value);
        }
        """
        let width = members(named: "width", in: source)
        #expect(width.count == 1)
        #expect(width.first?.modifiers.contains(.readonly) == false)
    }

    @Test func theSettersAnnotationsAreKept() {
        let source = """
        class Box {
          double get width => 0;

          @deprecated
          set width(double value) {}
        }
        """
        #expect(members(named: "width", in: source).first?.annotations.contains(Annotation(name: "deprecated")) == true)
    }
}
