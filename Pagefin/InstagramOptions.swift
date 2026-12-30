import SwiftUI

struct InstagramOptions: View {
    @Environment(\.look) private var look
    @State private var draft: InstagramFocus
    @State private var preset: InstagramFocus.Preset
    @State private var custom: Set<InstagramFocus.Feature>
    let account: String
    let cancel: () -> Void
    let save: (InstagramFocus) -> Void

    init(
        current: InstagramFocus, account: String, cancel: @escaping () -> Void, save: @escaping (InstagramFocus) -> Void
    ) {
        _draft = State(initialValue: current)
        _preset = State(initialValue: InstagramFocus.Preset.allCases.first { $0.hidden == current.hidden } ?? .custom)
        _custom = State(initialValue: current.hidden)
        self.account = account
        self.cancel = cancel
        self.save = save
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(isOn: $draft.messagesOnly) {
                        Label("DMs Only", systemImage: "paperplane")
                    }.accessibilityIdentifier("messagesOnly")
                    if !draft.messagesOnly && !draft.hidden.contains(.home) {
                        Picker("Open to", selection: $draft.startInInbox) {
                            Text("Home").tag(false)
                            Text("Inbox").tag(true)
                        }
                    }
                    Toggle(isOn: $draft.grayscale) {
                        Label("Grayscale", systemImage: "circle.lefthalf.filled")
                    }.accessibilityIdentifier("privateGrayscale")
                } header: {
                    Text(account)
                } footer: {
                    if draft.messagesOnly {
                        Text("Open the inbox directly. Turn this off to restore your previous choices.")
                    } else if draft.hidden.contains(.home) {
                        Text("With Home hidden, you’ll start in your inbox.")
                    }
                }

                Section {
                    Picker(
                        "Preset",
                        selection: Binding(
                            get: { preset },
                            set: { value in
                                draft.hidden = value.hidden ?? custom
                                preset = value
                            })
                    ) {
                        ForEach(InstagramFocus.Preset.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented).disabled(draft.messagesOnly)
                    ForEach(InstagramFocus.Feature.allCases, id: \.self) { item in
                        Toggle(
                            item.rawValue,
                            isOn: Binding(
                                get: {
                                    draft.effective.contains(item)
                                },
                                set: { hide in
                                    if hide { draft.hidden.insert(item) } else { draft.hidden.remove(item) }
                                    custom = draft.hidden
                                    preset = .custom
                                })
                        )
                        .disabled(draft.messagesOnly && item != .counts)
                    }
                } header: {
                    Text("Hide on Instagram")
                } footer: {
                    Text(
                        "Filters update this page in place. If you hide the page you’re on, Pagefin opens your start page. Some items may still appear as Instagram changes."
                    )
                }
                Section {
                    Toggle("Keep chat open", isOn: $draft.usesViewer)
                        .accessibilityIdentifier("keepPrivateChat")
                        .disabled(draft.messagesOnly)
                } header: {
                    Text("Shared posts")
                } footer: {
                    Text(
                        draft.messagesOnly
                            ? "DMs Only keeps links to posts and Reels closed."
                            : "Open shared posts above your conversation so you can return without reloading it. Your filters still apply."
                    )
                }
            }
            .scrollContentBackground(.hidden).background(look.background)
            .navigationTitle("Instagram view").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: cancel) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { save(draft) }.accessibilityIdentifier("saveInstagramView")
                }
            }
        }
    }
}
