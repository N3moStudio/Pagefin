import SwiftUI

/// An app-specific PIN. Never present it as device authentication.
struct PrivatePINPad: View {
    let prompt: String
    let hint: String?
    let error: String?
    let count: Int
    let expected: Int?
    let next: (() -> Void)?
    let busy: Bool
    let showKeys: Bool
    let onKey: (Int) -> Void
    let delete: () -> Void
    let cancel: () -> Void
    var useFaceID: (() -> Void)? = nil
    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let letters = ["", "", "ABC", "DEF", "GHI", "JKL", "MNO", "PQRS", "TUV", "WXYZ"]

    var body: some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            let diameter = max(56, min(86, proxy.size.width * 0.20, (height - 218) / 4.69))
            let columnGap = (diameter * 0.27).rounded()
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 16)
                    header
                        .padding(.top, height > 670 ? 18 : 0)
                    if showKeys {
                        numberGrid(diameter, gap: columnGap)
                            .disabled(busy)
                    }
                    Spacer(minLength: 16)
                    HStack {
                        if let next {
                            Button("Next", action: next)
                                .frame(minWidth: diameter, minHeight: 48)
                                .disabled(count == 0 || busy)
                                .accessibilityIdentifier("privateNext")
                        } else if let useFaceID, !busy {
                            Button(action: useFaceID) {
                                Label("Face ID", systemImage: "faceid")
                                    .frame(minWidth: diameter, minHeight: 48)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityLabel("Try Face ID")
                            .accessibilityIdentifier("privateUseFaceID")
                        }
                        Spacer()
                        Button {
                            if count == 0 || busy { cancel() } else { delete() }
                        } label: {
                            Text(count == 0 || busy ? "Cancel" : "Delete")
                                .frame(minWidth: diameter, minHeight: 48)
                                .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("privateEdit")
                    }
                    .font(.system(size: 16))
                    .frame(width: 3 * diameter + 2 * columnGap)
                    .padding(.bottom, height > 670 ? 18 : 8)
                }
                .frame(maxWidth: .infinity, minHeight: height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .background {
            ZStack {
                Color(red: 0.045, green: 0.075, blue: 0.135)
                if !look.solid {
                    // Folded planes give the glass edges detail without using a photo or scan.
                    LinearGradient(
                        colors: [look.accent, look.secondary, .black],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                    .clipShape(Fold(near: 0.72, far: 0.28))
                    LinearGradient(
                        colors: [.black, look.secondary, look.accent],
                        startPoint: .leading, endPoint: .bottomTrailing
                    )
                    .clipShape(Fold(near: 0.40, far: 0.80))
                    RadialGradient(
                        colors: [look.secondary.opacity(0.68), .clear],
                        center: UnitPoint(x: 0.08, y: 0.38), startRadius: 10, endRadius: 450)
                    RadialGradient(
                        colors: [look.accent.opacity(0.42), .clear],
                        center: UnitPoint(x: 1, y: 0.76), startRadius: 0, endRadius: 355)
                    LinearGradient(
                        colors: [.black.opacity(0.50), .black.opacity(0.44), .black.opacity(0.65)],
                        startPoint: .top, endPoint: .bottom)
                }
            }
            .ignoresSafeArea()
        }
        .environment(\.colorScheme, .dark)
        .sensoryFeedback(.selection, trigger: count)
        .sensoryFeedback(.error, trigger: error) { _, message in message != nil }
    }

    private var header: some View {
        VStack(spacing: 0) {
            Text(prompt).font(.system(size: 20))
                .accessibilityIdentifier("privatePrompt")
            if showKeys {
                HStack(spacing: 13) {
                    let total = expected ?? max(1, count)
                    if total <= 10 {
                        ForEach(0..<total, id: \.self) { index in
                            Circle().fill(index < count ? Color.white : Color.clear)
                                .overlay(Circle().strokeBorder(.white, lineWidth: 1.25))
                                .frame(width: 12, height: 12)
                        }
                    } else {
                        Text(expected == nil ? "\(count) digits" : "\(count) / \(total)")
                            .font(.headline.monospacedDigit())
                    }
                }
                .frame(height: 18)
                .padding(.top, 16)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(expected.map { "\(count) of \($0) digits entered" } ?? "\(count) digits entered")
                .accessibilityIdentifier("privateDots")
            }
            Group {
                if busy {
                    ProgressView().tint(.white)
                } else if let error {
                    Text(error).fontWeight(.medium).accessibilityIdentifier("privateError")
                } else if let hint {
                    Text(hint)
                } else {
                    Color.clear.frame(height: 1)
                }
            }
            .font(.subheadline).multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(minHeight: 84)
        }
        .padding(.horizontal, 22)
    }

    private func numberGrid(_ size: CGFloat, gap: CGFloat) -> some View {
        GlassEffectContainer(spacing: 3) {
            VStack(spacing: (size * 0.23).rounded()) {
                ForEach(0..<3, id: \.self) { row in
                    HStack(spacing: gap) {
                        ForEach(1...3, id: \.self) { column in
                            key(row * 3 + column, size: size)
                        }
                    }
                }
                key(0, size: size)
            }
        }
    }

    private func key(_ number: Int, size: CGFloat) -> some View {
        Button {
            onKey(number)
        } label: {
            VStack(spacing: -2) {
                Text(String(number)).font(.system(size: size * 0.46, weight: .regular)).monospacedDigit()
                if number != 0 {
                    Text(Self.letters[number].isEmpty ? " " : Self.letters[number])
                        .font(.system(size: max(9, size * 0.126), weight: .semibold))
                        .tracking(size * 0.024)
                }
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
            .modifier(PINKeySurface(solid: look.solid, reduceMotion: reduceMotion))
        }
        .accessibilityLabel(String(number))
        .accessibilityIdentifier("privateKey\(number)")
    }
}

private struct PINKeySurface: ViewModifier {
    let solid: Bool
    let reduceMotion: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if solid {
            content.background(Color(red: 0.22, green: 0.26, blue: 0.34), in: Circle())
        } else {
            content.glassEffect(.clear.tint(.white.opacity(0.10)).interactive(!reduceMotion), in: .circle)
        }
    }
}

private struct Fold: Shape {
    let near: CGFloat
    let far: CGFloat

    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: rect.minX, y: rect.height * near))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.height * far))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            p.closeSubpath()
        }
    }
}
