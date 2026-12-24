import Testing
@testable import AcaiJVM
@testable import AcaiCore

@Suite("Kotlin: property modifiers")
struct KotlinPropertyModifierTests {
    let parser = KotlinCodeParser()

    private func property(_ name: String, in source: String) -> Member? {
        parser.parse(source: source, fileName: "Settings.kt").types[0].members.first { $0.name == name }
    }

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

    @Test func byLazyWithModeIsLazy() {
        let tuned = property("tuned", in: """
        class Settings {
            val tuned: Int by lazy(LazyThreadSafetyMode.NONE) { 1 }
        }
        """)
        #expect(tuned?.modifiers.contains(.lazy) == true)
    }

    @Test func qualifiedKotlinLazyIsLazy() {
        let source = """
        class Settings {
            val config: Config by kotlin.lazy { Config() }
            val tuned: Int by kotlin.lazy(LazyThreadSafetyMode.NONE) { 1 }
        }
        """
        for name in ["config", "tuned"] {
            #expect(property(name, in: source)?.modifiers.contains(.lazy) == true, "\(name) is lazy")
        }
    }

    @Test func aPlainCallDelegateIsOnlyReadonly() {
        let model = property("model", in: """
        class Settings {
            val model: SettingsModel by viewModels()
        }
        """)
        #expect(model?.modifiers == [.readonly])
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

    @Test func aLazyOnAnotherReceiverIsNotLazy() {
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
