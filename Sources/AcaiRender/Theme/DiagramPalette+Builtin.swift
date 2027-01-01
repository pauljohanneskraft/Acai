import SwiftUI
import AcaiCore
import AcaiDiagram

/// Builds the bundled ``DiagramPalette/light`` and ``DiagramPalette/dark`` themes. Light values
/// are the app's established pastels; dark values are derived from each family's base hue so the
/// whole set shifts together. Third-party themes don't go through here — they construct a
/// `DiagramPalette` directly.
extension DiagramPalette {

    static func make(isDark: Bool) -> DiagramPalette {
        let tones = Tones(isDark: isDark)
        return DiagramPalette(
            canvasInk: CanvasInkColors(
                background: isDark ? Color(white: 0.12) : .white,
                primaryInk: isDark ? Color(white: 0.92) : Color(white: 0.10),
                secondaryInk: isDark ? Color(white: 0.82) : Color(white: 0.15),
                mutedInk: isDark ? Color(white: 0.60) : Color(white: 0.35)
            ),
            edges: EdgeColors(
                line: isDark ? Color(white: 0.62) : Color(white: 0.40),
                decorationFill: isDark ? Color(white: 0.18) : Color(white: 0.96),
                labelInk: isDark ? Color(white: 0.82) : Color(white: 0.15)
            ),
            neutralStructure: NeutralStructureColors(
                border: isDark ? Color(white: 0.55) : Color(white: 0.45),
                subtleSurface: isDark ? Color(white: 0.20) : Color(white: 0.93)
            ),
            stateMachine: StateMachineColors(
                background: Tint.blue.kindColors(isDark: isDark).header,
                choiceBackground: tones.color(dark: (0.11, 0.30, 0.28), light: Color(red: 1.0, green: 0.98, blue: 0.9)),
                solidFill: isDark ? Color(white: 0.82) : Color(white: 0.15)
            ),
            callGraph: CallGraphColors(
                inScopeFill: Tint.blue.kindColors(isDark: isDark).header,
                outOfScopeFill: isDark ? Color(white: 0.22) : Color(white: 0.96)
            ),
            freeformDecorations: FreeformDecorationColors(
                useCaseFill: tones.color(dark: (0.70, 0.30, 0.26), light: Color(red: 0.96, green: 0.95, blue: 1.0)),
                useCaseBorder: tones.color(dark: (0.70, 0.42, 0.70), light: Color(red: 0.58, green: 0.52, blue: 0.82)),
                noteFill: tones.color(dark: (0.13, 0.28, 0.26), light: Color(red: 1.0, green: 0.99, blue: 0.94)),
                noteBorder: tones.color(dark: (0.13, 0.45, 0.68), light: Color(red: 0.82, green: 0.75, blue: 0.42)),
                methodFill: Tint.blue.kindColors(isDark: isDark).header,
                methodBorder: isDark ? Color(white: 0.50) : Color(white: 0.60),
                actorFill: tones.color(dark: (0.50, 0.24, 0.24), light: Color(red: 0.95, green: 0.99, blue: 0.99)),
                actorBorder: tones.color(dark: (0.50, 0.40, 0.68), light: Color(red: 0.45, green: 0.72, blue: 0.72)),
                actorIcon: tones.color(dark: (0.50, 0.46, 0.80), light: Color(red: 0.30, green: 0.60, blue: 0.60)),
                databaseFill: tones.color(dark: (0.97, 0.24, 0.26), light: Color(red: 1.0, green: 0.96, blue: 0.97)),
                databaseBorder: tones.color(dark: (0.97, 0.42, 0.70), light: Color(red: 0.82, green: 0.52, blue: 0.58)),
                databaseIcon: tones.color(dark: (0.97, 0.48, 0.80), light: Color(red: 0.72, green: 0.40, blue: 0.48)),
                artifactFill: tones.color(dark: (0.53, 0.24, 0.25), light: Color(red: 0.95, green: 0.98, blue: 0.99)),
                artifactBorder: tones.color(dark: (0.53, 0.42, 0.70), light: Color(red: 0.40, green: 0.65, blue: 0.75)),
                artifactIcon: tones.color(dark: (0.53, 0.48, 0.80), light: Color(red: 0.30, green: 0.55, blue: 0.65))
            ),
            exportTheme: isDark ? .dark : .default,
            typeColors: { Tint($0).kindColors(isDark: isDark) },
            participantColors: { Tint($0).kindColors(isDark: isDark) },
            containerColors: { $0.colors(isDark: isDark) }
        )
    }
}

private struct Tones {
    let isDark: Bool

    /// The authored `light` value, or a hue/saturation/brightness shade in dark.
    func color(dark: (Double, Double, Double), light: Color) -> Color {
        isDark ? Color(hue: dark.0, saturation: dark.1, brightness: dark.2) : light
    }
}

private extension Tint {
    /// Light = authored pastels; dark = derived from the tint's hue.
    func kindColors(isDark: Bool) -> KindColors {
        KindColors(
            header: isDark ? derived(saturation: 0.30, brightness: 0.26) : lightHeader,
            body: isDark ? derived(saturation: 0.18, brightness: 0.18) : lightBody,
            border: isDark ? derived(saturation: 0.40, brightness: 0.66) : lightBorder,
            accent: isDark ? derived(saturation: 0.55, brightness: 0.90) : lightAccent
        )
    }
}

private extension ContainerTint {
    func colors(isDark: Bool) -> ContainerColors {
        guard isDark else {
            switch self {
            case .package:
                return ContainerColors(
                    fill: Color(red: 0.96, green: 0.93, blue: 0.88),
                    header: Color(red: 0.91, green: 0.86, blue: 0.78),
                    border: Color(red: 0.68, green: 0.58, blue: 0.42))
            case .boundary:
                return ContainerColors(
                    fill: Color(red: 1.0, green: 0.97, blue: 0.90),
                    header: Color(red: 0.96, green: 0.92, blue: 0.82),
                    border: Color(red: 0.78, green: 0.65, blue: 0.35))
            case .subsystem:
                return ContainerColors(
                    fill: Color(red: 0.90, green: 0.96, blue: 0.98),
                    header: Color(red: 0.82, green: 0.92, blue: 0.96),
                    border: Color(red: 0.40, green: 0.65, blue: 0.75))
            }
        }
        let hue: Double
        switch self {
        case .package:
            hue = 0.09
        case .boundary:
            hue = 0.11
        case .subsystem:
            hue = 0.53
        }
        return ContainerColors(
            fill: Color(hue: hue, saturation: 0.26, brightness: 0.22),
            header: Color(hue: hue, saturation: 0.32, brightness: 0.30),
            border: Color(hue: hue, saturation: 0.42, brightness: 0.68))
    }
}
