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

/// This schedule changes which credential is offered first. It never skips an unlock.
struct PrivateFaceIDSettings: View {
    let length: Int
    let current: PINPause?
    let available: Bool
    let cancel: () -> Void
    let enable: (PINPause.Request, String) async throws -> Void
    let disable: () async throws -> Void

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

    private func confirmation(_ request: PINPause.Request) -> String {
        switch request {
        case .duration(let total):
            "Try Face ID first for \(Duration.seconds(total * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide)))."
        case .deadline(let date):
            "Try Face ID first until \(date.formatted(date: .abbreviated, time: .shortened))."
        case .manual:
            "Try Face ID first until you switch it off."
        }
    }

    var body: some View {
        Group {
            if let approval {
                PrivatePINPad(
                    prompt: "Confirm Pagefin PIN", hint: confirmation(approval), error: error,
                    count: working ? length : digits.count, expected: length, next: nil,
                    busy: working, showKeys: true,
                    onKey: { enter($0, for: approval) },
                    delete: { if !digits.isEmpty { digits.removeLast() } },
                    cancel: {
                        guard !working else { return }
                        digits = ""
                        error = nil
                        self.approval = nil
                    })
            } else {
                NavigationStack {
                    TimelineView(.everyMinute) { _ in
                        // A new setting may have started after this minute's tick.
                        settings(at: Date())
                    }
                    .navigationTitle("Face ID").navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel", action: cancel).disabled(working)
                        }
                    }
                }
            }
        }
        .onDisappear { digits = "" }
    }

    private func status(active: Bool) -> some View {
        Section {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text(active ? "Face ID first" : "PIN only").font(.headline)
                    if active, let current {
                        switch current {
                        case .manual:
                            Text("Until you switch it off").font(.subheadline).foregroundStyle(look.muted)
                        case .timed(_, let end):
                            Text("Until \(end.formatted(date: .abbreviated, time: .shortened))")
                                .font(.subheadline).foregroundStyle(look.muted)
                        }
                    }
                }
            } icon: {
                Image(systemName: active ? "faceid" : "lock.fill").foregroundStyle(look.accent)
            }
            if active {
                Button("Use PIN only", action: turnOff)
                    .accessibilityIdentifier("disablePrivateFaceID")
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.subheadline).accessibilityIdentifier("privateError")
            }
        } footer: {
            Text("Every visit to Private Web requires authentication. You can always use your Pagefin PIN.")
        }
    }

    private func timing(at now: Date) -> some View {
        Section {
            Picker("Face ID timing", selection: $mode) {
                ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            switch mode {
            case .duration:
                Picker("Hours", selection: $hours) {
                    ForEach(0...72, id: \.self) { Text("\($0)").tag($0) }
                }.pickerStyle(.menu).accessibilityIdentifier("faceIDHours")
                Picker("Minutes", selection: $minutes) {
                    ForEach(0...59, id: \.self) { Text("\($0)").tag($0) }
                }.pickerStyle(.menu).accessibilityIdentifier("faceIDMinutes")
            case .date:
                DatePicker(
                    "PIN only from", selection: $until, in: now...,
                    displayedComponents: [.date, .hourAndMinute]
                )
                .datePickerStyle(.compact)
            case .manual:
                Label("Until I switch Face ID off", systemImage: "infinity")
            }
        } header: {
            Text("Try Face ID first")
        } footer: {
            if request.starting(at: now) == nil {
                Text(mode == .duration ? "Choose at least one minute." : "Choose a future date and time.")
            } else if mode != .manual {
                Text("When this ends, Private Web goes back to PIN only.")
            }
        }
        .onChange(of: request) { error = nil }
    }

    private func settings(at now: Date) -> some View {
        let active = current?.active(at: now) == true
        return Form {
            status(active: active)
            if available {
                timing(at: now)
                Section {
                    Button(active ? "Change Face ID timing" : "Enable Face ID") {
                        guard request.starting(at: Date()) != nil else {
                            error = "Choose a future date and time."
                            return
                        }
                        error = nil
                        approval = request
                    }
                    .disabled(length <= 0 || request.starting(at: now) == nil)
                    .accessibilityIdentifier("enablePrivateFaceID")
                } footer: {
                    Text("Confirm with your current Pagefin PIN to apply this setting.")
                }
            } else {
                Section {
                    Label("Face ID unavailable", systemImage: "faceid")
                } footer: {
                    Text(
                        "Set up Face ID in iPhone Settings and allow Pagefin to use it. Use your Pagefin PIN in the meantime."
                    )
                }
            }
        }
        .disabled(working)
        .scrollContentBackground(.hidden).background(look.background)
    }

    private func enter(_ digit: Int, for request: PINPause.Request) {
        guard !working, digits.count < length else { return }
        error = nil
        digits.append(String(digit))
        guard digits.count == length else { return }
        let pin = digits
        digits = ""
        guard available, request.starting(at: Date()) != nil else {
            approval = nil
            error = available ? "Choose a future date and time." : "Face ID is unavailable."
            return
        }
        working = true
        Task {
            defer { working = false }
            do { try await enable(request, pin) } catch is CancellationError {
                self.error = "Face ID setup canceled. Enter your PIN to try again."
            } catch { self.error = error.localizedDescription }
        }
    }

    private func turnOff() {
        guard !working else { return }
        working = true
        error = nil
        Task {
            defer { working = false }
            do { try await disable() } catch is CancellationError {
                self.error = "The change was canceled. Try again."
            } catch { self.error = error.localizedDescription }
        }
    }
}
