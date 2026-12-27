import EventKitUI
import NaturalLanguage
import SwiftUI

struct TextAction: Identifiable {
    let id = UUID()
    let label: String
    let symbol: String
    var url: URL?
    var date: Date?
    var duration: TimeInterval = 0

    static func find(_ text: String) -> [TextAction] {
        let types: NSTextCheckingResult.CheckingType = [.link, .phoneNumber, .address, .date]
        guard let detector = try? NSDataDetector(types: types.rawValue) else { return [] }
        let input = String(text.prefix(50000))
        var seen = Set<String>()
        return detector.matches(in: input, range: NSRange(input.startIndex..., in: input)).compactMap { match in
            guard let range = Range(match.range, in: input) else { return nil }
            let label = String(input[range])
            guard seen.insert(label).inserted else { return nil }
            switch match.resultType {
            case .phoneNumber:
                let digits = label.filter(\.isNumber)
                guard digits.count >= 7 else { return nil }
                return TextAction(
                    label: label, symbol: "phone", url: URL(string: "tel:" + (label.hasPrefix("+") ? "+" : "") + digits)
                )
            case .address:
                var link = URLComponents(string: "https://maps.apple.com/")
                link?.queryItems = [URLQueryItem(name: "q", value: label)]
                return TextAction(label: label, symbol: "map", url: link?.url)
            case .date:
                return TextAction(
                    label: label, symbol: "calendar.badge.plus", date: match.date, duration: match.duration)
            case .link:
                guard let url = match.url, let scheme = url.scheme?.lowercased(),
                    ["mailto", "http", "https"].contains(scheme)
                else { return nil }
                return TextAction(label: label, symbol: scheme == "mailto" ? "envelope" : "safari", url: url)
            default: return nil
            }
        }
    }
}

private struct EventComposer: UIViewControllerRepresentable {
    let action: TextAction
    @Environment(\.dismiss) private var dismiss
    final class Delegate: NSObject, EKEventEditViewDelegate {
        let close: () -> Void
        let store = EKEventStore()
        init(close: @escaping () -> Void) { self.close = close }
        func eventEditViewController(
            _ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction
        ) { close() }
    }
    func makeCoordinator() -> Delegate { Delegate { dismiss() } }
    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let store = context.coordinator.store
        let event = EKEvent(eventStore: store)
        event.startDate = action.date ?? Date()
        event.endDate = event.startDate.addingTimeInterval(action.duration > 0 ? action.duration : 3600)
        let editor = EKEventEditViewController()
        editor.eventStore = store
        editor.event = event
        editor.editViewDelegate = context.coordinator
        return editor
    }
    func updateUIViewController(_ view: EKEventEditViewController, context: Context) {}
}

struct Insights: View {
    let text: String
    let lines: [TextLine]
    @Environment(\.dismiss) private var dismiss
    @State private var event: TextAction?
    @State private var actions = [TextAction]()
    @State private var details = ReceiptDetails("")
    @State private var language = "Detecting…"
    @State private var amounts = [String]()
    var body: some View {
        NavigationStack {
            List {
                LabeledContent("Detected language", value: language)
                Section("Quick actions") {
                    if actions.isEmpty { Text("No dates, addresses or links found.").foregroundStyle(.secondary) }
                    ForEach(actions) { action in
                        if let url = action.url {
                            Link(destination: url) { Label(action.label, systemImage: action.symbol) }
                        } else if action.date != nil {
                            Button {
                                event = action
                            } label: {
                                Label("Add \(action.label) to Calendar", systemImage: action.symbol)
                            }
                        }
                    }
                }
                Section {
                    if let value = details.merchant { LabeledContent("Merchant", value: value) }
                    if let value = details.date { LabeledContent("Date", value: value) }
                    if let value = details.subtotal { LabeledContent("Subtotal", value: value) }
                    if let value = details.tax { LabeledContent("Tax", value: value) }
                    if let value = details.total { LabeledContent("Total", value: value) }
                    if details.total == nil && details.subtotal == nil {
                        Text("No labeled totals found.").foregroundStyle(.secondary)
                    } else {
                        Button("Copy receipt details", systemImage: "doc.on.doc") {
                            UIPasteboard.general.string =
                                ["Merchant", "Date", "Subtotal", "Tax", "Total"].joined(separator: "\t") + "\n"
                                + [details.merchant, details.date, details.subtotal, details.tax, details.total].map {
                                    $0 ?? ""
                                }.joined(separator: "\t")
                        }
                    }
                } header: {
                    Text("Possible receipt")
                } footer: {
                    Text("Check the original before using these estimates.")
                }
                if !amounts.isEmpty {
                    Section("Double-check these numbers") {
                        ForEach(amounts.indices, id: \.self) { i in
                            Label(amounts[i], systemImage: "exclamationmark.triangle")
                        }
                    }
                }
            }.navigationTitle("Page details").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { dismiss() } }
        }.sheet(item: $event) { EventComposer(action: $0) }
            .task {
                let raw = text
                let source = lines
                let result = await Task.detached {
                    let code = NLLanguageRecognizer.dominantLanguage(for: String(raw.prefix(10000)))?.rawValue ?? ""
                    let suspect = source.filter { line in
                        line.value.contains(where: \.isNumber)
                            && ((line.confidence ?? 1) < 0.8
                                || line.uncertainWords?.contains(where: { $0.contains(where: \.isNumber) }) == true
                                || line.value.range(of: #"\d[OoIl]\d"#, options: .regularExpression) != nil)
                    }.map(\.value)
                    return (
                        TextAction.find(raw), ReceiptDetails(String(raw.prefix(50000))),
                        Locale.current.localizedString(forLanguageCode: code) ?? "Unknown", suspect
                    )
                }.value
                (actions, details, language, amounts) = result
            }
    }
}

struct MatchOverlay: View {
    let page: Sheet
    let term: String
    var body: some View {
        Canvas { ctx, size in
            let query = term.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !query.isEmpty else { return }
            for line in page.lines where line.value.localizedCaseInsensitiveContains(query) {
                let b = line.box
                let rect = CGRect(
                    x: b.minX * size.width, y: (1 - b.maxY) * size.height, width: b.width * size.width,
                    height: b.height * size.height)
                ctx.fill(
                    Path(roundedRect: rect.insetBy(dx: -1, dy: -1), cornerRadius: 2),
                    with: .color(.yellow.opacity(0.42)))
            }
        }.allowsHitTesting(false)
    }
}
