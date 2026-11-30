public class Song {
    public init(id: Int) {}
}

public class Factory {
    public func make() -> Int {
        _ = Song(id: 1)
        return 0
    }
}
