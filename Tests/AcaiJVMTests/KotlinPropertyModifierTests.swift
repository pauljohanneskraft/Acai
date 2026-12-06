import Testing
@testable import AcaiJVM
@testable import AcaiCore

@Suite("Kotlin: property modifiers")
struct KotlinPropertyModifierTests {
    let parser = KotlinCodeParser()

    private func property(_ name: String, in source: String) -> Member? {
        parser.parse(source: source, fileName: "Settings.kt").types[0].members.first { $0.name == name }
    }

    /// `lateinit` means assigned after construction, which is `.late` — the case Dart's `late` uses.
    @Test func lateinitIsLateNotLazy() {
        let handler = property("handler", in: """
        class Settings {
            lateinit var handler: Handler
        }
        """)
        #expect(handler?.modifiers.contains(.late) == true)
        #expect(handler?.modifiers.contains(.lazy) == false)
    }

    @Test func byLazyIsLazy() {
        let config = property("config", in: """
        class Settings {
            val config: Config by lazy { Config() }
        }
        """)
        #expect(config?.modifiers.contains(.lazy) == true)
        #expect(config?.modifiers.contains(.late) == false)
    }

    /// `lazy` takes an optional thread-safety mode, which nests a second call around the callee.
    @Test func byLazyWithModeIsLazy() {
        let tuned = property("tuned", in: """
        class Settings {
            val tuned: Int by lazy(LazyThreadSafetyMode.NONE) { 1 }
        }
        """)
        #expect(tuned?.modifiers.contains(.lazy) == true)
    }

    @Test func otherDelegatesAreNotLazy() {
        let source = """
        class Settings {
            val stored: Other by delegate
            var observed: Int by Delegates.observable(0)
            val fromMap: String by map
        }
        """
        for name in ["stored", "observed", "fromMap"] {
            #expect(property(name, in: source)?.modifiers.contains(.lazy) == false, "\(name) is not lazy")
        }
    }

    /// A delegate named `lazy` on another receiver is that receiver's member, not Kotlin's `lazy`.
    @Test func qualifiedLazyIsNotLazy() {
        let cached = property("cached", in: """
        class Settings {
            val cached: Int by Cache.lazy { 1 }
        }
        """)
        #expect(cached?.modifiers.contains(.lazy) == false)
    }

    @Test func aPlainPropertyIsNeitherLateNorLazy() {
        let plain = property("plain", in: """
        class Settings {
            var plain: Int = 0
        }
        """)
        #expect(plain?.modifiers.contains(.late) == false)
        #expect(plain?.modifiers.contains(.lazy) == false)
    }
}
