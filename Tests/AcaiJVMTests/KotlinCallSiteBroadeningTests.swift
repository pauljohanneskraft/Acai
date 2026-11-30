import Testing
@testable import AcaiJVM
@testable import AcaiCore

@Suite("Kotlin: Call-Site Broadening")
struct KotlinCallSiteBroadeningTests {
    let parser = KotlinCodeParser()

    private func runCallSites() -> [CallSite] {
        let source = """
        class Logger {
            companion object {
                fun log() {}
            }
        }
        class Helper {
            fun process() {}
        }
        class Worker {
            val helper: Helper = Helper()

            fun run() {
                helper.process()
                this.validate()
                Logger.log()
                val local = Helper()
                local.doThing()
            }

            fun validate() {}
        }
        """
        let artifact = parser.parse(source: source, fileName: "Worker.kt")
        let worker = artifact.types.first { $0.name == "Worker" }
        return worker?.members.first { $0.name == "run" }?.callSites ?? []
    }

    @Test func capturesPropertySelfStaticAndLocals() {
        let sites = runCallSites()
        #expect(sites.contains { $0.methodName == "process" && $0.receiverType == "Helper" })
        #expect(sites.contains { $0.methodName == "validate" && $0.receiverType == nil })
        #expect(sites.contains { $0.methodName == "log" && $0.receiverType == "Logger" })
        #expect(sites.contains { $0.methodName == "doThing" && $0.receiverType == "Helper" })
    }

    /// A property with no explicit `: Type` annotation, initialized by a direct construction
    /// (`val helper = Helper()` — the idiomatic Kotlin form), must still get its type inferred so a
    /// call through it resolves instead of looking uncalled.
    @Test func unannotatedPropertyInfersTypeFromConstructionInitializer() {
        let source = """
        class Helper {
            fun process() {}
        }
        class Worker {
            private val helper = Helper()
            fun run() {
                helper.process()
            }
        }
        """
        let artifact = parser.parse(source: source, fileName: "Worker.kt")
        let worker = artifact.types.first { $0.name == "Worker" }
        let helperProperty = worker?.members.first { $0.name == "helper" }
        #expect(helperProperty?.type?.name == "Helper")

        let runMethod = worker?.members.first { $0.name == "run" }
        #expect(runMethod?.callSites.contains { $0.methodName == "process" && $0.receiverType == "Helper" } == true)
    }

    @Test func resolvesCallOnTypedParameter() {
        let source = """
        class Helper {
            fun process() {}
        }
        class Worker {
            fun run(helper: Helper) {
                helper.process()
            }
        }
        """
        let artifact = parser.parse(source: source, fileName: "Worker.kt")
        let worker = artifact.types.first { $0.name == "Worker" }
        let sites = worker?.members.first { $0.name == "run" }?.callSites ?? []
        #expect(sites.contains { $0.methodName == "process" && $0.receiverType == "Helper" })
    }

    /// A local initialized from a same-type method call (`val x = compute()`) resolves its receiver
    /// type from the method's unambiguous return type, the same way `val x = Helper()` already does —
    /// including when the method is declared *after* the caller.
    @Test func resolvesLocalFromSameTypeMethodCallReturnType() {
        let source = """
        class Widget {
            fun use() {}
        }
        class Worker {
            fun run() {
                val x = compute()
                x.use()
            }
            fun compute(): Widget = Widget()
        }
        """
        let artifact = parser.parse(source: source, fileName: "Worker.kt")
        let worker = artifact.types.first { $0.name == "Worker" }
        let sites = worker?.members.first { $0.name == "run" }?.callSites ?? []
        #expect(sites.contains { $0.methodName == "use" && $0.receiverType == "Widget" })
    }

    /// A bare `foo()` (an implicit-receiver call to a sibling method or top-level function) is
    /// captured as `.selfDispatch`; a construction `Foo()` (same grammar shape) now resolves to the
    /// constructor's fixed `init` member rather than being dropped.
    @Test func capturesBareImplicitSelfCallAndConstruction() {
        let source = """
        class Helper(val x: Int) {
            fun make() {}
        }
        class Worker {
            fun run() {
                helper()
                Helper(1)
            }
            fun helper() {}
        }
        """
        let artifact = parser.parse(source: source, fileName: "Worker.kt")
        let worker = artifact.types.first { $0.name == "Worker" }
        let sites = worker?.members.first { $0.name == "run" }?.callSites ?? []
        #expect(sites.contains { $0.methodName == "helper" && $0.receiver == .selfDispatch })
        #expect(sites.contains { $0.isConstruction && $0.receiver == .type("Helper") })
    }

    /// Calls made only from a property initializer, an `init { }` block, or a custom accessor are
    /// recorded so their targets aren't false-flagged as dead.
    @Test func capturesInitializerInitBlockAndAccessorCalls() {
        let source = """
        class Worker {
            val handler = makeHandler()
            init { wire() }
            val label: String get() = format()
            fun makeHandler(): Int = 0
            fun wire() {}
            fun format(): String = ""
        }
        """
        let artifact = parser.parse(source: source, fileName: "Worker.kt")
        let worker = artifact.types.first { $0.name == "Worker" }
        let allSites = (worker?.members ?? []).flatMap(\.callSites)
        #expect(allSites.contains { $0.methodName == "makeHandler" })
        #expect(allSites.contains { $0.methodName == "wire" })
        #expect(allSites.contains { $0.methodName == "format" })
    }

    /// `head.hop.method()` — the head resolves to a declared type but the hop is a property of
    /// *that* type, unknowable in this file, so it defers to `.propertyChain` for the post-merge
    /// pass instead of being dropped.
    @Test func chainedCallOnKnownHeadDefersToPropertyChain() {
        let source = """
        class Sink {
            fun write(message: String) {}
        }
        class Logger {
            val sink: Sink = Sink()
        }
        class Worker {
            val audit: Logger = Logger()

            fun run() {
                audit.sink.write("x")
            }
        }
        """
        let artifact = parser.parse(source: source, fileName: "Worker.kt")
        let worker = artifact.types.first { $0.name == "Worker" }
        let sites = worker?.members.first { $0.name == "run" }?.callSites ?? []
        #expect(sites.contains {
            $0.methodName == "write" && $0.receiver == .propertyChain(headTypeName: "Logger", hops: ["sink"])
        })
    }

    /// A chain whose head is a declared type name rather than a property is the static analogue
    /// (`Logger.sink.write()`), and defers the same way.
    @Test func chainedCallOnTypeNameHeadDefersToPropertyChain() {
        let source = """
        class Sink {
            fun write(message: String) {}
        }
        class Logger {
            companion object {
                val sink: Sink = Sink()
            }
        }
        class Worker {
            fun run() {
                Logger.sink.write("x")
            }
        }
        """
        let artifact = parser.parse(source: source, fileName: "Worker.kt")
        let worker = artifact.types.first { $0.name == "Worker" }
        let sites = worker?.members.first { $0.name == "run" }?.callSites ?? []
        #expect(sites.contains {
            $0.methodName == "write" && $0.receiver == .propertyChain(headTypeName: "Logger", hops: ["sink"])
        })
    }

    /// An `init { }` block is the primary constructor's body, so its calls belong to that member
    /// rather than to an initializer of its own — two `.initializer` members on one class would make
    /// the real constructor and its body look like separate constructors.
    @Test func initBlockCallsBelongToThePrimaryConstructor() {
        let source = """
        class Worker(val name: String) {
            init { wire() }
            fun wire() {}
        }
        """
        let artifact = parser.parse(source: source, fileName: "Worker.kt")
        let worker = artifact.types.first { $0.name == "Worker" }
        let initializers = worker?.members.filter { $0.kind == .initializer } ?? []
        #expect(initializers.count == 1)
        #expect(initializers.first?.parameters.map(\.internalName) == ["name"])
        #expect(initializers.first?.callSites.contains { $0.methodName == "wire" } == true)
    }

    /// With no primary-constructor parameters there is no initializer to fold into, so one is emitted
    /// parameterless rather than the block's calls being dropped.
    @Test func anInitBlockWithoutConstructorParametersStillGetsOneInitializer() {
        let source = """
        class Worker {
            init { wire() }
            fun wire() {}
        }
        """
        let artifact = parser.parse(source: source, fileName: "Worker.kt")
        let worker = artifact.types.first { $0.name == "Worker" }
        let initializers = worker?.members.filter { $0.kind == .initializer } ?? []
        #expect(initializers.count == 1)
        #expect(initializers.first?.parameters.isEmpty == true)
        #expect(initializers.first?.callSites.contains { $0.methodName == "wire" } == true)
    }

    /// Several `init { }` blocks are one constructor body split up, so every block's calls land on
    /// the same member.
    @Test func everyInitBlockFoldsIntoTheSamePrimaryConstructor() {
        let source = """
        class Worker(val name: String) {
            init { first() }
            init { second() }
            fun first() {}
            fun second() {}
        }
        """
        let artifact = parser.parse(source: source, fileName: "Worker.kt")
        let worker = artifact.types.first { $0.name == "Worker" }
        let initializers = worker?.members.filter { $0.kind == .initializer } ?? []
        #expect(initializers.count == 1)
        let names = initializers.first?.callSites.map(\.methodName) ?? []
        #expect(names.contains("first"))
        #expect(names.contains("second"))
    }

    /// A secondary constructor stays its own member: only the `init { }` block is the primary
    /// constructor's body.
    @Test func aSecondaryConstructorStaysSeparateFromTheFoldedInitBlock() {
        let source = """
        class Worker(val name: String) {
            constructor() : this("") { fallback() }
            init { wire() }
            fun wire() {}
            fun fallback() {}
        }
        """
        let artifact = parser.parse(source: source, fileName: "Worker.kt")
        let worker = artifact.types.first { $0.name == "Worker" }
        let initializers = worker?.members.filter { $0.kind == .initializer } ?? []
        #expect(initializers.count == 2)
        let primary = initializers.first { !$0.parameters.isEmpty }
        let secondary = initializers.first { $0.parameters.isEmpty }
        #expect(primary?.callSites.contains { $0.methodName == "wire" } == true)
        #expect(secondary?.callSites.contains { $0.methodName == "fallback" } == true)
        #expect(secondary?.callSites.contains { $0.methodName == "wire" } == false)
    }
}
