import AcaiGit
import SwiftUI

/// One row in the project-level Findings list — kind/severity badges, the "Open in…" resolution,
/// "View Source", and, when suppression is available, a "Suppress"/"Un-suppress" action.
struct FindingRow: View {
    let finding: Finding
    let codebase: Codebase?
    /// `nil` hides the suppression action entirely — not wired in, or this row is already shown
    /// under "show suppressed too" without a store to act through.
    var isSuppressed: Bool = false
    var onToggleSuppressed: (() -> Void)?
    /// `nil` when `finding.cycle` is `nil` (every non-cycle finding), or when this row is shown
    /// somewhere with no project context to create a diagram in — mirrors
    /// `ViolationRowView.onViewAsDiagram`'s rationale.
    var onOpenCycle: (() -> Void)?
    /// `nil` whenever the codebase's history can't answer for this line — no repository, none
    /// cloned yet, or only a shallow cut of one — in which case the row simply omits authorship.
    var lastTouched: GitBlame.Line?

    var body: some View {
        VStack(alignment: .leading, spacing: .spacingL) {
            summary
                .openInCodeElement(finding.reference, codebase: codebase, relativePath: finding.location?.filePath)
            HStack(spacing: .spacingM) {
                if let codebase, let location = finding.location {
                    ViewSourceButton(codebase: codebase, relativePath: location.filePath)
                }
                if finding.cycle != nil, let onOpenCycle {
                    Button(action: onOpenCycle) {
                        Label(.app("View.FindingRow.ViewDiagram"), systemImage: "arrow.triangle.2.circlepath")
                    }
                    .accessibilityIdentifier("findings.row.viewAsDiagramButton")
                }
                if let onToggleSuppressed {
                    Button(action: onToggleSuppressed) {
                        Label(
                            isSuppressed ? .app("View.FindingRow.Show") : .app("View.FindingRow.Suppress"),
                            systemImage: isSuppressed ? "eye" : "eye.slash")
                    }
                    .accessibilityIdentifier(
                        isSuppressed ? "findings.row.unsuppressButton" : "findings.row.suppressButton")
                }
            }
        }
        .padding(.spacingS)
        .background(Color.secondary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .opacity(isSuppressed ? 0.6 : 1)
        // Without `.contain`, this row's own `.accessibilityIdentifier` bleeds down onto every
        // nested button (`ViewSourceButton`, "Suppress") and overwrites each one's own identifier
        // with this row's.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("findings.row.\(finding.id)")
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: .spacingXS) {
            HStack(spacing: .spacingS) {
                badge(text: finding.kind.title, systemImage: finding.kind.systemImage, tint: .secondary)
                badge(text: finding.severity.title, systemImage: finding.severity.systemImage, tint: severityTint)
                Spacer()
                Text(verbatim: finding.codebaseName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(verbatim: finding.title)
                .font(.callout.bold())
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: finding.message)
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let location = finding.location {
                Text(verbatim: "\(location.filePath):\(location.line)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            if let lastTouched {
                authorship(lastTouched)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    /// Who last changed the flagged declaration and how long it has stood — the signal for whether this is
    /// live code someone is working in or something nobody has opened in years. `.relative` rather
    /// than any arithmetic here, so every language phrases the age its own way.
    private func authorship(_ lastTouched: GitBlame.Line) -> some View {
        HStack(spacing: .spacingXS) {
            Image(systemName: "person.crop.circle")
            Text(.app("View.FindingRow.LastChangedBy \(lastTouched.authorName)"))
            Text(verbatim: "·")
            Text(lastTouched.changedAt, format: .relative(presentation: .named))
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("findings.row.lastTouched")
    }

    private var severityTint: Color {
        switch finding.severity {
        case .info:
            .secondary
        case .warning:
            .orange
        case .critical:
            .red
        }
    }

    private func badge(text: LocalizedStringResource, systemImage: String, tint: Color) -> some View {
        Label(text, systemImage: systemImage)
            .font(.caption.monospaced())
            .padding(.horizontal, .spacingXS).padding(.vertical, .spacingXXS)
            .background(tint.opacity(0.12))
            .foregroundStyle(tint)
            .clipShape(Capsule())
    }
}
