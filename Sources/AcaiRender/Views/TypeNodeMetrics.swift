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

    public init(dynamicTypeSize: DynamicTypeSize) {
        let sizes = TypeNodeFontSizes(dynamicTypeSize: dynamicTypeSize)
        stereotype = MonospacedTextMetrics(fontSize: sizes.stereotype, weight: .regular)
        name = MonospacedTextMetrics(fontSize: sizes.name, weight: .semibold)
        member = MonospacedTextMetrics(fontSize: sizes.member, weight: .regular)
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
    let lineHeight: CGFloat

    init(fontSize: CGFloat, weight: PlatformFont.Weight) {
        font = .monospacedSystemFont(ofSize: fontSize, weight: weight)
        characterWidth = NSAttributedString(string: "0", attributes: [.font: font]).size().width
        // Text heights round up to a pixel, which is half a point on most screens.
        lineHeight = ((font.ascender - font.descender) * 2).rounded(.up) / 2
    }

    /// Only ASCII is sure to be drawn in the monospaced font; anything else is measured.
    func width(of text: String) -> CGFloat {
        let width = text.utf8.allSatisfy { $0 < 0x80 }
            ? CGFloat(text.utf8.count) * characterWidth
            : NSAttributedString(string: text, attributes: [.font: font]).size().width
        return (width * 2).rounded(.up) / 2
    }
}
