import Foundation

protocol Repository<Element>: AnyObject {
    associatedtype Element: Identifiable
    associatedtype Failure: Error = Never
    var count: Int { get }
    func find(_ id: Element.ID) -> Element?
    static func make() -> Self
}

struct Tree<Value: Comparable>: Equatable {
    indirect enum Node: Equatable {
        case leaf(Value)
        case branch([Tree<Value>], label: String)

        enum Direction: Int, CaseIterable {
            case up = 1, down
        }
    }

    struct Builder {
        final class Cursor {
            var depth = 0
            func descend() -> Int { depth }
        }

        var cursor: Cursor
        func build() -> Tree<Value>? { nil }
    }

    typealias Index = [String: [Tree<Value>]]

    var node: Node
    var index: Index
    var nested: [String: Result<[Value], Swift.Error>]
    var pair: (left: Value, right: Value?)
    var transform: (Value) throws -> Tree<Value>

    func map<Output: Comparable>(_ change: @escaping (Value) -> Output) -> Tree<Output>? where Value: Hashable { nil }
    func add(_ value: Value) {}
    func add(_ value: Value, at position: Int) {}

    static func == (left: Tree, right: Tree) -> Bool { left.node == right.node }
}

extension Tree where Value == String {
    enum Style { case plain, bold }
    var joined: String { "" }
}

extension Outer: CustomStringConvertible {
    var description: String { "outer" }
}

actor Registry<Key: Hashable & Sendable> {
    private var trees: [Key: Tree<Int>] = [:]
    func store(_ tree: Tree<Int>, for key: Key) { trees[key] = tree }
    nonisolated func describe(_ value: some CustomStringConvertible) -> any CustomStringConvertible { value }
}

class Outer {
    class Inner: Outer {
        struct Innermost {
            let owner: Outer.Inner
        }
    }

    var `default`: Inner.Innermost?
}
