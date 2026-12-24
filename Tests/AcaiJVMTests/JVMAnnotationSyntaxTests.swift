import Testing
@testable import AcaiJVM
@testable import AcaiCore

@Suite("JVM: Annotation syntax")
struct JVMAnnotationSyntaxTests {

    @Test func javaQualifiedAnnotationKeepsItsSimpleNameAndArguments() throws {
        let source = """
        @javax.persistence.Entity(name = "users")
        public class User {}
        """
        let user = try #require(JavaCodeParser().parse(source: source, fileName: "User.java").types.first)
        #expect(user.annotations == [Annotation(name: "Entity", arguments: "name = \"users\"")])
    }

    @Test func kotlinUseSiteTargetIsNotPartOfTheName() throws {
        let source = """
        class User {
            @get:JvmName("fullName")
            val name: String = ""

            @field:Inject
            var repository: Repository? = null
        }
        """
        let user = try #require(KotlinCodeParser().parse(source: source, fileName: "User.kt").types.first)
        let name = user.members.first { $0.name == "name" }
        let repository = user.members.first { $0.name == "repository" }
        #expect(name?.annotations == [Annotation(name: "JvmName", arguments: "\"fullName\"")])
        #expect(repository?.annotations == [Annotation(name: "Inject")])
    }

    @Test func kotlinMultiAnnotationYieldsOneAnnotationPerEntry() throws {
        let source = """
        class User {
            @[Inject Named("primary")]
            var repository: Repository? = null
        }
        """
        let user = try #require(KotlinCodeParser().parse(source: source, fileName: "User.kt").types.first)
        let repository = user.members.first { $0.name == "repository" }
        #expect(repository?.annotations == [
            Annotation(name: "Inject"), Annotation(name: "Named", arguments: "\"primary\"")
        ])
    }

    @Test func kotlinQualifiedAnnotationKeepsItsSimpleName() throws {
        let source = """
        @javax.inject.Singleton
        class Registry
        """
        let registry = try #require(KotlinCodeParser().parse(source: source, fileName: "Registry.kt").types.first)
        #expect(registry.annotations == [Annotation(name: "Singleton")])
    }
}
