import SwiftUI

struct Palette: Identifiable {
    let name: String
    let colors: [Int]
    var id: String { name }
    func color(_ index: Int, _ scheme: ColorScheme) -> Color {
        let rgb = colors[index + (scheme == .dark ? 7 : 0)]
        return Color(red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
    static let all = [
        Palette(
            name: "Glacier",
            colors: [
                0x255BA4, 0xFFFFFF, 0x3D6594, 0xF2F6FB, 0xFFFFFF, 0x17283B, 0x53667D, 0xB5D9FF, 0x10243D, 0xACCCF0,
                0x111923, 0x1B2633, 0xEFF5FC, 0xA7BACF,
            ]),
        Palette(
            name: "Afterhours",
            colors: [
                0x7142A9, 0xFFFFFF, 0x67528F, 0xF4F1FA, 0xFFFFFF, 0x252037, 0x665879, 0xD1B4FF, 0x271440, 0xBFB0E4,
                0x12101B, 0x211D2F, 0xF4EFFF, 0xB8ACCB,
            ]),
        Palette(
            name: "Porcelain",
            colors: [
                0x323B3F, 0xFFFFFF, 0x526777, 0xF6F5F2, 0xFFFFFF, 0x202221, 0x60635D, 0xDBE4E9, 0x20272A, 0xB7C7D1,
                0x171715, 0x242421, 0xF3F3EB, 0xB9BCB0,
            ]),
        Palette(
            name: "Ion",
            colors: [
                0x516700, 0xFFFFFF, 0x53603B, 0xF4F7EC, 0xFFFFFF, 0x202719, 0x58634C, 0xD7FF4F, 0x182000, 0xBECD98,
                0x10170D, 0x20291C, 0xF4F8E9, 0xB8C4A6,
            ]),
        Palette(
            name: "Ember",
            colors: [
                0xA74416, 0xFFFFFF, 0x79523E, 0xFCF4EE, 0xFFFFFF, 0x302019, 0x735A4D, 0xFF9C68, 0x321B0E, 0xDDB49D,
                0x21150F, 0x33231B, 0xFFF2E9, 0xD1B8AA,
            ]),
        Palette(
            name: "Bloom",
            colors: [
                0x902755, 0xFFF9FB, 0x75475E, 0xF6EEEB, 0xFFFAF7, 0x30212B, 0x6C5261, 0xECA8CC, 0x35152A, 0xD7AFC4,
                0x21191E, 0x31252C, 0xFFF2F8, 0xCDB1BF,
            ]),
        Palette(
            name: "Blueprint",
            colors: [
                0x2151C7, 0xFFFFFF, 0x415C8C, 0xEDF2FF, 0xFFFFFF, 0x132747, 0x526582, 0xA8C4FF, 0x10275C, 0xB2C4E6,
                0x111B30, 0x202F4A, 0xF0F5FF, 0xB6C5DF,
            ]),
        Palette(
            name: "Titanium",
            colors: [
                0x475465, 0xFFFFFF, 0x536174, 0xF1F3F6, 0xFFFFFF, 0x222830, 0x5D6877, 0xD4DCE8, 0x202731, 0xBBC8DA,
                0x15171B, 0x242830, 0xF2F5FA, 0xB6C0CE,
            ]),
        Palette(
            name: "Sand",
            colors: [
                0x804A29, 0xFFFFFF, 0x775334, 0xF3EDE1, 0xFFFCF6, 0x362B22, 0x705E4C, 0xEBC3A0, 0x382110, 0xD6C1A7,
                0x1D1914, 0x302820, 0xFCF4E6, 0xCBBBA7,
            ]),
    ]
}

struct Look: Equatable {
    var name = "Porcelain"
    var scheme = ColorScheme.light
    var solid = false
    var step = 0
    var palette: Palette { Palette.all.first { $0.name == name } ?? Palette.all[2] }
    var accent: Color { palette.color(0, scheme) }
    var onAccent: Color { palette.color(1, scheme) }
    var secondary: Color { palette.color(2, scheme) }
    var background: Color { palette.color(3, scheme) }
    var paper: Color { palette.color(4, scheme) }
    var ink: Color { palette.color(5, scheme) }
    var muted: Color { palette.color(6, scheme) }
    var spacing: CGFloat { CGFloat(8 + step * 2) }

    static let labels = ["Ultra compact", "Extra compact", "Compact", "Small", "Medium", "Large", "Largest"]
    var label: String { Self.labels[step] }
}

extension EnvironmentValues {
    @Entry var look = Look()
}

// Keep system accessibility sizes intact. Pagefin adjusts ordinary text and spacing together.
struct InterfaceSize: ViewModifier {
    @Environment(\.dynamicTypeSize) private var systemSize
    let step: Int
    private var size: DynamicTypeSize {
        let sizes: [DynamicTypeSize] = [.xSmall, .small, .medium, .large, .xLarge, .xxLarge, .xxxLarge]
        guard let base = sizes.firstIndex(of: systemSize) else { return systemSize }
        return sizes[min(sizes.count - 1, max(0, base + step - 3))]
    }
    func body(content: Content) -> some View {
        content.dynamicTypeSize(size).environment(\.defaultMinListRowHeight, 44 + CGFloat(step * 2))
    }
}

struct ControlSurface: ViewModifier {
    @Environment(\.look) private var look
    var interactive = false
    @ViewBuilder func body(content: Content) -> some View {
        if look.solid {
            content.background(look.paper, in: .capsule)
        } else if interactive {
            content.glassEffect(.regular.interactive(), in: .capsule)
        } else {
            content.glassEffect(.regular, in: .capsule)
        }
    }
}
