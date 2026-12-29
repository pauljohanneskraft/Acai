import SwiftUI
import AcaiCore
import AcaiDiagram

// MARK: - Catalog Sidebar

struct FreeformDiagramCatalog: View {
    @ObservedObject var viewModel: FreeformDiagramViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: .spacingL) {
                Text(.app("View.FreeformDiagramCatalog.NodeCatalog"))
                    .font(.headline)
                    .padding(.horizontal)

                nodeTypeCatalog

                Divider()
                    .padding(.horizontal)

                Text(.app("View.FreeformDiagramCatalog.RelationshipCatalog"))
                    .font(.headline)
                    .padding(.horizontal)

                relationshipCatalog

                Divider()
                    .padding(.horizontal)

                Text(.app("View.FreeformDiagramCatalog.MessageCatalog"))
                    .font(.headline)
                    .padding(.horizontal)

                messageCatalog

                Divider()
                    .padding(.horizontal)

                Text(.app("View.FreeformDiagramCatalog.TransitionCatalog"))
                    .font(.headline)
                    .padding(.horizontal)

                transitionCatalog
            }
            .padding(.vertical)
        }
    }

    // MARK: - Node Type Catalog

    private var nodeTypeCatalog: some View {
        VStack(alignment: .leading, spacing: .spacingM) {
            ForEach(FreeformDiagramNodeKind.CatalogGroup.allCases, id: \.rawValue) { group in
                catalogSection(group.title) {
                    ForEach(FreeformDiagramNodeKind.cases(in: group)) { kind in
                        catalogButton(kind: kind)
                    }
                }
            }
        }
    }

    private func catalogSection<Content: View>(
        _ title: LocalizedStringResource,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: .spacingXXS) {
            Text(localized: title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal)
                .padding(.top, .spacingXXS)
            content()
        }
    }

    /// Tapping a catalog entry enters placement mode (`FreeformDiagramViewModel.beginPlacement(kind:)`):
    /// a ghost preview follows the cursor/touch and the next canvas tap commits the node there.
    /// Dragging the button onto the canvas still inserts directly via `.onDrag`/`handleCatalogDrop`.
    private func catalogButton(kind: FreeformDiagramNodeKind) -> some View {
        let isPending = viewModel.pendingPlacement == kind
        return Button {
            viewModel.beginPlacement(kind: kind)
        } label: {
            HStack {
                Image(systemName: kind.systemImage)
                    .frame(width: 20)
                Text(localized: kind.title)
                Spacer()
            }
            .padding(.horizontal)
            .padding(.vertical, .spacingXS)
            .background(isPending ? Color.accentColor.opacity(0.15) : Color.clear)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("catalog.nodeButton.\(kind.id)")
        .onDrag {
            NSItemProvider(object: kind.id as NSString)
        }
    }

    // MARK: - Relationship Catalog

    private var relationshipCatalog: some View {
        VStack(spacing: .spacingXS) {
            relationshipButton(kind: .inheritance)
            relationshipButton(kind: .conformance)
            relationshipButton(kind: .composition)
            relationshipButton(kind: .aggregation)
            relationshipButton(kind: .association)
            relationshipButton(kind: .dependency)
            relationshipButton(kind: .nesting)
            relationshipButton(kind: .extension)
        }
    }

    private func relationshipButton(kind: Relationship.Kind) -> some View {
        Button {
            // Selection *order* determines direction: first selected → second selected.
            let selected = viewModel.selectionOrder
            if selected.count == 2 {
                viewModel.addEdge(from: selected[0], to: selected[1], kind: kind)
                viewModel.lastUsedConnectionTool = .relationship(kind)
            }
        } label: {
            HStack {
                Image(systemName: "arrow.right")
                    .frame(width: 20)
                Text(localized: kind.title)
                Spacer()
            }
            .padding(.horizontal)
            .padding(.vertical, .spacingXS)
        }
        .buttonStyle(.plain)
        .disabled(viewModel.selectedNodeIDs.count != 2)
    }

    // MARK: - Message Catalog (sequence diagrams)

    /// Buttons that append a message between the selected lifelines, at the end of the
    /// timeline. Direction is first-selected → second-selected; one selected lifeline makes a
    /// self-message. Order/kind/label are editable afterwards in the inspector.
    private var messageCatalog: some View {
        let lifelines = viewModel.sequence.orderedLifelineSelection
        let twoSelected = lifelines.count == 2
        let oneSelected = lifelines.count == 1
        return VStack(spacing: .spacingXS) {
            messageButton(
                label: .app("View.FreeformDiagramCatalog.SynchronousMessage"),
                icon: "arrow.right", kind: .synchronous, enabled: twoSelected)
            messageButton(
                label: .app("View.FreeformDiagramCatalog.AsynchronousMessage"),
                icon: "arrow.right.to.line", kind: .asynchronous, enabled: twoSelected)
            messageButton(
                label: .app("View.FreeformDiagramCatalog.Return"),
                icon: "arrowshape.turn.up.left", kind: .return, enabled: twoSelected)
            messageButton(
                label: .app("View.FreeformDiagramCatalog.SelfMessage"),
                icon: "arrow.uturn.down", kind: .synchronous, enabled: oneSelected, isSelf: true)
            if !twoSelected && !oneSelected {
                Text(.app("View.FreeformDiagramCatalog.SelectOneTwoLifelines"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal)
            }
        }
    }

    // MARK: - Transition Catalog (state diagrams)

    /// Button that connects the selected states with a transition. Direction is
    /// first-selected → second-selected; one selected state makes a self-loop.
    /// Event/guard/action are editable afterwards in the inspector.
    private var transitionCatalog: some View {
        let states = viewModel.state.orderedStateSelection
        let twoSelected = states.count == 2
        let oneSelected = states.count == 1
        return VStack(spacing: .spacingXS) {
            Button {
                if twoSelected {
                    viewModel.state.addTransition(from: states[0], to: states[1])
                    viewModel.lastUsedConnectionTool = .transition
                } else if oneSelected, let only = states.first {
                    viewModel.state.addTransition(from: only, to: only)
                    viewModel.lastUsedConnectionTool = .transition
                }
            } label: {
                HStack {
                    Image(systemName: "arrow.right")
                        .frame(width: 20)
                    Text(localized: oneSelected
                        ? .app("View.FreeformDiagramCatalog.SelfTransition")
                        : .app("View.FreeformDiagramCatalog.Transition"))
                    Spacer()
                }
                .padding(.horizontal)
                .padding(.vertical, .spacingXS)
            }
            .buttonStyle(.plain)
            .disabled(!twoSelected && !oneSelected)
            if !twoSelected && !oneSelected {
                Text(.app("View.FreeformDiagramCatalog.SelectOneTwoStates"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal)
            }
        }
    }

    private func messageButton(
        label: LocalizedStringResource,
        icon: String,
        kind: SequenceDiagram.Message.Kind,
        enabled: Bool,
        isSelf: Bool = false
    ) -> some View {
        Button {
            let lifelines = viewModel.sequence.orderedLifelineSelection
            if isSelf, let only = lifelines.first {
                viewModel.sequence.addMessage(from: only, to: only, kind: kind)
                viewModel.lastUsedConnectionTool = .message(kind)
            } else if lifelines.count == 2 {
                viewModel.sequence.addMessage(from: lifelines[0], to: lifelines[1], kind: kind)
                viewModel.lastUsedConnectionTool = .message(kind)
            }
        } label: {
            HStack {
                Image(systemName: icon)
                    .frame(width: 20)
                Text(localized: label)
                Spacer()
            }
            .padding(.horizontal)
            .padding(.vertical, .spacingXS)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}
