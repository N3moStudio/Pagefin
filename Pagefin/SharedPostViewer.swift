import SwiftUI

/// Part of the existing protected window. Keep one live conversation and
/// at most one post. The return action never asks the website to go back.
struct SharedPostViewer: View {
    let profile: UUID
    let gate: PrivateWebGate
    let visit: UUID
    let connection: WebConnection
    let done: () -> Void

    @Environment(\.look) private var look
    @State private var isSlow = false

    var body: some View {
        VStack(spacing: 0) {
            controls
            if connection.origin.hasSuffix(".facebook.com") {
                Label(connection.origin, systemImage: "lock.fill")
                    .font(.footnote).padding(6)
            }
            if let notice = connection.notice {
                HStack {
                    Text(notice).font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
                    Button("Retry") { connection.loadStart() }.buttonStyle(.bordered)
                }
                .padding(.horizontal).padding(.bottom, 8)
            }
            AccountWebView(profile: profile, gate: gate, visit: visit, connection: connection)
                .overlay {
                    if connection.loading {
                        loading
                    }
                }
        }
        .background(look.background.ignoresSafeArea())
        .accessibilityAction(.escape) { done() }
        .task(id: connection.loading) {
            isSlow = false
            guard connection.loading else { return }
            do { try await Task.sleep(for: .seconds(6)) } catch { return }
            if !Task.isCancelled && connection.loading { isSlow = true }
        }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            Button(action: done) {
                Label("Back to chat", systemImage: "chevron.left")
                    .font(.subheadline.weight(.semibold)).lineLimit(1)
                    .frame(minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityIdentifier("returnToChat")
            Spacer(minLength: 0)
            Menu {
                Picker(
                    "Playback speed",
                    selection: Binding(
                        get: { connection.speed }, set: { connection.changeSpeed($0) }
                    )
                ) {
                    ForEach(SharedPostSpeed.allCases, id: \.self) { speed in
                        Text(speed.label).tag(speed)
                    }
                }
            } label: {
                Text(connection.speed.label).font(.subheadline.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(look.accent.opacity(0.12), in: Capsule())
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("Playback speed")
            .accessibilityValue(connection.speed.label)
            .accessibilityIdentifier("privatePostSpeed")
            .disabled(connection.loading)
            Button {
                connection.loadStart()
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Reopen original post")
            .accessibilityIdentifier("privatePostOriginal")
            .disabled(connection.loading)
        }
        .padding(.leading, 14).padding(.trailing, 6)
        .padding(.vertical, 3)
        .background(look.paper)
        .overlay(alignment: .bottom) { Divider() }
    }

    private var loading: some View {
        VStack(spacing: 14) {
            ProgressView().accessibilityLabel("Loading shared post")
            if isSlow {
                Text("Still loading. Your chat is open underneath.").font(.subheadline)
                Button("Try again") { connection.loadStart() }.buttonStyle(.bordered)
            }
        }
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(look.background)
    }
}
