#if canImport(AppKit)
import AppKit
import SwiftUI
import Testing
import AcaiCore
@testable import AcaiRender

/// A canvas lays out the boxes it hasn't rendered from these sizes, so they have to match the rendered ones.
@Suite("Type node metrics")
@MainActor
struct TypeNodeMetricsTests {
    enum Box: CaseIterable {
        case empty, stereotyped, tall, wide, enumeration, nonASCII
    }

    private func member(_ index: Int, _ text: String) -> MemberDisplayItem {
        MemberDisplayItem(
            id: "\(index)", text: text, isStatic: index.isMultiple(of: 2), isAbstract: index.isMultiple(of: 3),
            accessLevel: .public)
    }

    private func view(_ box: Box) -> TypeNodeView {
        let cases = (0..<5).map { EnumCaseDisplayItem(id: "\($0)", text: "case\($0)(value: Int)") }
        let tall = (0..<12).map { member($0, "+ property\($0): String") }
        return TypeNodeView(
            name: box == .nonASCII ? "GrößenübersichtFürÄußereMaße" : "OrderService",
            kind: box == .enumeration ? .enum : .protocol,
            stereotype: box == .stereotyped ? "a stereotype longer than the name" : nil,
            genericParameters: box == .stereotyped ? ["Element"] : [],
            properties: box == .tall ? tall : [],
            methods: box == .wide ? [member(1, "+ " + String(repeating: "parameter: Value, ", count: 6))] : [],
            enumCases: box == .enumeration ? cases : [],
            isSelected: false
        )
    }

    @Test("A box's computed size is the size it renders at", arguments: Box.allCases, [
        DynamicTypeSize.large, .accessibility3
    ])
    func computedSizeMatchesTheRenderedSize(box: Box, typeSize: DynamicTypeSize) {
        let rendered = NSHostingView(rootView: view(box).fixedSize().dynamicTypeSize(typeSize)).fittingSize
        let computed = view(box).size(in: TypeNodeMetrics(dynamicTypeSize: typeSize))

        // The view models ignore a difference of up to two points.
        #expect(abs(computed.width - rendered.width) <= 2, "computed \(computed), rendered \(rendered)")
        #expect(abs(computed.height - rendered.height) <= 2, "computed \(computed), rendered \(rendered)")
    }
}
#endif
