import Testing
@testable import AcaiJVM
@testable import AcaiCore

@Suite("Kotlin Parser Tests")
struct KotlinParserTests {
    let parser = KotlinCodeParser()

    // MARK: - Basic Declarations

    @Test func dataClass() {
        let source = """
        data class User(
            val name: String,
            val email: String,
            var age: Int = 0
        )
        """
        let artifact = parser.parse(source: source, fileName: "User.kt")
        #expect(artifact.types.count == 1)
        let user = artifact.types[0]
        #expect(user.name == "User")
        #expect(user.kind == .class)
        #expect(user.modifiers.contains(.data))
    }

    @Test func sealedClass() {
        let source = """
        sealed class Result {
            data class Success(val value: String) : Result()
            data class Error(val message: String) : Result()
        }
        """
        let artifact = parser.parse(source: source, fileName: "Result.kt")
        #expect(artifact.types.count == 1)
        let result = artifact.types[0]
        #expect(result.modifiers.contains(.sealed))
        #expect(result.nestedTypes.count == 2)
    }

    @Test func interfaceDeclaration() {
        let source = """
        interface Repository {
            fun findById(id: String): Entity?
            fun findAll(): List<Entity>
        }
        """
        let artifact = parser.parse(source: source, fileName: "Repository.kt")
        #expect(artifact.types.count == 1)
        let repo = artifact.types[0]
        #expect(repo.kind == .interface)
        #expect(repo.members.count == 2)
    }

    @Test func objectDeclaration() {
        let source = """
        object Singleton {
            val instance: String = "hello"
            fun doWork() {}
        }
        """
        let artifact = parser.parse(source: source, fileName: "Singleton.kt")
        #expect(artifact.types.count == 1)
        let obj = artifact.types[0]
        #expect(obj.kind == .object)
        #expect(obj.name == "Singleton")
        #expect(obj.members.count == 2)
    }

    @Test func companionObject() {
        let source = """
        class Factory {
            companion object {
                fun create(): Factory = Factory()
            }
        }
        """
        let artifact = parser.parse(source: source, fileName: "Factory.kt")
        let factory = artifact.types[0]
        #expect(factory.nestedTypes.count == 1)
        #expect(factory.nestedTypes[0].kind == .object)
    }

    @Test func enumClass() {
        let source = """
        enum class Direction {
            NORTH, SOUTH, EAST, WEST
        }
        """
        let artifact = parser.parse(source: source, fileName: "Direction.kt")
        #expect(artifact.types.count == 1)
        let dir = artifact.types[0]
        #expect(dir.kind == .enum)
        #expect(dir.enumCases.count == 4)
        #expect(dir.enumCases[0].name == "NORTH")
        #expect(dir.enumCases.allSatisfy { $0.rawValue == nil })
    }

    @Test func enumEntryArgumentsBecomeTheRawValue() {
        let source = """
        enum class Category(val code: Int, val label: String) {
            FOOD(1, "food"),
            TOOL(2, "tool")
        }
        """
        let artifact = parser.parse(source: source, fileName: "Category.kt")
        let category = artifact.types[0]
        #expect(category.enumCases.count == 2)
        #expect(category.enumCases[0].rawValue == "1, \"food\"")
        #expect(category.enumCases[1].rawValue == "2, \"tool\"")
        #expect(category.enumCases.allSatisfy { $0.associatedValues.isEmpty })
    }

    @Test func enumEntryBodyBecomesANestedClassInheritingTheEnum() throws {
        let source = """
        package com.example

        enum class Op {
            ADD {
                private val bias: Int = 1

                fun apply(a: Int, b: Int): Int = Util.helper(a + b + bias)
            };

            fun describe(): String = "op"
        }
        """
        let artifact = parser.parse(source: source, fileName: "Op.kt")
        let op = artifact.types[0]
        #expect(op.kind == .enum)
        #expect(op.enumCases.map(\.name) == ["ADD"])

        let add = try #require(op.nestedTypes.first)
        #expect(op.nestedTypes.count == 1)
        #expect(add.name == "ADD")
        #expect(add.kind == .class)
        #expect(add.qualifiedName == "com.example.Op.ADD")
        #expect(add.inheritedTypes.map(\.name) == ["com.example.Op"])

        #expect(add.members.map(\.name).sorted() == ["apply", "bias"])
        let apply = try #require(add.members.first { $0.name == "apply" })
        #expect(apply.kind == .method)
        #expect(apply.callSites.map(\.methodName) == ["helper"])
        #expect(apply.callSites.first?.receiver == .unresolvedTypeName("Util"))

        let bias = try #require(add.members.first { $0.name == "bias" })
        #expect(bias.kind == .property)
        #expect(bias.type?.name == "Int")

        let inheritance = artifact.relationships.filter { $0.kind == .inheritance }
        #expect(inheritance.map(\.source) == ["com.example.Op.ADD"])
        #expect(inheritance.map(\.target) == ["com.example.Op"])
    }

    @Test func sameNamedEnumsInOneFileEachKeepTheirEntryBodysSupertype() {
        let source = """
        package com.example

        class Circle {
            enum class Kind { ROUND { fun sides(): Int = 0 } }
        }

        class Square {
            enum class Kind { ANGULAR { fun sides(): Int = 4 } }
        }
        """
        let artifact = parser.parse(source: source, fileName: "Shapes.kt")
        let inheritance = artifact.relationships.filter { $0.kind == .inheritance }
        #expect(inheritance.map(\.source) == ["com.example.Circle.Kind.ROUND", "com.example.Square.Kind.ANGULAR"])
        #expect(inheritance.map(\.target) == ["com.example.Circle.Kind", "com.example.Square.Kind"])
    }

    @Test func enumEntryWithoutABodyAddsNoNestedType() {
        let source = """
        enum class Op {
            ADD, SUBTRACT;

            fun describe(): String = "op"
        }
        """
        let artifact = parser.parse(source: source, fileName: "Op.kt")
        #expect(artifact.types[0].enumCases.map(\.name) == ["ADD", "SUBTRACT"])
        #expect(artifact.types[0].nestedTypes.isEmpty)
        #expect(artifact.relationships.isEmpty)
    }

    @Test func genericClass() {
        let source = """
        class Box<T : Comparable<T>>(val value: T) {
            fun compare(other: Box<T>): Int = 0
        }
        """
        let artifact = parser.parse(source: source, fileName: "Box.kt")
        let box = artifact.types[0]
        #expect(box.genericParameters.count == 1)
        #expect(box.genericParameters[0].name == "T")
    }

    @Test func nullableTypes() {
        let source = """
        class Config {
            val name: String? = null
            val count: Int = 0
        }
        """
        let artifact = parser.parse(source: source, fileName: "Config.kt")
        let config = artifact.types[0]
        let nameProperty = config.members.first { $0.name == "name" }
        #expect(nameProperty?.type?.isOptional == true)
    }

    @Test func abstractClass() {
        let source = """
        abstract class Shape {
            abstract fun area(): Double
            fun describe(): String = "Shape"
        }
        """
        let artifact = parser.parse(source: source, fileName: "Shape.kt")
        let shape = artifact.types[0]
        #expect(shape.modifiers.contains(.abstract))
    }

    @Test func packageNamespace() {
        let source = """
        package com.example.app

        class App {
            val version: String = "1.0"
        }
        """
        let artifact = parser.parse(source: source, fileName: "App.kt")
        let app = artifact.types[0]
        #expect(app.namespace == "com.example.app")
        #expect(app.id == "com.example.app.App")
    }

    @Test func functionDeclaration() {
        let source = """
        fun greet(name: String): String {
            return "Hello, $name"
        }
        """
        let artifact = parser.parse(source: source, fileName: "Greet.kt")
        #expect(artifact.freestandingFunctions.count == 1)
        #expect(artifact.freestandingFunctions[0].name == "greet")
    }

    @Test func suspendFunctionIsAsync() {
        let source = """
        class Loader {
            suspend fun fetch(): Int = 0
            fun load(): Int = 0
        }
        """
        let artifact = parser.parse(source: source, fileName: "Loader.kt")
        let loader = artifact.types[0]
        #expect(loader.members.first { $0.name == "fetch" }?.modifiers.contains(.async) == true)
        #expect(loader.members.first { $0.name == "load" }?.modifiers.contains(.async) == false)
    }

    @Test func moduleGlobals() {
        let source = """
        val MAX_RETRIES: Int = 3
        var counter = 0
        """
        let artifact = parser.parse(source: source, fileName: "Config.kt")
        #expect(artifact.globalVariables.map(\.name).sorted() == ["MAX_RETRIES", "counter"])
        let maxRetries = artifact.globalVariables.first { $0.name == "MAX_RETRIES" }
        #expect(maxRetries?.type?.name == "Int")
        #expect(maxRetries?.modifiers.contains(.readonly) == true)
    }

}
