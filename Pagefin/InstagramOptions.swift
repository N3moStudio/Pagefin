import SwiftUI

struct InstagramOptions: View {
    @Environment(\.look) private var look
    @State private var draft: InstagramFocus
    @State private var preset: InstagramFocus.Preset
    @State private var custom: Set<InstagramFocus.Feature>
    let account: Int
    let cancel: () -> Void
    let save: (InstagramFocus) -> Void

    init(current: InstagramFocus, account: Int, cancel: @escaping () -> Void, save: @escaping (InstagramFocus) -> Void)
    {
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
                    }
                } header: {
                    Text("Account \(account)")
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
                        "These filters change what you see in Pagefin. Some items may still appear as Instagram changes. Saving changes reopens your start page."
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
