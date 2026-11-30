import Foundation
import Testing
@testable import AcaiCFamily
@testable import AcaiCore

@Suite("C/C++: pointers, handles, qualifiers and aliases")
struct CFamilyTypeFidelityTests {
    let c = CCodeParser()
    let cpp = CppCodeParser()

    private func field(_ artifact: CodeArtifact, _ typeName: String, _ member: String) -> Member? {
        artifact.types.first { $0.name == typeName }?.members.first { $0.name == member }
    }

    /// Structural edges are an enrichment product, so an edge assertion has to enrich first.
    private func edge(
        _ artifact: CodeArtifact, _ configuration: LanguageConfiguration, from source: String, label: String
    ) -> Relationship? {
        artifact.enriched(configuration: configuration)
            .relationships.first { $0.source.hasSuffix(source) && $0.label == label }
    }

    // MARK: - Pointer depth and array extents

    @Test func aPointerFieldRecordsItsDepthAndRendersIt() {
        let artifact = c.parse(source: """
        struct Logger { int level; };
        struct Product {
            const char *name;
            struct Logger *audit;
            struct Logger **owners;
            char currency[4];
            int flags[];
        };
        """, fileName: "shop.c")

        #expect(field(artifact, "Product", "name")?.type?.pointerDepth == 1)
        #expect(field(artifact, "Product", "audit")?.type?.pointerDepth == 1)
        #expect(field(artifact, "Product", "owners")?.type?.pointerDepth == 2)
        #expect(field(artifact, "Product", "currency")?.type?.arrayExtent == 4)
        #expect(field(artifact, "Product", "currency")?.type?.isArray == true)
        #expect(field(artifact, "Product", "flags")?.type?.arrayExtent == nil)
        #expect(field(artifact, "Product", "flags")?.type?.isArray == true)
        #expect(field(artifact, "Product", "name")?.type?.umlDisplayString() == "char *")
        #expect(field(artifact, "Product", "owners")?.type?.umlDisplayString() == "Logger **")
        #expect(field(artifact, "Product", "currency")?.type?.umlDisplayString() == "char[4]")
        #expect(field(artifact, "Product", "flags")?.type?.umlDisplayString() == "int[]")
    }

    @Test func aPointerReturnQualifiesTheReturnTypeButAFunctionPointerFieldDoesNot() {
        let artifact = c.parse(source: """
        struct Product { int id; };
        struct Holder {
            int (*callback)(int value);
        };
        struct Product *product_create(const char *name);
        """, fileName: "shop.c")

        let create = artifact.freestandingFunctions.first { $0.name == "product_create" }
        #expect(create?.type?.pointerDepth == 1)
        #expect(create?.parameters.first?.type?.pointerDepth == 1)
        #expect(field(artifact, "Holder", "callback")?.type?.pointerDepth == 0)
    }

    @Test func aPointerToARecordIsAnAggregationThatMayBeAbsent() {
        let artifact = c.parse(source: """
        struct Logger { int level; };
        struct Product {
            struct Logger audit;
            struct Logger *trace;
        };
        """, fileName: "shop.c")

        let owned = edge(artifact, c.configuration, from: "Product", label: "audit")
        #expect(owned?.kind == .composition)
        #expect(owned?.targetLabel == "1")
        let referenced = edge(artifact, c.configuration, from: "Product", label: "trace")
        #expect(referenced?.kind == .aggregation)
        #expect(referenced?.targetLabel == "0..1")
    }

    // MARK: - Smart pointers and product types

    @Test func eachHandleRelatesAsItsOwnershipRatherThanAsACollection() {
        // A distinct target per member: enrichment keeps one edge per pair, so reusing one type
        // would collapse every handle into whichever member came first.
        let artifact = cpp.parse(source: """
        #include <memory>
        class Engine { public: int rpm; };
        class Wheel { public: int size; };
        class Radio { public: int band; };
        class Seat { public: int row; };
        class Car {
            std::unique_ptr<Engine> engine;
            std::shared_ptr<Wheel> shared;
            std::weak_ptr<Radio> observer;
            std::vector<Seat> fleet;
        };
        """, fileName: "car.cpp")

        let unique = edge(artifact, cpp.configuration, from: "Car", label: "engine")
        #expect(unique?.kind == .composition)
        #expect(unique?.targetLabel == "0..1")
        #expect(unique?.target == "Engine")
        for (label, target) in [("shared", "Wheel"), ("observer", "Radio")] {
            let handle = edge(artifact, cpp.configuration, from: "Car", label: label)
            #expect(handle?.kind == .aggregation, "\(label)")
            #expect(handle?.targetLabel == "0..1", "\(label)")
            #expect(handle?.target == target, "\(label)")
        }
        let collection = edge(artifact, cpp.configuration, from: "Car", label: "fleet")
        #expect(collection?.kind == .aggregation)
        #expect(collection?.targetLabel == "*")
        #expect(collection?.target == "Seat")
    }

    @Test func aProductTypeHoldsItsMembersByValueAndIsNeverANodeItself() {
        let artifact = cpp.parse(source: """
        #include <tuple>
        #include <utility>
        #include <variant>
        class Engine { public: int rpm; };
        class Wheel { public: int size; };
        class Radio { public: int band; };
        class Car {
            std::pair<int, Engine> pairing;
            std::tuple<Wheel> single;
            std::variant<Radio> alternative;
        };
        """, fileName: "car.cpp")

        for (label, target) in [("pairing", "Engine"), ("single", "Wheel"), ("alternative", "Radio")] {
            let held = edge(artifact, cpp.configuration, from: "Car", label: label)
            #expect(held?.kind == .composition, "\(label)")
            #expect(held?.targetLabel == "1", "\(label)")
            #expect(held?.target == target, "\(label)")
        }
        let enriched = artifact.enriched(configuration: cpp.configuration)
        #expect(!enriched.relationships.contains { $0.target.contains("pair") || $0.target.contains("tuple") })
        #expect(!enriched.relationships.contains { $0.target.contains("variant") })
    }

    // MARK: - Modifiers

    @Test func virtualConstAndPureVirtualAreEachRecorded() {
        let artifact = cpp.parse(source: """
        class Priced {
        public:
            virtual double price() const = 0;
            virtual std::string describe() const;
            virtual void touch();
            double plain() const;
            void mutate();
        };
        """, fileName: "priced.cpp")

        let pure = field(artifact, "Priced", "price")
        #expect(pure?.modifiers.contains(.virtual) == true)
        #expect(pure?.modifiers.contains(.abstract) == true)
        #expect(pure?.modifiers.contains(.const) == true)

        let describe = field(artifact, "Priced", "describe")
        #expect(describe?.modifiers.contains(.virtual) == true)
        #expect(describe?.modifiers.contains(.const) == true)
        #expect(describe?.modifiers.contains(.abstract) == false)

        #expect(field(artifact, "Priced", "touch")?.modifiers.contains(.virtual) == true)
        #expect(field(artifact, "Priced", "touch")?.modifiers.contains(.const) == false)
        #expect(field(artifact, "Priced", "plain")?.modifiers.contains(.const) == true)
        #expect(field(artifact, "Priced", "plain")?.modifiers.contains(.virtual) == false)
        #expect(field(artifact, "Priced", "mutate")?.modifiers.isEmpty == true)
    }

    @Test func aConstQualifierSurvivesAPointerReturn() {
        let artifact = cpp.parse(source: """
        class Logger {
        public:
            Logger *clone() const;
        };
        """, fileName: "logger.cpp")

        let clone = field(artifact, "Logger", "clone")
        #expect(clone?.modifiers.contains(.const) == true)
        #expect(clone?.type?.pointerDepth == 1)
    }

    // MARK: - using aliases

    @Test func aUsingAliasIsATypeAliasAtEveryScopeItCanBeWritten() {
        let artifact = cpp.parse(source: """
        #include <vector>
        struct Money { double amount; };
        using Price = Money;
        template <typename T>
        using Boxed = std::vector<T>;
        class Logger {
        public:
            using Sink = Money;
        };
        """, fileName: "shop.cpp")

        let price = artifact.types.first { $0.name == "Price" }
        #expect(price?.kind == .typeAlias)
        #expect(price?.inheritedTypes.first?.name == "Money")
        let enriched = artifact.enriched(configuration: cpp.configuration)
        #expect(enriched.relationships.contains { $0.source == "Price" && $0.target == "Money" })

        let boxed = artifact.types.first { $0.name == "Boxed" }
        #expect(boxed?.kind == .typeAlias)
        #expect(boxed?.genericParameters.map(\.name) == ["T"])
        #expect(boxed?.inheritedTypes.first?.name == "std::vector")

        let sink = artifact.types.first { $0.name == "Logger" }?.nestedTypes.first { $0.name == "Sink" }
        #expect(sink?.kind == .typeAlias)
        #expect(sink?.inheritedTypes.first?.name == "Money")
    }

    // MARK: - Encoding

    @Test func indirectionIsEncodedOnlyWhenItCarriesInformation() throws {
        let plain = String(decoding: try JSONEncoder().encode(TypeReference(name: "Money")), as: UTF8.self)
        #expect(!plain.contains("pointerDepth"))
        #expect(!plain.contains("arrayExtent"))

        let indirect = TypeReference(name: "Money", isArray: true, pointerDepth: 2, arrayExtent: 4)
        let encoded = try JSONEncoder().encode(indirect)
        let text = String(decoding: encoded, as: UTF8.self)
        #expect(text.contains("\"pointerDepth\" : 2") || text.contains("\"pointerDepth\":2"))
        #expect(text.contains("arrayExtent"))
        #expect(try JSONDecoder().decode(TypeReference.self, from: encoded) == indirect)
    }
}
