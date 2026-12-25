import Testing
@testable import AcaiJVM
@testable import AcaiCore

@Suite("Java: Enum Tests")
struct JavaEnumTests {
    let parser = JavaCodeParser()

    @Test func enumDeclaration() {
        let source = """
        public enum Direction {
            NORTH, SOUTH, EAST, WEST;
        }
        """
        let artifact = parser.parse(source: source, fileName: "Direction.java")
        #expect(artifact.types.count == 1)
        let dir = artifact.types[0]
        #expect(dir.kind == .enum)
        #expect(dir.enumCases.count == 4)
        #expect(dir.enumCases[0].name == "NORTH")
    }

    @Test func enumWithArguments() {
        let source = """
        public enum Planet {
            EARTH(5.976e+24, 6.37814e6),
            MARS(6.421e+23, 3.3972e6);

            private final double mass;
            private final double radius;

            Planet(double mass, double radius) {
                this.mass = mass;
                this.radius = radius;
            }
        }
        """
        let artifact = parser.parse(source: source, fileName: "Planet.java")
        let planet = artifact.types[0]
        #expect(planet.kind == .enum)
        #expect(planet.enumCases.count == 2)
        #expect(planet.enumCases[0].name == "EARTH")
        #expect(planet.enumCases[1].name == "MARS")
        #expect(planet.enumCases[0].rawValue == "5.976e+24, 6.37814e6")
        #expect(planet.enumCases[1].rawValue == "6.421e+23, 3.3972e6")
        #expect(planet.enumCases.allSatisfy { $0.associatedValues.isEmpty })
    }

    @Test func enumWithoutArgumentsCarriesNoRawValue() {
        let source = """
        public enum Direction {
            NORTH, SOUTH;
        }
        """
        let artifact = parser.parse(source: source, fileName: "Direction.java")
        #expect(artifact.types[0].enumCases.allSatisfy { $0.rawValue == nil })
    }

    @Test func enumWithAStringArgument() {
        let source = """
        public enum Category {
            FOOD(1, "food");

            private final int code;
            private final String label;

            Category(int code, String label) {
                this.code = code;
                this.label = label;
            }
        }
        """
        let artifact = parser.parse(source: source, fileName: "Category.java")
        #expect(artifact.types[0].enumCases.first?.rawValue == "1, \"food\"")
    }

    @Test func enumConstantBodyBecomesANestedClassInheritingTheEnum() throws {
        let source = """
        package com.example;

        public enum Op {
            ADD {
                private final int bias = 1;

                int apply(int a, int b) {
                    return Util.helper(a + b + bias);
                }
            };

            abstract int apply(int a, int b);
        }
        """
        let artifact = parser.parse(source: source, fileName: "Op.java")
        let op = artifact.types[0]
        #expect(op.kind == .enum)
        #expect(op.enumCases.map(\.name) == ["ADD"])

        let add = try #require(op.nestedTypes.first)
        #expect(op.nestedTypes.count == 1)
        #expect(add.name == "ADD")
        #expect(add.kind == .class)
        #expect(add.qualifiedName == "com.example.Op.ADD")
        #expect(add.inheritedTypes.map(\.name) == ["com.example.Op"])
        #expect(add.modifiers == [.static, .final])

        #expect(add.members.map(\.name).sorted() == ["apply", "bias"])
        let apply = try #require(add.members.first { $0.name == "apply" })
        #expect(apply.kind == .method)
        #expect(apply.callSites.map(\.methodName) == ["helper"])
        #expect(apply.callSites.first?.receiver == .unresolvedTypeName("Util"))

        let bias = try #require(add.members.first { $0.name == "bias" })
        #expect(bias.kind == .property)
        #expect(bias.type?.name == "int")

        let inheritance = artifact.relationships.filter { $0.kind == .inheritance }
        #expect(inheritance.map(\.source) == ["com.example.Op.ADD"])
        #expect(inheritance.map(\.target) == ["com.example.Op"])
    }

    @Test func sameNamedEnumsInOneFileEachKeepTheirConstantBodysSupertype() {
        let source = """
        package com.example;

        class Circle {
            enum Kind { ROUND { int sides() { return 0; } } }
        }

        class Square {
            enum Kind { ANGULAR { int sides() { return 4; } } }
        }
        """
        let artifact = parser.parse(source: source, fileName: "Shapes.java")
        let inheritance = artifact.relationships.filter { $0.kind == .inheritance }
        #expect(inheritance.map(\.source) == ["com.example.Circle.Kind.ROUND", "com.example.Square.Kind.ANGULAR"])
        #expect(inheritance.map(\.target) == ["com.example.Circle.Kind", "com.example.Square.Kind"])
    }

    @Test func enumConstantWithoutABodyAddsNoNestedType() {
        let source = """
        public enum Op {
            ADD, SUBTRACT;

            abstract int apply(int a, int b);
        }
        """
        let artifact = parser.parse(source: source, fileName: "Op.java")
        #expect(artifact.types[0].enumCases.map(\.name) == ["ADD", "SUBTRACT"])
        #expect(artifact.types[0].nestedTypes.isEmpty)
        #expect(artifact.relationships.isEmpty)
    }

    @Test func enumWithInterfaces() {
        let source = """
        public enum Operation implements Calculator {
            ADD, SUBTRACT, MULTIPLY, DIVIDE;
        }
        """
        let artifact = parser.parse(source: source, fileName: "Operation.java")
        let operation = artifact.types[0]
        #expect(operation.kind == .enum)

        let conformance = artifact.relationships.first { $0.kind == .conformance }
        #expect(conformance != nil)
        #expect(conformance?.target == "Calculator")
    }

}
