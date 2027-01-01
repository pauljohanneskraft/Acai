import ArgumentParser

struct JSONFormattingOption: ParsableArguments {
    @Flag(name: .long, help: "Indent JSON output, which is compact by default.")
    var pretty = false

    func report(_ value: some Encodable) -> RenderedReport {
        .json(value, pretty: pretty)
    }
}
