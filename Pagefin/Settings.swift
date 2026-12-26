import SwiftUI

struct SettingsView: View {
    @Environment(\.look) private var look
    @AppStorage("mode") private var mode = 0
    @AppStorage("detectGaps") private var detectGaps = true
    @AppStorage("steadyCapture") private var auto = true
    @AppStorage("systemScanner") private var systemScanner = false
    @AppStorage("suggestName") private var suggestName = true

    private enum CameraMode: String, CaseIterable {
        case automatic = "Auto capture"
        case manual = "Manual"
        case apple = "Apple scanner"
    }

    private var cameraMode: Binding<CameraMode> {
        Binding(
            get: { systemScanner ? .apple : auto ? .automatic : .manual },
            set: { mode in
                systemScanner = mode == .apple
                if !systemScanner { auto = mode == .automatic }
            })
    }

    var body: some View {
        List {
            Section {
                NavigationLink {
                    Appearance()
                } label: {
                    HStack(spacing: 18) {
                        ZStack {
                            ForEach([15.0, 7.0], id: \.self) { degrees in
                                RoundedRectangle(cornerRadius: 13)
                                    .fill(look.accent.opacity(degrees > 10 ? 0.35 : 0.7))
                                    .rotationEffect(.degrees(-degrees)).offset(x: -degrees * 0.65)
                            }
                            Image("Crease").resizable().clipShape(.rect(cornerRadius: 13))
                        }
                        .frame(width: 54, height: 54).padding(.leading, 10).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Appearance").font(.headline).foregroundStyle(look.ink)
                            Text("\(look.name) · Crease").font(.subheadline).foregroundStyle(look.muted)
                        }
                    }.padding(.vertical, 8)
                }.accessibilityIdentifier("appearance")
            }.listRowBackground(look.paper)
            Section("Display") {
                Picker(selection: $mode) {
                    Text("System").tag(0)
                    Text("Light").tag(1)
                    Text("Dark").tag(2)
                } label: {
                    Label("Display mode", systemImage: "circle.lefthalf.filled")
                }
                NavigationLink {
                    Appearance()
                } label: {
                    LabeledContent("Interface size", value: look.label)
                }
            }.listRowBackground(look.paper)
            Section("Documents") {
                Toggle("Suggest file names", isOn: $suggestName)
                Toggle("Check page order and duplicates", isOn: $detectGaps)
                Picker("Camera", selection: cameraMode) {
                    ForEach(CameraMode.allCases, id: \.self) { mode in Text(mode.rawValue).tag(mode) }
                }
            }.listRowBackground(look.paper)
            Section {
                NavigationLink {
                    About()
                } label: {
                    LabeledContent {
                        Text(About.version).font(.subheadline)
                    } label: {
                        Label("About Pagefin", systemImage: "info.circle")
                    }
                }.accessibilityIdentifier("about")
            }.listRowBackground(look.paper)
        }
        .scrollContentBackground(.hidden).background(look.background)
        .navigationTitle("Settings")
    }
}

struct Appearance: View {
    @AppStorage("step") private var step = 0
    @AppStorage("mode") private var mode = 0
    @AppStorage("solid") private var solid = false
    @AppStorage("theme") private var theme = "Porcelain"
    @Environment(\.look) private var look
    @State private var choosing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Button {
                    choosing = true
                } label: {
                    VStack(spacing: 0) {
                        ZStack {
                            LinearGradient(
                                colors: [look.secondary, look.accent], startPoint: .topLeading,
                                endPoint: .bottomTrailing)
                            ForEach([-1, 1], id: \.self) { i in
                                VStack(alignment: .leading, spacing: 9) {
                                    Text("Studio agreement").font(.headline)
                                    ForEach(0..<5) { _ in Capsule().fill(look.muted.opacity(0.24)).frame(height: 5) }
                                }
                                .padding(15).frame(width: 182, height: 160)
                                .background(look.paper, in: .rect(cornerRadius: 12))
                                .rotationEffect(.degrees(Double(i) * 16)).offset(x: CGFloat(i) * 54, y: 32)
                            }
                            Label("Theme · \(look.name)", systemImage: "paintpalette").font(.subheadline.bold())
                                .padding(.horizontal, 16).padding(.vertical, 12)
                                .modifier(ControlSurface(interactive: true))
                        }.frame(height: 136).clipped()
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Studio agreement").bold()
                                Text("Searchable PDF · 2 pages").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "doc.text")
                        }.padding()
                    }.background(look.paper).clipShape(.rect(cornerRadius: 20))
                }.buttonStyle(.plain).accessibilityLabel("Choose theme")
                LabeledContent("App icon") {
                    Text("Crease")
                    Image("Crease").resizable().frame(width: 34, height: 34).clipShape(.rect(cornerRadius: 8))
                }.padding().background(look.paper, in: .rect(cornerRadius: 16))
                Text("Surfaces").font(.subheadline).foregroundStyle(.secondary)
                Picker("Surfaces", selection: $solid) {
                    Text("Liquid Glass").tag(false)
                    Text("Solid").tag(true)
                }.pickerStyle(.segmented)
                Text("Display").font(.subheadline).foregroundStyle(.secondary)
                Picker("Display", selection: $mode) {
                    Text("System").tag(0)
                    Text("Light").tag(1)
                    Text("Dark").tag(2)
                }.pickerStyle(.segmented)
            }.padding()
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 6) {
                HStack {
                    Text("Interface size").bold()
                    Spacer()
                    Text(look.label).foregroundStyle(.secondary)
                    if look.step != 0 {
                        Button {
                            step = 0
                        } label: {
                            Image(systemName: "arrow.counterclockwise").frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Reset to Ultra compact")
                    }
                }.frame(minHeight: 44)
                HStack {
                    Button("A") { step = look.step - 1 }.font(.caption).frame(width: 44, height: 44)
                        .disabled(look.step == 0).accessibilityLabel("Decrease interface size")
                    Slider(
                        value: Binding(get: { Double(look.step) }, set: { step = Int($0.rounded()) }), in: 0...6,
                        step: 1
                    )
                    .accessibilityLabel("Interface size").accessibilityValue(look.label)
                    Button("A") { step = look.step + 1 }.font(.title2).frame(width: 44, height: 44)
                        .disabled(look.step == 6).accessibilityLabel("Increase interface size")
                }
            }.padding(.horizontal).padding(.vertical, 8).background(look.paper, in: .rect(cornerRadius: 20))
                .padding(.horizontal).padding(.vertical, 10).background(look.background)
        }
        .background(look.background)
        .navigationTitle("Appearance").navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $choosing) {
            NavigationStack {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 145))], spacing: 12) {
                        ForEach(Palette.all) { palette in
                            Button {
                                theme = palette.name
                                choosing = false
                            } label: {
                                VStack(alignment: .leading, spacing: 18) {
                                    HStack {
                                        ForEach([0, 2], id: \.self) { i in
                                            Circle().fill(palette.color(i, look.scheme)).frame(width: 22, height: 22)
                                        }
                                        Spacer()
                                        if palette.name == theme { Image(systemName: "checkmark") }
                                    }
                                    Text(palette.name).bold()
                                }
                                .foregroundStyle(palette.color(5, look.scheme))
                                .padding().background(palette.color(3, look.scheme), in: .rect(cornerRadius: 18))
                            }
                        }
                    }.padding()
                }.navigationTitle("Theme")
                    .toolbar { Button("Done") { choosing = false } }
            }.presentationDetents([.medium, .large])
        }
    }
}

struct About: View {
    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var copied = false
    static var version: String {
        let info = Bundle.main.infoDictionary
        return
            "\(info?["CFBundleShortVersionString"] as? String ?? "–") (\(info?["CFBundleVersion"] as? String ?? "–"))"
    }

    private var rows: [(String, String)] {
        #if targetEnvironment(simulator)
        let device = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? "Simulator"
        #else
        let device = UIDevice.current.model
        #endif
        #if DEBUG
        let channel = "Debug"
        #else
        let channel = "Release"
        #endif
        return [
            ("Version", Self.version), ("Build", channel), ("Device", device),
            ("iOS", UIDevice.current.systemVersion),
            ("Theme", look.name + (look.scheme == .dark ? " · Dark" : " · Light")),
            ("Surface", look.solid ? "Solid" : "Liquid Glass"), ("Interface size", look.label),
            ("Reduce motion", reduceMotion ? "On" : "Off"),
        ]
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Image("Crease").resizable().frame(width: 74, height: 74).clipShape(.rect(cornerRadius: 17))
                Text("Pagefin").font(.title2.bold())
                Text("by N3moStudio").foregroundStyle(.secondary)
                VStack {
                    ForEach(rows.indices, id: \.self) { i in
                        LabeledContent(rows[i].0, value: rows[i].1).padding(.vertical, 4)
                        if i < rows.count - 1 { Divider() }
                    }
                }.padding().background(look.paper, in: .rect(cornerRadius: 18))
                Text("Only these details are copied. Scans, file names and recognized text stay private.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.vertical, 6)
                Button {
                    let report = (["Pagefin"] + rows.map { $0.0 + " — " + $0.1 }).joined(separator: "\n")
                    UIPasteboard.general.setItems([["public.utf8-plain-text": report]], options: [.localOnly: true])
                    copied = true
                } label: {
                    Label(
                        copied ? "Diagnostics copied" : "Copy diagnostics",
                        systemImage: copied ? "checkmark" : "doc.on.doc"
                    )
                    .frame(maxWidth: .infinity)
                }.buttonStyle(.glassProminent).controlSize(.large)
            }.padding()
        }.background(look.background).navigationTitle("About Pagefin").navigationBarTitleDisplayMode(.inline)
    }
}
