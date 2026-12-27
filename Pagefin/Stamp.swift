import SwiftUI

struct Stamp: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var text = "PAID"
    var shade = Shade.green
    var date = false
    enum Shade: String, Codable, CaseIterable, Sendable {
        case green = "Green"
        case red = "Red"
        case blue = "Blue"
        case black = "Black"
        var color: UIColor {
            switch self {
            case .green: UIColor(red: 0.03, green: 0.43, blue: 0.30, alpha: 1)
            case .red: UIColor(red: 0.75, green: 0.13, blue: 0.1, alpha: 1)
            case .blue: UIColor(red: 0.05, green: 0.22, blue: 0.59, alpha: 1)
            case .black: .black
            }
        }
    }
    var label: String {
        guard date else { return text }
        return text + " · " + Date.now.formatted(date: .abbreviated, time: .omitted)
    }
    func draw(in context: CGContext, rect: CGRect) {
        context.saveGState()
        UIGraphicsPushContext(context)
        defer {
            UIGraphicsPopContext()
            context.restoreGState()
        }
        let color = shade.color
        let string = label as NSString
        let font = UIFont.boldSystemFont(ofSize: rect.height * 0.60)
        let scale = min(1, rect.width * 0.88 / max(1, string.size(withAttributes: [.font: font]).width))
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font.withSize(font.pointSize * scale), .foregroundColor: color,
        ]
        let size = string.size(withAttributes: attributes)
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(rect.height * 0.048)
        let border = rect.insetBy(dx: rect.width * 0.015, dy: rect.height * 0.08)
        context.addPath(UIBezierPath(roundedRect: border, cornerRadius: rect.height * 0.11).cgPath)
        context.strokePath()
        string.draw(
            at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2), withAttributes: attributes)
    }
}

struct StampEditor: View {
    @Binding var stamp: Stamp
    @AppStorage("pagefinStamps") private var stored = Data()
    @State private var confirm = false
    private var stamps: [Stamp] { (try? JSONDecoder().decode([Stamp].self, from: stored)) ?? [] }
    private var clean: String { stamp.text.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        VStack(spacing: 14) {
            Canvas { context, size in
                context.withCGContext { stamp.draw(in: $0, rect: CGRect(origin: .zero, size: size)) }
            }.aspectRatio(3, contentMode: .fit).frame(maxWidth: 285).padding(8).background(
                .white, in: .rect(cornerRadius: 16))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    Button("Paid") { stamp = Stamp() }
                    Button("Received") { stamp = Stamp(text: "RECEIVED", shade: .blue, date: true) }
                    ForEach(stamps) { saved in Button(saved.text) { stamp = saved } }
                }.buttonStyle(.glass)
            }
            TextField("Stamp text", text: $stamp.text).textFieldStyle(.roundedBorder)
                .onChange(of: stamp.text) { _, value in stamp.text = String(value.prefix(35)) }
            Picker("Ink color", selection: $stamp.shade) {
                ForEach(Stamp.Shade.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            Toggle("Include today’s date", isOn: $stamp.date)
            HStack {
                Button("Save stamp", systemImage: "plus.circle") {
                    var saved = stamp
                    saved.text = clean
                    saved.id = UUID()
                    stamp = saved
                    store([saved] + stamps)
                }.disabled(
                    clean.isEmpty || stamps.count >= 20
                        || stamps.contains(where: {
                            $0.text == clean && $0.date == stamp.date && $0.shade == stamp.shade
                        }))
                Spacer()
                if stamps.contains(where: { $0.id == stamp.id }) {
                    Button("Delete", role: .destructive) { confirm = true }
                }
            }
        }.confirmationDialog("Remove this saved stamp?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Delete stamp", role: .destructive) { store(stamps.filter { $0.id != stamp.id }) }
        }
    }
    private func store(_ items: [Stamp]) {
        if let data = try? JSONEncoder().encode(items) { stored = data }
    }
}
