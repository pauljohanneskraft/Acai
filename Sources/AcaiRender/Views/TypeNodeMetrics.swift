import SwiftUI
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

struct TypeNodeFontSizes {
    let stereotype: CGFloat
    let name: CGFloat
    let member: CGFloat

    init(dynamicTypeSize: DynamicTypeSize) {
        stereotype = 10 * dynamicTypeSize.scaleFactor
        name = 13 * dynamicTypeSize.scaleFactor
        member = 11 * dynamicTypeSize.scaleFactor
    }
}

/// The text measurements a `TypeNodeView`'s size is made of.
public struct TypeNodeMetrics {
    let stereotype: MonospacedTextMetrics
    let name: MonospacedTextMetrics
    let member: MonospacedTextMetrics

    @MainActor
    public init(dynamicTypeSize: DynamicTypeSize) {
        let sizes = TypeNodeFontSizes(dynamicTypeSize: dynamicTypeSize)
        stereotype = MonospacedTextMetrics(fontSize: sizes.stereotype)
        name = MonospacedTextMetrics(fontSize: sizes.name, isSemibold: true)
        member = MonospacedTextMetrics(fontSize: sizes.member)
    }
}

struct MonospacedTextMetrics {
    #if canImport(AppKit)
    typealias PlatformFont = NSFont
    #else
    typealias PlatformFont = UIFont
    #endif

    private let font: PlatformFont
    private let characterWidth: CGFloat
    private let displayScale: CGFloat
    let lineHeight: CGFloat

    @MainActor
    init(fontSize: CGFloat, isSemibold: Bool = false) {
        #if canImport(AppKit)
        displayScale = NSScreen.main?.backingScaleFactor ?? 1
        #else
        displayScale = max(UITraitCollection.current.displayScale, 1)
        #endif
        font = .monospacedSystemFont(ofSize: fontSize, weight: isSemibold ? .semibold : .regular)
        characterWidth = NSAttributedString(string: "0", attributes: [.font: font]).size().width

        // SwiftUI's line height differs from the font's own by up to a point per line.
        let line = Text(verbatim: "0")
            .font(.system(size: fontSize, weight: isSemibold ? .semibold : .regular, design: .monospaced))
            .environment(\.displayScale, displayScale)
        var height: CGFloat = 0
        ImageRenderer(content: line).render { size, _ in height = size.height }
        lineHeight = height
    }

    /// Only ASCII is sure to be drawn in the monospaced font; anything else is measured.
    func width(of text: String) -> CGFloat {
        let width = text.utf8.allSatisfy { $0 < 0x80 }
            ? CGFloat(text.utf8.count) * characterWidth
            : NSAttributedString(string: text, attributes: [.font: font]).size().width
        return (width * displayScale).rounded(.up) / displayScale
    }
}
