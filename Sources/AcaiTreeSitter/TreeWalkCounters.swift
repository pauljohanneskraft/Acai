import AcaiCore

/// Counts tree work done while bound, so a test can assert a parse's shape instead of timing it.
public struct TreeWalkCounters: Sendable {
    @TaskLocal public static var current: TreeWalkCounters?

    public let nodeVisits = OperationCounter()
    public let childArrays = OperationCounter()

    public init() {}
}
