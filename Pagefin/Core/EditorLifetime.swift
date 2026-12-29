import Foundation

/// A document can be closed and opened again while an earlier camera or OCR
/// call is still running. Document identity alone cannot distinguish visits.
struct EditorLifetime {
    struct Visit: Sendable {
        let document: UUID
        fileprivate let generation: UUID
    }

    private(set) var document: UUID?
    private var generation = UUID()
    private var outstanding = Set<UUID>()

    mutating func present(_ document: UUID?) {
        self.document = document
        generation = UUID()
    }

    func visit(for document: UUID) -> Visit {
        Visit(document: document, generation: generation)
    }

    func isCurrent(_ visit: Visit) -> Bool {
        visit.generation == generation && (document == nil || document == visit.document)
    }

    // Jobs share the image directory, including photos that are written before
    // their first catalog entry. Closing a visit revokes writes immediately,
    // but cleanup must wait until every producer has actually finished.
    var blocksCleanup: Bool { document != nil || !outstanding.isEmpty }

    mutating func begin(_ visit: Visit) -> UUID? {
        guard isCurrent(visit) else { return nil }
        let job = UUID()
        outstanding.insert(job)
        return job
    }

    mutating func end(_ job: UUID) {
        outstanding.remove(job)
    }
}
