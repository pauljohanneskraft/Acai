/// Holds at most `capacity` values, dropping the one unused for longest.
struct LeastRecentlyUsed<Key: Hashable, Value> {
    private let capacity: Int
    private var values: [Key: Value] = [:]
    private var keysByAge: [Key] = []

    var count: Int { values.count }

    init(capacity: Int) {
        self.capacity = capacity
    }

    mutating func value(for key: Key) -> Value? {
        guard let value = values[key] else { return nil }
        markUsed(key)
        return value
    }

    mutating func insert(_ value: Value, for key: Key) {
        values[key] = value
        markUsed(key)
        while keysByAge.count > capacity {
            values[keysByAge.removeFirst()] = nil
        }
    }

    mutating func removeAll(where shouldRemove: (Key, Value) -> Bool) {
        values = values.filter { !shouldRemove($0.key, $0.value) }
        keysByAge.removeAll { values[$0] == nil }
    }

    private mutating func markUsed(_ key: Key) {
        keysByAge.removeAll { $0 == key }
        keysByAge.append(key)
    }
}
