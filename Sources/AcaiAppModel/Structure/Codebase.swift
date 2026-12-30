import Foundation
import AcaiCore

public struct Codebase: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID = UUID()
    public var name: String
    public var directoryPath: String
    /// What re-establishes access to `directoryPath` after relaunch under the sandbox. `nil` for an
    /// app-managed directory (see `managedCheckout`) and for codebases added before this field
    /// existed — those fall back to the plain path, which the sandbox may refuse.
    public var securityScopedBookmark: SecurityScopedBookmark?
    /// Set when the app cloned this codebase's folder itself. `directoryPath` is then an
    /// app-managed worktree, `securityScopedBookmark` stays `nil`, and `repository` names the remote.
    public var managedCheckout: ManagedCheckout?
    public var hasArtifact: Bool = false
    public var lastIndexed: Date?
    /// `nil` for a codebase indexed before this field existed, or one whose fingerprint couldn't be
    /// computed.
    public var indexedFingerprint: CodeStateFingerprint?
    public var hasParseErrors: Bool = false
    public var parseDiagnosticCount: Int = 0
    public var qualityCheck: QualityCheckConfiguration?
    /// Applied at indexing time; `nil` means unfiltered.
    public var fileFilter: FileFilter?
    /// The remote this codebase's content comes from: the one the app cloned for a
    /// `managedCheckout`, or the `origin` a picked local folder turned out to track.
    public var repository: CodebaseRepositoryReference?
    /// `nil` until a first index offers the route, so codebases indexed before it existed are never offered one.
    public var guidedRoute: GuidedRouteOffer?
    /// A revision a local folder is analysed at, read from its repository's history without touching
    /// the checkout. `nil` means the working tree. Never set for a `managedCheckout`, whose revision
    /// is `repository.ref`.
    public var analysedRevision: String?

    public init(
        id: UUID = UUID(), name: String, directoryPath: String,
        securityScopedBookmark: SecurityScopedBookmark? = nil, managedCheckout: ManagedCheckout? = nil,
        hasArtifact: Bool = false, lastIndexed: Date? = nil, indexedFingerprint: CodeStateFingerprint? = nil,
        hasParseErrors: Bool = false, parseDiagnosticCount: Int = 0, qualityCheck: QualityCheckConfiguration? = nil,
        fileFilter: FileFilter? = nil, repository: CodebaseRepositoryReference? = nil,
        guidedRoute: GuidedRouteOffer? = nil, analysedRevision: String? = nil
    ) {
        self.id = id
        self.name = name
        self.directoryPath = directoryPath
        self.securityScopedBookmark = securityScopedBookmark
        self.managedCheckout = managedCheckout
        self.hasArtifact = hasArtifact
        self.lastIndexed = lastIndexed
        self.indexedFingerprint = indexedFingerprint
        self.hasParseErrors = hasParseErrors
        self.parseDiagnosticCount = parseDiagnosticCount
        self.qualityCheck = qualityCheck
        self.fileFilter = fileFilter
        self.repository = repository
        self.guidedRoute = guidedRoute
        self.analysedRevision = analysedRevision
    }

    /// The revision the analysis reflects when it isn't the working tree.
    public var pinnedRevision: String? {
        managedCheckout == nil ? analysedRevision : nil
    }
}

extension Codebase {
    private enum CodingKeys: String, CodingKey {
        case id, name, directoryPath, securityScopedBookmark, managedCheckout, hasArtifact, lastIndexed
        case indexedFingerprint, hasParseErrors, parseDiagnosticCount, qualityCheck, fileFilter, repository
        case guidedRoute, analysedRevision
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decode(String.self, forKey: .name)
        directoryPath = try container.decode(String.self, forKey: .directoryPath)
        securityScopedBookmark = try container.decodeIfPresent(
            SecurityScopedBookmark.self, forKey: .securityScopedBookmark)
        managedCheckout = try container.decodeIfPresent(ManagedCheckout.self, forKey: .managedCheckout)
        hasArtifact = try container.decodeIfPresent(Bool.self, forKey: .hasArtifact) ?? false
        lastIndexed = try container.decodeIfPresent(Date.self, forKey: .lastIndexed)
        indexedFingerprint = try container.decodeIfPresent(CodeStateFingerprint.self, forKey: .indexedFingerprint)
        hasParseErrors = try container.decodeIfPresent(Bool.self, forKey: .hasParseErrors) ?? false
        parseDiagnosticCount = try container.decodeIfPresent(Int.self, forKey: .parseDiagnosticCount) ?? 0
        qualityCheck = try container.decodeIfPresent(QualityCheckConfiguration.self, forKey: .qualityCheck)
        fileFilter = try container.decodeIfPresent(FileFilter.self, forKey: .fileFilter)
        repository = try container.decodeIfPresent(CodebaseRepositoryReference.self, forKey: .repository)
        guidedRoute = try container.decodeIfPresent(GuidedRouteOffer.self, forKey: .guidedRoute)
        analysedRevision = try container.decodeIfPresent(String.self, forKey: .analysedRevision)
    }
}

public enum GuidedRouteOffer: String, Codable, Hashable, Sendable {
    case offered
    case dismissed
}
