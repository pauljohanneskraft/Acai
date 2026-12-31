import AcaiLibrary
import ArgumentParser

extension UnregisteredLanguageError {
    func commandLineError(describing analysis: String) -> ArgumentParser.ValidationError {
        ArgumentParser.ValidationError("\(analysis) can't be used. \(localizedDescription)")
    }
}
