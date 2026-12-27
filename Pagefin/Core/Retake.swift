import Foundation

/// A single decision about a specific version of a page. Keep this in memory
/// only. A response to an old confirmation must never overwrite a newer edit.
struct RetakeEdit: Equatable, Sendable {
    enum Choice { case automatic, replace, keepBoth }

    let current: Sheet
    let incoming: Sheet
    let isUndo: Bool
    let needsConfirmation: Bool
    private let originalNoteIDs: Set<UUID>

    init(current: Sheet, incoming: Sheet) {
        self.current = current
        self.incoming = incoming
        isUndo = false
        originalNoteIDs = Set((current.comments ?? []).map(\.id))
        needsConfirmation =
            current.correction != nil || current.tables != nil
            || current.original != nil || current.beforeEdits != nil || current.recognition == .handwriting
    }

    // Notes belong to the logical page. An imported PDF may bring its own
    // notes. Keep them with that PDF if the two versions are separated.
    private var replacement: Sheet {
        var result = incoming
        result.id = current.id
        if !isUndo {
            var notes = current.comments ?? []
            var ids = Set(notes.map(\.id))
            for note in incoming.comments ?? [] where ids.insert(note.id).inserted {
                notes.append(note)
            }
            result.comments = notes.isEmpty ? nil : notes
        }
        return result
    }

    private init(restoring original: Sheet, over edited: Sheet, accepted: Sheet, imported: Set<UUID>) {
        current = edited
        isUndo = true
        originalNoteIDs = Set((original.comments ?? []).map(\.id))
        var restored = original
        let notes = (edited.comments ?? []).filter { !imported.contains($0.id) }
        restored.comments = notes.isEmpty ? nil : notes
        incoming = restored

        // Discussion changes survive undo, and clearing quality warnings
        // doesn't alter the image or its reading.
        var expected = accepted
        expected.comments = edited.comments
        expected.quality = edited.quality
        needsConfirmation = edited != expected || (edited.comments ?? []).contains { imported.contains($0.id) }
    }

    fileprivate func undo(over edited: Sheet) -> RetakeEdit? {
        guard !isUndo, edited.id == current.id else { return nil }
        let imported = Set((incoming.comments ?? []).map(\.id)).subtracting(originalNoteIDs)
        return RetakeEdit(restoring: current, over: edited, accepted: replacement, imported: imported)
    }

    /// Resolve by stable page ID after a reorder. Return the new selection,
    /// or leave the document untouched when confirmation or a fresh plan is needed.
    fileprivate func apply(to scan: inout Scan, choice: Choice = .automatic) -> Int? {
        guard choice != .automatic || !needsConfirmation,
            let index = scan.pages.firstIndex(where: { $0.id == current.id }),
            scan.pages[index] == current
        else { return nil }
        if choice == .keepBoth {
            if isUndo {
                // Restore the original in place and move the edited retake
                // beside it. Don't duplicate the shared discussion.
                var edited = current
                edited.id = UUID()
                var original = incoming
                let notes = current.comments ?? []
                let oldNotes = notes.filter { originalNoteIDs.contains($0.id) }
                let newNotes = notes.filter { !originalNoteIDs.contains($0.id) }
                original.comments = oldNotes.isEmpty ? nil : oldNotes
                edited.comments = newNotes.isEmpty ? nil : newNotes
                scan.pages[index] = original
                scan.insert(edited, at: index + 1)
                return index
            }
            var next = incoming
            if scan.pages.contains(where: { $0.id == next.id }) { next.id = UUID() }
            scan.insert(next, at: index + 1)
            return index + 1
        }
        scan.pages[index] = replacement
        return index
    }
}

// A retake belongs to the page, even when the page moves. The open editor
// already keeps the image files alive until the session ends.
struct RetakeHistory {
    private var edits: [UUID: [RetakeEdit]] = [:]

    func undo(for page: Sheet) -> RetakeEdit? {
        edits[page.id]?.last?.undo(over: page)
    }

    mutating func remove(_ id: UUID) { edits[id] = nil }

    mutating func apply(_ edit: RetakeEdit, to scan: inout Scan, choice: RetakeEdit.Choice = .automatic) -> Int? {
        let id = edit.current.id
        if edit.isUndo, undo(for: edit.current) != edit { return nil }
        guard let index = edit.apply(to: &scan, choice: choice) else { return nil }
        if edit.isUndo {
            _ = edits[id]?.popLast()
            if edits[id]?.isEmpty == true { remove(id) }
        } else if choice != .keepBoth {
            edits[id, default: []].append(edit)
        }
        return index
    }
}
