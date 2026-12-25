import Testing
@testable import AcaiDart
@testable import AcaiCore

@Suite("Dart: Nullable Types")
struct DartNullableTypeTests {
    let parser = DartCodeParser()

    private func member(_ source: String, named name: String) -> Member? {
        parser.parse(source: source, fileName: "repo.dart").types.first?.members.first { $0.name == name }
    }

    @Test func nullableGenericReturnTypeIsOptional() throws {
        let all = try #require(member(
            """
            class Repo {
              List<User>? all() { return null; }
            }
            """,
            named: "all"))
        #expect(all.type?.name == "List")
        #expect(all.type?.isOptional == true)
        #expect(all.type?.genericArguments.map(\.name) == ["User"])
    }

    @Test func nullableGenericParameterIsOptional() throws {
        let take = try #require(member(
            """
            class Repo {
              void take(List<User>? xs, String? s, {Future<int>? pending}) {}
            }
            """,
            named: "take"))
        #expect(take.parameters.map(\.internalName) == ["xs", "s", "pending"])
        #expect(take.parameters.map { $0.type?.name } == ["List", "String", "Future"])
        #expect(take.parameters.map { $0.type?.isOptional } == [true, true, true])
    }

    @Test func genericParameterKeepsItsTypeArguments() throws {
        let take = try #require(member(
            """
            class Repo {
              void take<T>(List<T> xs, Map<String, User>? table, [List<User>? rest]) {}
            }
            """,
            named: "take"))
        #expect(take.parameters.map { $0.type?.genericArguments.map(\.name) } == [["T"], ["String", "User"], ["User"]])
        #expect(take.parameters.map { $0.type?.isOptional } == [false, true, true])
        #expect(take.parameters.first?.type?.isArray == true)
    }

    @Test func nullableGenericFieldIsOptional() throws {
        let table = try #require(member(
            """
            class Repo {
              Map<String, int>? table;
            }
            """,
            named: "table"))
        #expect(table.type?.name == "Map")
        #expect(table.type?.isOptional == true)
        #expect(table.type?.genericArguments.map(\.name) == ["String", "int"])
    }

    @Test func nullableGenericGetterIsOptional() throws {
        let items = try #require(member(
            """
            class Repo {
              List<User>? get items => null;
            }
            """,
            named: "items"))
        #expect(items.isComputed == true)
        #expect(items.type?.name == "List")
        #expect(items.type?.isOptional == true)
        #expect(items.type?.genericArguments.map(\.name) == ["User"])
    }

    @Test func nullableGenericSetterIsOptional() throws {
        let items = try #require(member(
            """
            class Repo {
              set items(List<User>? v) {}
            }
            """,
            named: "items"))
        #expect(items.isComputed == true)
        #expect(items.type?.name == "List")
        #expect(items.type?.isOptional == true)
    }

    @Test func nullableGenericOperatorReturnTypeIsOptional() throws {
        let plus = try #require(member(
            """
            class Repo {
              List<User>? operator +(Repo other) => null;
            }
            """,
            named: "+"))
        #expect(plus.type?.name == "List")
        #expect(plus.type?.isOptional == true)
    }

    @Test func nullableGenericTopLevelFunctionReturnTypeIsOptional() throws {
        let load = try #require(parser.parse(
            source: "List<User>? load() { return null; }", fileName: "load.dart")
            .freestandingFunctions.first)
        #expect(load.type?.name == "List")
        #expect(load.type?.isOptional == true)
        #expect(load.type?.genericArguments.map(\.name) == ["User"])
    }
}
