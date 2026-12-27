import SwiftUI

struct DiagnosticsView: View {
    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("diagnosticsEnabled") private var logging = false
    @AppStorage("scannerEngine") private var engine = ScannerEngine.apple
    @AppStorage("scannerTesting") private var testing = false
    @State private var snapshot = Trace.Snapshot()
    @State private var confirmClear = false
    @State private var copied = false

    private var report: String {
        let device = UIDevice.current
        let config = [
            "Pagefin \(About.version) · \(device.model) · iOS \(device.systemVersion)",
            "\(look.palette.name) · \(look.scheme == .dark ? "Dark" : "Light") · \(look.solid ? "Solid" : "Liquid Glass") · \(look.label)",
            "Reduce motion \(reduceMotion ? "on" : "off") · \(engine.title)",
            "Events in UTC, durations in milliseconds",
        ].joined(separator: "\n")
        return config + "\n\n" + snapshot.text
    }

    private var recent: [String] {
        snapshot.text.split(separator: "\n").suffix(60).reversed().map { line in
            String(line.dropFirst(11)).replacingOccurrences(of: "Z ", with: "  ")
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle(isOn: $logging) {
                        Label("Detailed logging", systemImage: "waveform.path.ecg").font(.headline)
                    }.foregroundStyle(look.ink).accessibilityIdentifier("logging")
                    Text(
                        "Record scanner sessions, imports, text recognition, processing times, saves and exports on this iPhone. Images, file names and recognized text stay out of the log."
                    )
                    Text(
                        "Up to 512 KB is kept locally. Turning logging off stops recording. Clear the log to erase it.")
                }.font(.subheadline).foregroundStyle(look.muted).padding().background(
                    look.paper, in: .rect(cornerRadius: 18))
                if logging {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle(isOn: $testing) {
                            Label("Camera measurements", systemImage: "viewfinder").font(.headline)
                        }.foregroundStyle(look.ink).accessibilityIdentifier("cameraMeasurements")
                        Text(
                            "Pagefin Experimental only. Include edge scores, corner positions, motion, lighting, missed outlines, capture times, frame rate and memory use. The scores are estimates."
                        )
                    }.font(.subheadline).foregroundStyle(look.muted).padding()
                        .background(look.paper, in: .rect(cornerRadius: 18))
                }
                if snapshot.failed {
                    Label(
                        "Some events could not be saved or read. Check available storage and try again.",
                        systemImage: "exclamationmark.triangle")
                }
                if !snapshot.text.isEmpty {
                    HStack(spacing: 12) {
                        Button {
                            UIPasteboard.general.setItems(
                                [["public.utf8-plain-text": report]], options: [.localOnly: true])
                            copied = true
                        } label: {
                            Label(
                                copied ? "Diagnostics copied" : "Copy diagnostics",
                                systemImage: copied ? "checkmark" : "doc.on.doc"
                            )
                            .frame(maxWidth: .infinity).foregroundStyle(look.onAccent)
                        }.buttonStyle(.glassProminent)
                        ShareLink(item: report) { Image(systemName: "square.and.arrow.up") }
                            .buttonStyle(.glass).accessibilityLabel("Share diagnostics")
                    }.controlSize(.large)
                }
                HStack {
                    Text("Recent events").font(.headline)
                    Spacer()
                    Button("Refresh", systemImage: "arrow.clockwise") { reload() }.labelStyle(.iconOnly).frame(
                        minWidth: 44, minHeight: 44)
                    if !snapshot.text.isEmpty || snapshot.failed {
                        Button("Clear log", role: .destructive) { confirmClear = true }
                    }
                }
                if snapshot.text.isEmpty {
                    Text("Turn on logging, reproduce the issue, then return here to share a report.").foregroundStyle(
                        look.muted)
                } else {
                    Text(recent.joined(separator: "\n\n")).font(.system(.caption, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading).padding(14)
                        .background(look.paper, in: .rect(cornerRadius: 16)).textSelection(.enabled)
                }
            }.padding()
        }.background(look.background)
            .navigationTitle("Diagnostics").navigationBarTitleDisplayMode(.inline)
            .onAppear { reload() }
            .onChange(of: logging) { _, enabled in
                if !enabled { testing = false }
                Trace.shared.setEnabled(enabled)
                reload()
            }
            .confirmationDialog("Erase all diagnostic events?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Erase events", role: .destructive) { reload(clear: true) }
                Button("Cancel", role: .cancel) {}
            }
    }
    private func reload(clear: Bool = false) {
        copied = false
        Task { snapshot = await Trace.shared.snapshot(clear: clear) }
    }
}
