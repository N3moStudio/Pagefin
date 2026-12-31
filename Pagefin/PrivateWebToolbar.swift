import SwiftUI

struct PrivateWebToolbar: View {
    let account: String
    let paused: Bool
    let shortcut: PrivateWebShortcut
    let performShortcut: () -> Void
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
    @State private var press: PrivateMenuPress?
    @State private var primed = false
    @GestureState private var touching = false

    private var symbol: String {
        if expanded { return "xmark" }
        if primed { return shortcut.icon }
        return paused ? "lock.open.fill" : "ellipsis"
    }

    private var holdStart: Date? {
        guard !expanded, let press, !press.moved else { return nil }
        return press.start
    }

    var body: some View {
        GeometryReader { proxy in
            let layout = PrivateToolbarLayout(viewport: proxy.size)
            let fraction = CGPoint(x: x, y: y)
            let point = layout.center(fraction, offset: translation)
            if expanded {
                controls(width: layout.barWidth)
                    .position(layout.bar(at: point))
                    .transition(.opacity)
            }
            menuButton(layout, fraction: fraction).position(point)
        }
    }

    private func controls(width: CGFloat) -> some View {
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
        .frame(width: width, height: 50)
        .background(Color(white: 0.15).opacity(0.97), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.12)))
        .shadow(color: .black.opacity(0.20), radius: 8, y: 3)
    }

    private var menuIcon: some View {
        Image(systemName: symbol)
            .font(.system(size: 19, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 46, height: 46)
            .background(primed ? Color.indigo : Color(white: 0.15).opacity(0.97), in: Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.16)))
            .shadow(color: .black.opacity(0.22), radius: 5, y: 2)
            .contentShape(Circle())
    }

    private func interactiveIcon(_ layout: PrivateToolbarLayout, fraction: CGPoint) -> some View {
        menuIcon
            .gesture(buttonGesture(layout, fraction: fraction))
            .task(id: holdStart) {
                primed = false
                guard let holdStart else { return }
                do { try await Task.sleep(for: .seconds(PrivateMenuPress.delay)) } catch { return }
                if !Task.isCancelled && self.holdStart == holdStart { primed = true }
            }
            .onChange(of: touching) { _, down in
                if !down {
                    press = nil
                    primed = false
                }
            }
            .sensoryFeedback(.selection, trigger: primed) { _, value in value }
    }

    private func menuButton(_ layout: PrivateToolbarLayout, fraction: CGPoint) -> some View {
        interactiveIcon(layout, fraction: fraction)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("privateAccounts")
            .accessibilityLabel(account)
            .accessibilityValue(Text(expanded ? "Expanded" : paused ? "PIN paused" : "Collapsed"))
            .accessibilityHint(
                "Tap to toggle the menu. Drag to move it. Hold and release for \(shortcut.rawValue)."
            )
            .accessibilityAction { toggle() }
            .accessibilityAction(named: Text(shortcut.rawValue)) { performShortcut() }
            .accessibilityAction(named: "Move to opposite edge") { x = x > 0.5 ? 0 : 1 }
            .accessibilityAction(named: "Reset position") {
                x = 1
                y = 0.89
            }
            .accessibilityAction(named: "Return to Library") { close() }
    }

    private func buttonGesture(_ layout: PrivateToolbarLayout, fraction: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($translation) { drag, offset, _ in offset = drag.translation }
            .updating($touching) { _, down, _ in down = true }
            .onChanged { drag in
                if press == nil { press = PrivateMenuPress(start: drag.time) }
                press?.track(drag.translation)
            }
            .onEnded { drag in
                var finished = press ?? PrivateMenuPress(start: drag.time)
                finished.track(drag.translation)
                press = nil
                primed = false
                switch finished.result(at: drag.time) {
                case .drag:
                    let moved = layout.moved(fraction, by: drag.translation)
                    x = moved.x
                    y = moved.y
                case .tap: toggle()
                case .hold:
                    if expanded { toggle() } else { performShortcut() }
                }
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
