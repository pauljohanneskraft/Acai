import AcaiAppModel
import Foundation

extension OperationCompletionNotice {
    /// The outcome in words: a notification carries no colour the user could read it from.
    var title: LocalizedStringResource {
        switch (operation.work, outcome) {
        case (.reindex, .succeeded):
            .app("OperationCompletionNotice.IndexingFinished")
        case (.reindex, .failed):
            .app("OperationCompletionNotice.IndexingFailed")
        case (.clone, .succeeded):
            .app("OperationCompletionNotice.CloneFinished")
        case (.clone, .failed):
            .app("OperationCompletionNotice.CloneFailed")
        case (.exportAtlas, .succeeded):
            .app("OperationCompletionNotice.AtlasExportFinished")
        case (.exportAtlas, .failed):
            .app("OperationCompletionNotice.AtlasExportFailed")
        }
    }
}
