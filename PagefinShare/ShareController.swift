import UIKit
import UniformTypeIdentifiers

final class ShareController: UIViewController {
    private let status = UILabel()
    private let done = UIButton(type: .system)
    private var task: Task<Void, Never>?
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        let logo = UIImageView(
            image: UIImage(
                systemName: "doc.badge.arrow.up", withConfiguration: UIImage.SymbolConfiguration(pointSize: 44)))
        logo.contentMode = .scaleAspectFit
        status.font = .preferredFont(forTextStyle: .headline)
        status.text = "Preparing for Pagefin…"
        status.textAlignment = .center
        status.numberOfLines = 0
        done.configuration = .filled()
        done.setTitle("Cancel", for: .normal)
        done.addTarget(self, action: #selector(close), for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [logo, status, done])
        stack.axis = .vertical
        stack.spacing = 24
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -28),
        ])
        task = Task { [weak self] in await self?.collect() }
    }
    @objc private func close() {
        task?.cancel()
        extensionContext?.completeRequest(returningItems: [], completionHandler: nil)
    }
    private func collect() async {
        let fm = FileManager.default
        guard let root = fm.containerURL(forSecurityApplicationGroupIdentifier: "group.studio.n3mo.Pagefin") else {
            status.text = "Shared storage is unavailable. Open Pagefin and use Import from Files or Photos."
            return
        }
        let id = UUID().uuidString
        let temp = root.appendingPathComponent(id + ".partial")
        do {
            try fm.createDirectory(
                at: temp, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete])
            defer { try? fm.removeItem(at: temp) }
            let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
            guard (1...60).contains(providers.count) else { throw CocoaError(.fileReadUnknown) }
            for (i, p) in providers.enumerated() {
                try Task.checkCancellation()
                let pdf = p.hasItemConformingToTypeIdentifier(UTType.pdf.identifier)
                let type = pdf ? UTType.pdf : UTType.image
                guard p.hasItemConformingToTypeIdentifier(type.identifier) else {
                    throw CocoaError(.fileReadUnsupportedScheme)
                }
                let output = temp.appendingPathComponent(String(format: "%04d", i)).appendingPathExtension(
                    pdf ? "pdf" : "image")
                status.text = "Saving \(i+1) of \(providers.count)…"
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    p.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, error in
                        do {
                            guard let url else { throw error ?? CocoaError(.fileReadUnknown) }
                            try FileManager.default.copyItem(at: url, to: output)
                            try FileManager.default.setAttributes(
                                [.protectionKey: FileProtectionType.complete], ofItemAtPath: output.path)
                            continuation.resume()
                        } catch { continuation.resume(throwing: error) }
                    }
                }
            }
            try Task.checkCancellation()
            try fm.moveItem(
                at: temp, to: root.appendingPathComponent("\(Int(Date().timeIntervalSince1970))-\(id).inbox"))
            status.text = "Ready in Pagefin. Open the app to import your pages."
        } catch { status.text = "Couldn’t save this batch. Try sharing PDFs or images from Files." }
        done.setTitle("Done", for: .normal)
    }
}
