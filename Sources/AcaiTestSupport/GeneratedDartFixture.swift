import Foundation

/// Dart because its `LanguageConfiguration` carries a `generatedCodeFilter`. `model.g.dart`'s calls feed a call
/// graph and its branches make it the more complex file, so every surface that keeps it shows it.
public struct GeneratedDartFixture: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public func write(threshold: Int = 1) throws {
        try "class Model {\n  void run() {}\n}\n".write(
            to: directory.appendingPathComponent("model.dart"), atomically: true, encoding: .utf8)
        try generatedModel(threshold: threshold).write(
            to: directory.appendingPathComponent("model.g.dart"), atomically: true, encoding: .utf8)
    }

    #if os(macOS)
    /// `model.g.dart` changes twice and `model.dart` once, so only the generated file can be a hotspot.
    public func commitChurned() throws {
        let git = GitRepositoryFixture(directory: directory)
        try git.initialize()
        try git.write("Seed.md", "seed\n")
        try git.commitAll("seed")
        try write()
        try git.commitAll("add sources")
        try write(threshold: 2)
        try git.commitAll("edit generated source")
    }
    #endif

    /// A one-node limit fails only when the generated type is drawn too, which needs no window server to observe.
    public func breachesOneNodeLimit(_ message: String) -> Bool {
        message.contains("exceeding the limit of 1")
    }

    private func generatedModel(threshold: Int) -> String {
        """
        class GeneratedModel {
          void run() {
            stop();
          }
          void stop() {}
          String classify(int value) {
            if (value < \(threshold)) {
              return "low";
            }
            if (value > 10) {
              return "high";
            }
            return "mid";
          }
        }

        """
    }
}
