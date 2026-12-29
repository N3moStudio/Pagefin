import SwiftUI

enum ImportSource {
    case files, photos, website
    #if targetEnvironment(simulator) && DEBUG
    case fixtures
    #endif
}

struct ToolSource: View {
    let tool: Tool
    let open: (Scan, ScanSearch.Match?) -> Void
    let pick: (ImportSource) -> Void
    @State private var query = ""

    var body: some View {
        DocumentList(query: $query, open: open, source: ToolInput(tool: tool, pick: pick))
            .navigationTitle(tool.rawValue).navigationBarTitleDisplayMode(.inline)
    }
}

struct ToolInput: View {
    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var size
    let tool: Tool
    let pick: (ImportSource) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: tool.symbol).font(.headline).foregroundStyle(look.accent)
                    .frame(width: 34, height: 34)
                    .background(look.accent.opacity(0.11), in: .rect(cornerRadius: 10))
                    .accessibilityHidden(true)
                Text(tool.heading).font(.headline).foregroundStyle(look.ink).accessibilityAddTraits(.isHeader)
            }
            Text(tool.purpose).font(.subheadline).foregroundStyle(look.muted)
                .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("toolPurpose")
            let layout =
                size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                action(tool.pdfOnly ? "Choose PDF from Files" : "Files", icon: "folder", source: .files)
                if !tool.pdfOnly {
                    action("Photos", icon: "photo", source: .photos)
                }
            }
            if tool == .create {
                action("Web page", icon: "globe", source: .website)
                Text("Files accepts PDF, images, text, CSV and supported Word, Excel and PowerPoint files.").font(
                    .footnote
                ).foregroundStyle(look.muted)
            }
            #if targetEnvironment(simulator) && DEBUG
            if ProcessInfo.processInfo.arguments.contains("-ImportFixtures") {
                Button("Test fixtures") { pick(.fixtures) }.buttonStyle(.borderless)
            }
            #endif
        }.padding(.vertical, 8)
    }

    private func action(_ title: String, icon: String, source: ImportSource) -> some View {
        Button {
            pick(source)
        } label: {
            Label(title, systemImage: icon).font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(look.accent)
                .background(look.accent.opacity(0.11), in: .rect(cornerRadius: 14))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityIdentifier(source == .files ? "toolFiles" : (source == .website ? "toolWeb" : "toolPhotos"))
    }
}
