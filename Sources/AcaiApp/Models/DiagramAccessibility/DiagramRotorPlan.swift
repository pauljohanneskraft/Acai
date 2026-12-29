import CoreGraphics
import AcaiDiff

/// VoiceOver's reading order over a canvas — rows top to bottom, leading to trailing — and its rotors' entries.
struct DiagramRotorPlan {
    struct Element: Identifiable, Equatable {
        let id: String
        let label: String
        let delta: DeltaStatus?
        let frame: CGRect
        /// Set on a connection drawn by `DiagramEdgeLayer`; other connections bring their own view and element.
        var identifier: String?
    }

    let elements: [Element]
    let connections: [Element]
    /// The connections `DiagramEdgeLayer` exposes to VoiceOver.
    let drawnConnections: [Element]
    /// A node's entry names its change; a connection's label already does.
    let changed: [Element]
    private let priorities: [String: Double]
    private let connectionLabels: [String: String]

    /// `groupingBoxes` take their place in the reading order but join no rotor.
    init(elements: [Element], connections: [Element] = [], groupingBoxes: [Element] = []) {
        self.elements = elements.inReadingOrder
        self.connections = connections.inReadingOrder
        self.drawnConnections = self.connections.filter { $0.identifier != nil }
        self.changed = self.elements.filter { $0.delta.isChange }.map { element in
            Element(
                id: element.id,
                label: DiagramElementDescription(label: element.label, details: element.delta.changeDetails).summary,
                delta: element.delta, frame: element.frame
            )
        } + self.connections.filter { $0.delta.isChange }
        self.priorities = Dictionary(
            (self.elements.interleaving(groupingBoxes) + self.connections).enumerated().map {
                ($0.element.id, -Double($0.offset + 1))
            },
            uniquingKeysWith: { first, _ in first }
        )
        self.connectionLabels = Dictionary(
            self.connections.map { ($0.id, $0.label) }, uniquingKeysWith: { first, _ in first }
        )
    }

    /// Below the default 0, so any other canvas element stays ahead of it in order and in hit testing.
    func sortPriority(of id: String) -> Double {
        priorities[id] ?? 0
    }

    func label(ofConnection id: String) -> String? {
        connectionLabels[id]
    }
}

extension DiagramRotorPlan.Element {
    /// The 44pt square a connection's accessibility element occupies at `midpoint`.
    init(connection id: String, label: String, delta: DeltaStatus?, midpoint: CGPoint, identifier: String? = nil) {
        self.init(
            id: id, label: label, delta: delta,
            frame: CGRect(x: midpoint.x - 22, y: midpoint.y - 22, width: 44, height: 44), identifier: identifier
        )
    }

    init(
        connection id: String, label: String, delta: DeltaStatus?, from source: CGRect, to target: CGRect,
        identifier: String? = nil
    ) {
        self.init(
            connection: id, label: label, delta: delta,
            midpoint: CGPoint(x: (source.midX + target.midX) / 2, y: (source.midY + target.midY) / 2),
            identifier: identifier
        )
    }
}

extension [DiagramRotorPlan.Element] {
    /// An element starting above the centre line of its row's topmost element reads in that row.
    fileprivate var inReadingOrder: [DiagramRotorPlan.Element] {
        let topDown = sorted { ($0.frame.minY, $0.frame.minX, $0.id) < ($1.frame.minY, $1.frame.minX, $1.id) }
        var rows: [[DiagramRotorPlan.Element]] = []
        for element in topDown {
            if let first = rows.last?.first, element.frame.minY < first.frame.midY {
                rows[rows.count - 1].append(element)
            } else {
                rows.append([element])
            }
        }
        return rows.flatMap { row in
            row.sorted { ($0.frame.minX, $0.frame.minY, $0.id) < ($1.frame.minX, $1.frame.minY, $1.id) }
        }
    }

    /// Each box reads just before the first element inside it; in the rows, a tall box would merge those it spans.
    fileprivate func interleaving(_ boxes: [DiagramRotorPlan.Element]) -> [DiagramRotorPlan.Element] {
        let outermostFirst = boxes.sorted { lhs, rhs in
            lhs.frame.area == rhs.frame.area ? lhs.id < rhs.id : lhs.frame.area > rhs.frame.area
        }
        var boxesBefore: [Int: [DiagramRotorPlan.Element]] = [:]
        for box in outermostFirst {
            let index = firstIndex { box.frame.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
                ?? firstIndex { ($0.frame.minY, $0.frame.minX) > (box.frame.minY, box.frame.minX) }
                ?? count
            boxesBefore[index, default: []].append(box)
        }
        return indices.flatMap { (boxesBefore[$0] ?? []) + [self[$0]] } + (boxesBefore[count] ?? [])
    }
}

extension CGRect {
    fileprivate var area: CGFloat {
        width * height
    }
}

extension DeltaStatus? {
    fileprivate var isChange: Bool {
        switch self {
        case .added, .removed, .changed:
            true
        case .unchanged, nil:
            false
        }
    }
}
