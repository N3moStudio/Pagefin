import SwiftUI

struct PrivateWebToolbar: View {
    let account: String
    let paused: Bool
    let canGoBack: Bool
    let canGoForward: Bool
    let inboxOnly: Bool
    let back: () -> Void
    let forward: () -> Void
    let reload: () -> Void
    let accounts: () -> Void
    let settings: () -> Void
    let home: () -> Void
    let close: () -> Void

    @AppStorage("webMenuX") private var x = 1.0
    @AppStorage("webMenuY") private var y = 0.89
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var translation = CGSize.zero
    @State private var expanded = false

    var body: some View {
        GeometryReader { proxy in
            let layout = PrivateToolbarLayout(viewport: proxy.size)
            let fraction = CGPoint(x: x, y: y)
            let point = layout.center(fraction, offset: translation)
            if expanded {
                HStack(spacing: 0) {
                    tool("Back", "chevron.left", enabled: canGoBack, action: back)
                    tool("Forward", "chevron.right", enabled: canGoForward, action: forward)
                    tool("Reload", "arrow.clockwise", action: reload)
                    separator
                    tool("Instagram accounts", "person.crop.circle", action: accounts)
                        .accessibilityIdentifier("privateProfiles")
                    separator
                    tool("Private web settings", "slider.horizontal.3", action: settings)
                        .accessibilityIdentifier("privateSettings")
                    tool(inboxOnly ? "Inbox" : "Home", inboxOnly ? "paperplane.fill" : "house.fill", action: home)
                        .accessibilityIdentifier("privateHome")
                }
                .padding(.horizontal, 5)
                .frame(width: layout.barWidth, height: 50)
                .background(Color(white: 0.15).opacity(0.97), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.12)))
                .shadow(color: .black.opacity(0.20), radius: 8, y: 3)
                .position(layout.bar(at: point))
                .transition(.opacity)
            }
            Image(systemName: expanded ? "xmark" : paused ? "lock.open.fill" : "ellipsis")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 46, height: 46)
                .background(Color(white: 0.15).opacity(0.97), in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.16)))
                .shadow(color: .black.opacity(0.22), radius: 5, y: 2)
                .contentShape(Circle())
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .global)
                        .updating($translation) { drag, offset, _ in offset = drag.translation }
                        .onEnded { drag in
                            if hypot(drag.translation.width, drag.translation.height) < 6 {
                                toggle()
                            } else {
                                let moved = layout.moved(fraction, by: drag.translation)
                                x = moved.x
                                y = moved.y
                            }
                        }
                )
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("privateAccounts")
                .accessibilityLabel(account)
                .accessibilityValue(expanded ? "Expanded" : paused ? "PIN paused" : "Collapsed")
                .accessibilityHint("Tap to toggle the private web menu. Drag to move it.")
                .accessibilityAction { toggle() }
                .accessibilityAction(named: "Move to opposite edge") { x = x > 0.5 ? 0 : 1 }
                .accessibilityAction(named: "Reset position") {
                    x = 1
                    y = 0.89
                }
                .accessibilityAction(named: "Close private web") { close() }
                .position(point)
        }
    }

    private func toggle() {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { expanded.toggle() }
    }

    private var separator: some View {
        Rectangle().fill(.white.opacity(0.24)).frame(width: 1, height: 28).accessibilityHidden(true)
    }

    private func tool(_ label: String, _ symbol: String, enabled: Bool = true, action: @escaping () -> Void)
        -> some View
    {
        Button {
            expanded = false
            action()
        } label: {
            Image(systemName: symbol).font(.system(size: 20, weight: .medium))
                .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .foregroundStyle(.white.opacity(enabled ? 1 : 0.32))
        .buttonStyle(.plain).disabled(!enabled).accessibilityLabel(label)
    }
}
