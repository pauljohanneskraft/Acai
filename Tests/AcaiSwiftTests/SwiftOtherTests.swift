import Testing
@testable import AcaiSwift
@testable import AcaiCore

@Suite("Swift: Other Tests")
struct SwiftOtherTests {
    let parser = SwiftCodeParser()

    @Test func accessLevels() {
        let source = """
        public class MyClass {
            public var a: Int = 0
            internal var b: Int = 0
            fileprivate var c: Int = 0
            private var d: Int = 0
        }
        """
        let artifact = parser.parse(source: source, fileName: "Access.swift")
        let cls = artifact.types[0]
        #expect(cls.members.count == 4)
        #expect(cls.members[0].accessLevel == .public)
        #expect(cls.members[1].accessLevel == .internal)
        #expect(cls.members[2].accessLevel == .filePrivate)
        #expect(cls.members[3].accessLevel == .private)
    }

    @Test func freestandingFunction() {
        let source = """
        func helper(x: Int, y: Int) -> Int {
            return x + y
        }
        """
        let artifact = parser.parse(source: source, fileName: "Helpers.swift")
        #expect(artifact.types.isEmpty)
        #expect(artifact.freestandingFunctions.count == 1)
        #expect(artifact.freestandingFunctions[0].name == "helper")
        #expect(artifact.freestandingFunctions[0].parameters.count == 2)
    }

    @Test func asyncThrowsFunction() {
        let source = """
        class Service {
            func fetch(url: URL) async throws -> Data { Data() }
        }
        """
        let artifact = parser.parse(source: source, fileName: "Service.swift")
        let method = artifact.types[0].members[0]
        #expect(method.modifiers.contains(.async))
        #expect(method.modifiers.contains(.throws))
    }

    @Test func computedProperty() {
        let source = """
        struct Circle {
            var radius: Double
            var diameter: Double { radius * 2 }
            var area: Double {
                get { .pi * radius * radius }
            }
        }
        """
        let artifact = parser.parse(source: source, fileName: "Circle.swift")
        let circle = artifact.types[0]
        #expect(circle.members.count == 3)
        #expect(circle.members[0].isComputed == false)
        #expect(circle.members[1].isComputed == true)
        #expect(circle.members[2].isComputed == true)
    }

    @Test func multipleGenericConstraints() {
        let source = """
        func process<T: Codable & Hashable>(item: T) -> String {
            return String(describing: item)
        }
        """
        let artifact = parser.parse(source: source, fileName: "Generic.swift")
        #expect(artifact.freestandingFunctions.count == 1)
        let function = artifact.freestandingFunctions[0]
        #expect(function.genericParameters.count == 1)
        #expect(function.genericParameters[0].constraints.count >= 1)
    }

    @Test func whereClauseGeneric() {
        let source = """
        func combine<S: Sequence>(items: S) -> [S.Element] where S.Element: Comparable {
            return items.sorted()
        }
        """
        let artifact = parser.parse(source: source, fileName: "Where.swift")
        #expect(artifact.freestandingFunctions.count == 1)
        let function = artifact.freestandingFunctions[0]
        #expect(function.genericParameters.map(\.name) == ["S", "S.Element"])
        #expect(function.genericParameters[0].constraints.map(\.type.name) == ["Sequence"])
        #expect(function.genericParameters[1].constraints.map(\.type.name) == ["Comparable"])
    }

    @Test func attributesAndAnnotations() {
        let source = """
        struct User: Codable {
            @Published var name: String
            @State private var isActive: Bool
            var id: UUID
        }
        """
        let artifact = parser.parse(source: source, fileName: "User.swift")
        let user = artifact.types[0]
        #expect(user.members.count == 3)
        #expect(user.members[0].annotations.contains(Annotation(name: "Published")))
        #expect(user.members[1].annotations.contains(Annotation(name: "State")))
    }

    @Test func tupleTypes() {
        let source = """
        struct Coordinate {
            var point: (x: Double, y: Double)
            func swap(_ pair: (Int, String)) -> (String, Int) {
                return (pair.1, pair.0)
            }
        }
        """
        let artifact = parser.parse(source: source, fileName: "Tuple.swift")
        let coord = artifact.types[0]
        #expect(coord.members.count == 2)
        #expect(coord.members[0].type?.name.contains("(") == true)
    }

    @Test func closureTypes() {
        let source = """
        class Handler {
            var callback: ((String) -> Void)?
            func process(with handler: (Int, String) throws -> Bool) {}
        }
        """
        let artifact = parser.parse(source: source, fileName: "Closure.swift")
        let handler = artifact.types[0]
        #expect(handler.members.count == 2)
    }

    @Test func opaqueReturnTypes() {
        let source = """
        protocol Shape {}
        struct SomeShape: Shape {}
        func makeShape() -> some Shape {
            return SomeShape()
        }
        """
        let artifact = parser.parse(source: source, fileName: "Opaque.swift")
        #expect(artifact.types.count == 2)
        #expect(artifact.freestandingFunctions.count == 1)
    }

    /// A stored property with no explicit type annotation, initialized by a direct construction
    /// (`private let helper = Helper()`), must still get its type inferred from the initializer —
    /// the composed-collaborator idiom this codebase's own parsers use everywhere — so a call
    /// through it resolves instead of looking like dead code.
    @Test func unannotatedPropertyInfersTypeFromConstructionInitializer() {
        let source = """
        class Service {
            private let helper = Helper()
            func execute() {
                helper.process()
            }
        }
        """
        let artifact = parser.parse(source: source, fileName: "Service.swift")
        let service = artifact.types[0]
        let helperProperty = service.members.first { $0.name == "helper" }
        #expect(helperProperty?.type?.name == "Helper")

        let executeMethod = service.members.first { $0.name == "execute" }
        #expect(executeMethod?.callSites.first?.receiverType == "Helper")
        #expect(executeMethod?.callSites.first?.methodName == "process")
    }

    @Test func callSiteTracking() {
        let source = """
        class Service {
            var helper: Helper
            func execute() {
                helper.process()
                self.helper.validate()
            }
        }
        """
        let artifact = parser.parse(source: source, fileName: "CallSite.swift")
        let service = artifact.types[0]
        let executeMethod = service.members.first { $0.name == "execute" }
        #expect(executeMethod?.callSites.count == 2)
        #expect(executeMethod?.callSites[0].receiverType == "Helper")
        #expect(executeMethod?.callSites[0].methodName == "process")
        #expect(executeMethod?.callSites[1].receiverType == "Helper")
        #expect(executeMethod?.callSites[1].methodName == "validate")
    }

    @Test func staticAndClassMembers() {
        let source = """
        class MyClass {
            static var shared: MyClass = MyClass()
            class func create() -> MyClass { MyClass() }
            static func configure() {}
        }
        """
        let artifact = parser.parse(source: source, fileName: "Static.swift")
        let cls = artifact.types[0]
        #expect(cls.members.count == 3)
        #expect(cls.members[0].modifiers.contains(.static))
        #expect(cls.members[1].modifiers.contains(.class))
        #expect(cls.members[2].modifiers.contains(.static))
    }

    @Test func propertyWrappers() {
        let source = """
        @propertyWrapper
        struct Clamped<T: Comparable> {
            var wrappedValue: T
        }
        """
        let artifact = parser.parse(source: source, fileName: "Wrapper.swift")
        #expect(artifact.types.count == 1)
        let clamped = artifact.types[0]
        #expect(clamped.annotations.contains(Annotation(name: "propertyWrapper")))
    }

    @Test func deinitializer() {
        let source = """
        class Resource {
            deinit {
                print("cleanup")
            }
        }
        """
        let artifact = parser.parse(source: source, fileName: "Resource.swift")
        let resource = artifact.types[0]
        #expect(resource.members.count == 1)
        #expect(resource.members[0].kind == .deinitializer)
    }

    @Test func subscriptDeclaration() {
        let source = """
        struct Matrix {
            subscript(row: Int, col: Int) -> Double {
                get { 0.0 }
                set {}
            }
        }
        """
        let artifact = parser.parse(source: source, fileName: "Matrix.swift")
        let matrix = artifact.types[0]
        #expect(matrix.members.count == 1)
        #expect(matrix.members[0].kind == .subscript)
        #expect(matrix.members[0].parameters.count == 2)
    }

    @Test func variadicParameters() {
        let source = """
        func combine(values: Int...) -> Int {
            return values.reduce(0, +)
        }
        """
        let artifact = parser.parse(source: source, fileName: "Variadic.swift")
        #expect(artifact.freestandingFunctions.count == 1)
        let function = artifact.freestandingFunctions[0]
        #expect(function.parameters.count == 1)
    }

    @Test func inoutParameters() {
        let source = """
        func swap(_ a: inout Int, _ b: inout Int) {
            let temp = a
            a = b
            b = temp
        }
        """
        let artifact = parser.parse(source: source, fileName: "Inout.swift")
        #expect(artifact.freestandingFunctions.count == 1)
    }

    @Test func lazyProperty() {
        let source = """
        class DataLoader {
            lazy var data: [String] = []
        }
        """
        let artifact = parser.parse(source: source, fileName: "Lazy.swift")
        let loader = artifact.types[0]
        #expect(loader.members[0].modifiers.contains(.lazy))
    }

    @Test func convenienceInitializer() {
        let source = """
        class Person {
            init(name: String) {}
            convenience init() {
                self.init(name: "Unknown")
            }
        }
        """
        let artifact = parser.parse(source: source, fileName: "Convenience.swift")
        let person = artifact.types[0]
        #expect(person.members.count == 2)
        #expect(person.members[1].modifiers.contains(.convenience))
    }

    @Test func optionalTypes() {
        let source = """
        struct Data {
            var value: String?
            var number: Int!
        }
        """
        let artifact = parser.parse(source: source, fileName: "Optional.swift")
        let data = artifact.types[0]
        #expect(data.members.count == 2)
        #expect(data.members[0].type?.name.contains("?") == false)
        #expect(data.members[0].type?.isOptional == true)
        #expect(data.members[1].type?.name.contains("!") == false)
        #expect(data.members[1].type?.isOptional == true)
    }

    @Test func arrayAndDictionaryTypes() {
        let source = """
        struct Container {
            var items: [String]
            var lookup: [String: Int]
            var matrix: [[Double]]
        }
        """
        let artifact = parser.parse(source: source, fileName: "Collections.swift")
        let container = artifact.types[0]
        #expect(container.members.count == 3)
    }
}
