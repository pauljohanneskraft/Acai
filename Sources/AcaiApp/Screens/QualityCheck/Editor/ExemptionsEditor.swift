import SwiftUI
import AcaiAppModel
import AcaiQuality

/// Editor for a budget's `exclude` carve-outs: the types an otherwise matching budget skips.
struct ExemptionsEditor: View {
    @Binding var budget: MetricBudget
    let identifierPrefix: String

    private var exemptions: BudgetExemptions { BudgetExemptions(of: budget) }

    var body: some View {
        VStack(alignment: .leading, spacing: .spacingS) {
            header
            if exemptions.selectors.isEmpty {
                ActionableEmptyState(
                    text: .app("View.ExemptionsEditor.NoExemptions"),
                    systemImage: "slash.circle",
                    identifier: "\(identifierPrefix).emptyState",
                    fillsContainer: false,
                    actions: {
                        Button(action: add) {
                            Label(.app("View.ExemptionsEditor.AddExemption"), systemImage: "plus")
                        }
                        .accessibilityIdentifier("\(identifierPrefix).emptyState.add")
                    })
            } else {
                ForEach(exemptions.selectors.indices, id: \.self) { index in
                    row(index)
                }
            }
        }
        .padding(.top, .spacingXS)
    }

    private var header: some View {
        HStack {
            Text(.app("View.ExemptionsEditor.Exemptions")).font(.caption.bold()).foregroundStyle(.secondary)
            if !exemptions.selectors.isEmpty {
                Text(exemptions.selectors.count, format: .number).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button(action: add) {
                Label(.app("View.ExemptionsEditor.AddExemption"), systemImage: "plus.circle.fill")
                    .labelStyle(.iconOnly)
                    .padding(.spacingS)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(.app("View.ExemptionsEditor.AddExemption"))
            .accessibilityLabel(.app("View.ExemptionsEditor.AddExemption"))
            .accessibilityIdentifier("\(identifierPrefix).add")
        }
    }

    private func row(_ index: Int) -> some View {
        VStack(alignment: .leading, spacing: .spacingXS) {
            HStack(alignment: .firstTextBaseline) {
                Text(.app("View.ExemptionsEditor.Exemption \(index + 1)"))
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Spacer()
                Button(role: .destructive) {
                    remove(index)
                } label: {
                    Label(.app("View.ExemptionsEditor.Delete"), systemImage: "minus.circle.fill")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.red)
                        .padding(.spacingS)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(.app("View.ExemptionsEditor.Delete"))
                .accessibilityLabel(.app("View.ExemptionsEditor.DeleteExemption \(index + 1)"))
                .accessibilityIdentifier("\(identifierPrefix).\(index).delete")
            }
            SelectorEditor(
                title: .app("View.ExemptionsEditor.ExemptWhereAllMatch"),
                selector: selector(index),
                identifierPrefix: "\(identifierPrefix).\(index)")
            problemLabel(index)
        }
        .padding(.spacingS)
        .background(Color.secondary.opacity(0.09))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("\(identifierPrefix).\(index)")
        .contextMenu {
            Button(action: add) {
                Label(.app("View.ExemptionsEditor.AddExemption"), systemImage: "plus")
            }
            Button(role: .destructive) {
                remove(index)
            } label: {
                Label(.app("View.ExemptionsEditor.Delete"), systemImage: "trash")
            }
        }
    }

    @ViewBuilder
    private func problemLabel(_ index: Int) -> some View {
        if let problem = exemptions.problem(at: index) {
            Label {
                Text(localized: problem.explanation)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
            }
            .font(.caption)
            .foregroundStyle(.red)
            .accessibilityIdentifier("\(identifierPrefix).\(index).error")
        }
    }

    // MARK: - Mutation

    /// Goes through `BudgetExemptions`, so an emptied list goes back to absent by one stated rule.
    private func selector(_ index: Int) -> Binding<AcaiQuality.Selector> {
        Binding(
            get: {
                let selectors = exemptions.selectors
                return selectors.indices.contains(index) ? selectors[index] : AcaiQuality.Selector()
            },
            set: { newValue in
                var updated = exemptions
                updated.update(newValue, at: index)
                budget = updated.applied(to: budget)
            })
    }

    private func add() {
        var updated = exemptions
        updated.add()
        budget = updated.applied(to: budget)
    }

    private func remove(_ index: Int) {
        var updated = exemptions
        updated.remove(at: index)
        budget = updated.applied(to: budget)
    }
}

extension BudgetExemptions.Problem {
    var explanation: LocalizedStringResource {
        switch self {
        case .exemptsEverything:
            .app("BudgetExemptions.Problem.ExemptsEverything")
        case .blankPattern:
            .app("BudgetExemptions.Problem.BlankPattern")
        case .paddedPattern:
            .app("BudgetExemptions.Problem.PaddedPattern")
        case .patternTooLong:
            .app("BudgetExemptions.Problem.PatternTooLong \(BudgetExemptions.maximumPatternLength)")
        }
    }
}
