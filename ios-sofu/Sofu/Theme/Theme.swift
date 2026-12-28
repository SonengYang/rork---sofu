import SwiftUI
import CoreText

enum Palette {
    static let canvas = Color(hex: 0xF7F5F1)
    static let ink = Color(hex: 0x1C1B19)
    static let secondary = Color(hex: 0x68635B)
    static let hairline = Color(hex: 0xE6E2DA)
    static let green = Color(hex: 0x2F4A3F)
    static let surface = Color(hex: 0xFBFAF7)
    static let greenTint = Color(hex: 0x2F4A3F).opacity(0.08)
}

enum Layout {
    static let margin: CGFloat = 16
    static let radius: CGFloat = 16
    static let maxContentWidth: CGFloat = 620
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    init(hexString: String) {
        let cleaned = hexString.replacingOccurrences(of: "#", with: "")
        self.init(hex: UInt32(cleaned, radix: 16) ?? 0x888888)
    }
}

enum SerifFont {
    static let name = "NotoSerifSC-SemiBold"

    static func register() {
        guard let url = Bundle.main.url(forResource: name, withExtension: "otf") else { return }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }
}

extension Font {
    /// Serif titles (Noto Serif SC).
    static func serif(_ size: CGFloat) -> Font {
        .custom(SerifFont.name, size: size)
    }
}

struct CardStyle: ViewModifier {
    var padding: CGFloat = 14
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Layout.radius, style: .continuous)
                    .strokeBorder(Palette.hairline, lineWidth: 1)
            )
    }
}

extension View {
    func card(padding: CGFloat = 14) -> some View { modifier(CardStyle(padding: padding)) }

    /// Centers content and caps its width so the layout reads well on iPad and in landscape.
    func readableColumn() -> some View {
        frame(maxWidth: Layout.maxContentWidth)
            .frame(maxWidth: .infinity)
    }
}

/// The single solid dark button allowed per screen.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.interfaceArt) private var art
    let filled: Bool
    init(filled: Bool = true) { self.filled = filled }
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 48)
            .foregroundStyle(filled ? Palette.canvas : art.accent)
            .background(
                Capsule().fill(filled ? art.accent : Palette.surface)
            )
            .overlay(Capsule().strokeBorder(filled ? .clear : Palette.hairline, lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

struct OutlineButtonStyle: ButtonStyle {
    @Environment(\.interfaceArt) var art
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline)
            .frame(maxWidth: .infinity, minHeight: 48)
            .foregroundStyle(art.accent)
            .background(Palette.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.hairline))
            .opacity(configuration.isPressed ? 0.9 : 1)
    }
}

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.22), value: configuration.isPressed)
    }
}

struct Pill: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Palette.canvas.opacity(0.92), in: Capsule())
    }
}

struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.serif(20))
            .foregroundStyle(Palette.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Presentation only. Never an input to taste learning, outfit selection or image prompts.
nonisolated enum InterfaceArt: String, CaseIterable, Sendable {
    case oils = "油画", print = "浮世绘", botanical = "植物手绘"
    case bauhaus = "包豪斯", french = "法式", instant = "拍立得"

    @MainActor var accent: Color {
        switch self {
        case .oils: Color(hex: 0x78412B)
        case .print: Color(hex: 0x204866)
        case .botanical: Color(hex: 0x2F4A3F)
        case .bauhaus: Color(hex: 0x96342B)
        case .french: Color(hex: 0x743956)
        case .instant: Color(hex: 0x464857)
        }
    }

    var mark: String {
        switch self {
        case .oils: "paintbrush"
        case .print: "water.waves"
        case .botanical: "leaf"
        case .bauhaus: "square.on.circle"
        case .french: "rosette"
        case .instant: "photo"
        }
    }
}

nonisolated private struct ArtKey: EnvironmentKey {
    static let defaultValue = InterfaceArt.botanical
}

extension EnvironmentValues {
    var interfaceArt: InterfaceArt {
        get { self[ArtKey.self] }
        set { self[ArtKey.self] = newValue }
    }
}
