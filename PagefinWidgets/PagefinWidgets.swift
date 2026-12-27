import SwiftUI
import WidgetKit

@main
struct PagefinWidgets: WidgetBundle {
    var body: some Widget {
        ScanWidget()
        FavoriteWidget()
        ReadingWidget()
    }
}

private struct Entry: TimelineEntry { let date: Date }

private struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: Date()) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: Date()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [Entry(date: Date())], policy: .never))
    }
}

private struct LauncherTile: View {
    @Environment(\.widgetFamily) private var family
    let favorite: Bool
    private var symbol: String { favorite ? "star.fill" : "text.viewfinder" }
    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: symbol).font(.title2)
                }
            case .accessoryRectangular:
                HStack {
                    Image(systemName: symbol).font(.title2)
                    VStack(alignment: .leading) {
                        Text("Pagefin").font(.caption)
                        Text(favorite ? "Scan to favorite" : "Scan document").font(.headline)
                    }
                }
            case .systemMedium:
                HStack(spacing: 14) {
                    Link(destination: URL(string: "pagefin://scan")!) { tile(false) }
                    Link(destination: URL(string: "pagefin://favorite")!) { tile(true) }
                }
            default:
                tile(favorite)
            }
        }.widgetURL(family == .systemMedium ? nil : URL(string: favorite ? "pagefin://favorite" : "pagefin://scan"))
            .containerBackground(for: .widget) {
                LinearGradient(
                    colors: [Color(red: 0.09, green: 0.12, blue: 0.17), Color(red: 0.18, green: 0.24, blue: 0.30)],
                    startPoint: .topLeading, endPoint: .bottomTrailing)
            }
    }
    private func tile(_ starred: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Image(systemName: starred ? "star.fill" : "text.viewfinder")
                .font(.system(size: 26, weight: .medium)).frame(width: 50, height: 50)
                .background(.white.opacity(0.14), in: .circle).widgetAccentable()
            Spacer(minLength: 4)
            Text("Pagefin").font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.8))
            Text(starred ? "Scan to favorite" : "Scan document").font(.headline)
                .minimumScaleFactor(0.8).lineLimit(2)
        }.foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ScanWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PagefinScan", provider: Provider()) { _ in LauncherTile(favorite: false) }
            .configurationDisplayName("Scan document")
            .description("Start a scan with your preferred camera.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}
private struct FavoriteWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PagefinFavorite", provider: Provider()) { _ in LauncherTile(favorite: true) }
            .configurationDisplayName("Scan to favorite")
            .description("Use the starred export favorite from Pagefin Settings.")
            .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}
