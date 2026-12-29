import SwiftUI

private enum SettingsSpacing: String, CaseIterable {
    case compact = "Compact"
    case balanced = "Balanced"
    case roomy = "Roomy"

    var extra: CGFloat {
        switch self {
        case .compact: 0
        case .balanced: 4
        case .roomy: 8
        }
    }
}

struct SettingsView<ScanButton: View>: View {
    @ViewBuilder var scanButton: ScanButton
    @AppStorage("settingsSpacing") private var spacing = SettingsSpacing.compact
    @Environment(\.look) private var look
    @AppStorage("scannerEngine") private var engine = ScannerEngine.apple
    @AppStorage("detectGaps") private var detectGaps = true
    @AppStorage("suggestName") private var suggestName = true
    @AppStorage("diagnosticsEnabled") private var logging = false

    var body: some View {
        // The large iOS navigation title extends above the list. Only cover
        // the footer, otherwise clipping the scroll view can hide the title.
        settingsList
            .background(look.background)
            .navigationTitle("Settings")
            .safeAreaInset(edge: .bottom, spacing: 0) {
                footer.background(look.background)
            }
            .onChange(of: detectGaps) { _, value in Trace.log("settings.checks", ["enabled": value ? 1 : 0]) }
            .onChange(of: suggestName) { _, value in Trace.log("settings.naming", ["enabled": value ? 1 : 0]) }
    }

    @ViewBuilder private var footer: some View {
        if spacing == .compact {
            scanButton
        } else {
            // Share a row instead of letting a floating button obscure the last settings.
            HStack(alignment: .bottom, spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Support & information").font(.subheadline.bold()).foregroundStyle(look.muted)
                        .padding(.leading, 12).accessibilityAddTraits(.isHeader)
                    HStack(spacing: 8) {
                        NavigationLink {
                            DiagnosticsView()
                        } label: {
                            supportLabel("Diagnostics", value: logging ? "On" : "Off")
                        }.accessibilityIdentifier("diagnostics")
                        NavigationLink {
                            About()
                        } label: {
                            supportLabel("About Pagefin", value: About.version)
                        }.accessibilityIdentifier("about")
                    }.buttonStyle(.plain)
                }
                .padding(.leading, 18).padding(.bottom, 14)
                scanButton.fixedSize(horizontal: true, vertical: false)
            }.padding(.top, 8)
        }
    }

    private func supportLabel(_ name: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(name).font(.body.weight(.medium)).foregroundStyle(look.ink)
            Text(value).font(.subheadline).foregroundStyle(look.muted)
        }
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 4).padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 52 + 2 * spacing.extra)
        .background(look.paper, in: .rect(cornerRadius: 19)).contentShape(.rect)
    }

    private var settingsList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 17 + spacing.extra) {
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
                            Text("Appearance").font(.headline)
                            Text("\(look.name) · Crease").font(.subheadline).foregroundStyle(look.muted)
                        }
                        Spacer()
                        arrow
                    }.padding(.horizontal, 16).padding(.vertical, 16 + spacing.extra).background(
                        look.paper, in: .rect(cornerRadius: 23))
                }.accessibilityIdentifier("appearance")

                group("Scanning") {
                    NavigationLink {
                        ScannerSettings(engine: $engine)
                    } label: {
                        row("viewfinder", "Scanner", value: engine == .apple ? "Apple" : "Pagefin · Experimental")
                    }.accessibilityIdentifier("scannerSettings")
                }
                group("Library & filing") {
                    Toggle(isOn: $suggestName) {
                        row("textformat", "Suggest file names", detail: "Use the text on the first page.")
                    }
                    divider
                    Toggle(isOn: $detectGaps) {
                        row(
                            "checklist", "Check pages",
                            detail: "Flag gaps, duplicates and order issues.")
                    }
                    divider
                    NavigationLink {
                        FavoritesView()
                    } label: {
                        row("star", "Export favorites", value: "Filing rules")
                    }.accessibilityIdentifier("favorites")
                }
                if spacing == .compact {
                    group("Support & information") {
                        NavigationLink {
                            DiagnosticsView()
                        } label: {
                            row("waveform.path.ecg", "Diagnostics", value: logging ? "On" : "Off")
                        }.accessibilityIdentifier("diagnostics")
                        divider
                        NavigationLink {
                            About()
                        } label: {
                            row("info.circle", "About Pagefin", value: About.version)
                        }.accessibilityIdentifier("about")
                    }
                }
            }.buttonStyle(.plain).foregroundStyle(look.ink).padding(.horizontal, 18).padding(.vertical, 8)
        }
    }

    private var arrow: some View {
        Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(look.muted).accessibilityHidden(true)
    }
    private var divider: some View { Divider().padding(.leading, 44) }

    private func group<Content: View>(_ heading: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7 + spacing.extra / 2) {
            Text(heading).font(.subheadline.bold()).foregroundStyle(look.muted).padding(.leading, 12)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0, content: content).padding(.horizontal, 14)
                .background(look.paper, in: .rect(cornerRadius: 19))
        }
    }
    private func row(_ icon: String, _ name: String, detail: String? = nil, value: String? = nil) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.body.weight(.medium)).foregroundStyle(look.accent)
                .frame(width: 32, height: 32).background(look.accent.opacity(0.11), in: .rect(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.body.weight(.medium))
                if let detail {
                    Text(detail).font(.footnote).foregroundStyle(look.muted).fixedSize(
                        horizontal: false, vertical: true)
                }
            }
            if let value {
                Spacer()
                Text(value).font(.subheadline).foregroundStyle(look.muted)
                arrow
            }
        }.padding(.vertical, 8 + spacing.extra)
            .frame(minHeight: (detail == nil ? 50 : 58) + 2 * spacing.extra)
            .contentShape(.rect)
    }
}

struct Appearance: View {
    @AppStorage(ScanPreviewPrivacy.preference) private var hideScanPreview = true
    @AppStorage("settingsSpacing") private var spacing = SettingsSpacing.compact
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
                        }.frame(height: 136).clipped()
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Studio agreement").bold()
                                Text("Searchable PDF · 2 pages").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            HStack(spacing: 6) {
                                Image(systemName: "paintpalette")
                                Text(look.name)
                                Image(systemName: "chevron.down").font(.caption2.bold())
                            }.font(.subheadline.weight(.semibold)).foregroundStyle(look.accent)
                                .padding(.horizontal, 12).frame(minHeight: 44)
                                .background(look.accent.opacity(0.10), in: .capsule)
                                .modifier(ControlSurface(interactive: true)).layoutPriority(1)
                        }.padding(.horizontal, 14).padding(.vertical, 10)
                    }.background(look.paper).clipShape(.rect(cornerRadius: 20))
                }.buttonStyle(.plain).accessibilityLabel("Choose theme").accessibilityValue(look.name)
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
                Text("Settings spacing").font(.subheadline).foregroundStyle(.secondary)
                Picker("Settings spacing", selection: $spacing) {
                    ForEach(SettingsSpacing.allCases, id: \.self) { option in
                        Text(option.rawValue).tag(option)
                    }
                }.pickerStyle(.segmented)
                Toggle(isOn: $hideScanPreview) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Hide app preview").font(.body.weight(.medium))
                        Text("Show only the Pagefin icon and name in the App Switcher.")
                            .font(.caption).foregroundStyle(look.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityIdentifier("hideScanPreview")
                .padding().background(look.paper, in: .rect(cornerRadius: 16))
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
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 8) {
                        ForEach(Palette.all) { palette in
                            let selected = palette.name == theme
                            let accent = palette.color(0, look.scheme)
                            Button {
                                theme = palette.name
                                choosing = false
                            } label: {
                                VStack(alignment: .leading, spacing: 7) {
                                    HStack(spacing: -4) {
                                        ForEach([0, 2, 4], id: \.self) { i in
                                            Circle().fill(palette.color(i, look.scheme))
                                                .overlay(Circle().strokeBorder(accent.opacity(0.18), lineWidth: 1))
                                                .frame(width: 17, height: 17)
                                        }
                                        Spacer()
                                        if selected {
                                            Image(systemName: "checkmark.circle.fill").foregroundStyle(accent)
                                        }
                                    }
                                    Text(palette.name).font(.subheadline.weight(.semibold))
                                }
                                .foregroundStyle(palette.color(5, look.scheme))
                                .padding(11).frame(maxWidth: .infinity, minHeight: 66, alignment: .leading)
                                .background(palette.color(3, look.scheme), in: .rect(cornerRadius: 14))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14).strokeBorder(
                                        accent.opacity(selected ? 1 : 0.16), lineWidth: selected ? 2 : 1))
                            }.buttonStyle(.plain).accessibilityLabel(palette.name)
                                .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }.padding(.horizontal, 16).padding(.vertical, 10)
                }.navigationTitle("Theme").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("Done") { choosing = false } }
            }.presentationDetents([.height(338), .large])
        }
    }
}

struct About: View {
    @Environment(PrivateWebGate.self) private var privateWeb
    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
                    .accessibilityLabel("Pagefin icon").accessibilityIdentifier("privateIcon")
                    .onLongPressGesture(minimumDuration: 0.8) { privateWeb.open() }
                Text("Pagefin").font(.title2.bold())
                Text("by N3moStudio").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .trailing) {
                        Button {
                            privateWeb.open()
                        } label: {
                            Image(systemName: "lock").font(.footnote).frame(width: 44, height: 44)
                        }
                        .foregroundStyle(look.muted).accessibilityLabel("Private web")
                        .accessibilityIdentifier("openPrivate")
                    }
                VStack {
                    ForEach(rows.indices, id: \.self) { i in
                        LabeledContent(rows[i].0, value: rows[i].1).padding(.vertical, 4)
                        if i < rows.count - 1 { Divider() }
                    }
                }.padding().background(look.paper, in: .rect(cornerRadius: 18))
            }.padding()
        }.background(look.background).navigationTitle("About Pagefin").navigationBarTitleDisplayMode(.inline)
    }
}

private struct ScannerSettings: View {
    @Environment(\.look) private var look
    @Binding var engine: ScannerEngine

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Your choice applies to scans, added pages and retakes. You can switch back anytime.")
                    .font(.subheadline).foregroundStyle(look.muted)
                VStack(spacing: 0) {
                    ForEach(ScannerEngine.allCases, id: \.self) { option in
                        if option == .pagefin { Divider().padding(.leading, 52) }
                        Button {
                            engine = option
                            Trace.log("scanner.selected", ["experimental": option == .pagefin ? 1 : 0])
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: option == .apple ? "doc.viewfinder" : "camera.aperture")
                                    .font(.title2).frame(width: 28).foregroundStyle(look.accent)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(option.title).font(.headline)
                                    Text(
                                        option == .apple
                                            ? "For everyday scans. Apple finds the edges and captures each page. Adjust corners before saving."
                                            : "Detect book page turns, get glare warnings and restore the original after auto-cropping. If Auto waits too long, tap the shutter."
                                    )
                                    .font(.subheadline).foregroundStyle(look.muted)
                                }.fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                                if engine == option {
                                    Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(
                                        look.accent)
                                }
                            }.padding(.vertical, 15).contentShape(.rect)
                        }.buttonStyle(.plain).accessibilityIdentifier("scanner-" + option.rawValue)
                            .accessibilityAddTraits(engine == option ? .isSelected : [])
                    }
                }.padding(.horizontal, 14).background(look.paper, in: .rect(cornerRadius: 20))
                Label(
                    "Both use the same on-device text recognition, editing tools and export formats.",
                    systemImage: "text.viewfinder"
                )
                .font(.footnote).foregroundStyle(look.muted)
                if engine == .pagefin {
                    Label(
                        "Testing Pagefin? Turn on detailed logging and camera measurements in Settings → Diagnostics.",
                        systemImage: "waveform.path.ecg"
                    )
                    .font(.footnote).foregroundStyle(look.muted)
                }
            }.padding(18)
        }.foregroundStyle(look.ink).background(look.background)
            .navigationTitle("Scanner").navigationBarTitleDisplayMode(.inline)
    }
}
