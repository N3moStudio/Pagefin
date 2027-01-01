import SwiftUI

/// Stays in the same protected surface as the keypad and web view.
struct PrivatePINPause: View {
    let length: Int
    let cancel: () -> Void
    let apply: (PINPause) -> Void
    @Environment(\.look) private var look
    @State private var mode = Mode.duration
    @State private var hours = 1
    @State private var minutes = 0
    @State private var until = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
    @State private var approval: PINPause.Request?
    @State private var digits = ""
    @State private var working = false
    @State private var error: String?

    private enum Mode: String, CaseIterable {
        case duration = "Duration"
        case date = "Date & time"
        case manual = "Manual"
    }

    private var request: PINPause.Request {
        switch mode {
        case .duration: .duration(minutes: hours * 60 + minutes)
        case .date: .deadline(Calendar.current.dateInterval(of: .minute, for: until)?.start ?? until)
        case .manual: .manual
        }
    }

    private var summary: String {
        switch request {
        case .duration: "Pause for \(hours) hr \(minutes) min"
        case .deadline(let date): "Pause until \(date.formatted(date: .abbreviated, time: .shortened))"
        case .manual: "Pause until I turn the PIN back on"
        }
    }

    var body: some View {
        if let approval {
            PrivatePINPad(
                prompt: "Confirm Pagefin PIN", hint: summary, error: error,
                count: working ? length : digits.count, expected: length, next: nil,
                busy: working, showKeys: true,
                onKey: { enter($0, for: approval) },
                delete: { if !digits.isEmpty { digits.removeLast() } },
                cancel: {
                    if !working {
                        self.approval = nil
                        error = nil
                    }
                })
        } else {
            NavigationStack {
                Form {
                    Section {
                        Picker("Pause length", selection: $mode) {
                            ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }.pickerStyle(.segmented)
                        switch mode {
                        case .duration:
                            HStack {
                                Picker("Hours", selection: $hours) {
                                    ForEach(0...72, id: \.self) { Text("\($0) hr").tag($0) }
                                }.accessibilityIdentifier("pauseHours")
                                Picker("Minutes", selection: $minutes) {
                                    ForEach(0...59, id: \.self) { Text("\($0) min").tag($0) }
                                }.accessibilityIdentifier("pauseMinutes")
                            }.pickerStyle(.wheel)
                        case .date:
                            DatePicker(
                                "Require PIN again", selection: $until, in: Date()...,
                                displayedComponents: [.date, .hourAndMinute]
                            )
                            .datePickerStyle(.graphical)
                        case .manual:
                            Label("Until I turn it back on", systemImage: "lock.open")
                        }
                    } footer: {
                        Text(
                            "Anyone with your unlocked iPhone can open all Private Web accounts during this pause. Leaving Pagefin still returns to Library."
                        )
                    }
                    Section {
                        Button(summary) { approval = request }
                            .disabled(request.starting(at: Date()) == nil)
                            .accessibilityIdentifier("confirmPause")
                    } footer: {
                        Text(
                            "Confirm with your current PIN. To end a pause early, open the lock menu and choose Turn PIN On."
                        )
                    }
                }
                .scrollContentBackground(.hidden).background(look.background)
                .navigationTitle("Pause PIN").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: cancel) } }
            }
        }
    }

    private func enter(_ digit: Int, for request: PINPause.Request) {
        guard !working, digits.count < length else { return }
        error = nil
        digits.append(String(digit))
        guard digits.count == length else { return }
        let pin = digits
        digits = ""
        working = true
        Task {
            defer { working = false }
            do {
                let pause = try await PrivateWebVault.shared.beginPause(request, pin: pin)
                apply(pause)
            } catch { self.error = error.localizedDescription }
        }
    }
}
