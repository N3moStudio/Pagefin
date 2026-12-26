import Foundation

/// Accept only fixed event names and integer metrics. Never pass user text,
/// file names, images, identifiers or error descriptions into diagnostics.
final class Trace: @unchecked Sendable {
    static let shared = Trace(
        folder: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PagefinDiagnostics", isDirectory: true),
        enabled: UserDefaults.standard.bool(forKey: "diagnosticsEnabled"))

    static func log(_ event: StaticString, _ fields: [String: Int] = [:]) {
        shared.record(event, fields)
    }
    static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    static func ms(_ start: TimeInterval) -> Int { Int((now - start) * 1_000) }

    struct Snapshot: Sendable {
        var text = ""
        var failed = false
    }

    private let queue = DispatchQueue(label: "studio.n3mo.pagefin.diagnostics", qos: .utility)
    private let folder: URL
    private let limit: Int
    private var current: URL { folder.appendingPathComponent("current.log") }
    private var previous: URL { folder.appendingPathComponent("previous.log") }
    // All mutable state and file I/O are confined to queue.
    private var enabled: Bool
    private var failed = false
    private let date = ISO8601DateFormatter()

    init(folder: URL, enabled: Bool = false, limit: Int = 256 * 1024) {
        self.folder = folder
        self.enabled = enabled
        self.limit = limit
        date.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    func setEnabled(_ value: Bool) {
        queue.async { [self] in
            enabled = value
            if value { append("logging.enabled", [:], Date()) }
        }
    }

    func record(_ event: StaticString, _ fields: [String: Int] = [:]) {
        let time = Date()
        queue.async { [self] in
            guard enabled else { return }
            append(event, fields, time)
        }
    }

    private func append(_ event: StaticString, _ fields: [String: Int], _ time: Date) {
        let metrics = fields.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
        let line = ([date.string(from: time), String(describing: event)] + metrics).joined(separator: " ")
        let data = Data((line + "\n").utf8)
        let files = FileManager.default
        do {
            if files.fileExists(atPath: current.path) {
                let handle = try FileHandle(forWritingTo: current)
                let size = try handle.seekToEnd()
                if size + UInt64(data.count) <= UInt64(limit) {
                    defer { try? handle.close() }
                    try handle.write(contentsOf: data)
                    return
                }
                try handle.close()
                if files.fileExists(atPath: previous.path) { try files.removeItem(at: previous) }
                try files.moveItem(at: current, to: previous)
            }
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            #if os(iOS)
            var directory = folder
            var settings = URLResourceValues()
            settings.isExcludedFromBackup = true
            try directory.setResourceValues(settings)
            try data.write(to: current, options: [.atomic, .completeFileProtection])
            #else
            try data.write(to: current, options: .atomic)
            #endif
        } catch { failed = true }
    }

    func snapshot(clear: Bool = false) async -> Snapshot {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                var text = ""
                if clear { failed = false }
                for url in [previous, current] where FileManager.default.fileExists(atPath: url.path) {
                    do {
                        if clear {
                            try FileManager.default.removeItem(at: url)
                        } else {
                            text += try String(contentsOf: url, encoding: .utf8)
                        }
                    } catch { failed = true }
                }
                continuation.resume(returning: Snapshot(text: text, failed: failed))
            }
        }
    }
}
