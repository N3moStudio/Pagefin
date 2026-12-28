import Foundation

/// Keep the original observation and its box unless the retry has better evidence.
enum TextRecovery {
    static func needsRetry(_ lines: [TextLine]) -> Bool {
        let weak = lines.filter { ($0.confidence ?? 1) < 0.65 }.count
        return lines.count < 3 || weak * 4 >= lines.count
    }

    static func sparseLayer(_ lines: [TextLine]) -> Bool {
        guard !lines.isEmpty, lines.count <= 6 else { return false }
        return lines.allSatisfy { $0.box.minY >= 0.80 || $0.box.maxY <= 0.20 }
    }

    static func combine(_ primary: [TextLine], with secondary: [TextLine], targetIndex: Int? = nil) -> [TextLine] {
        var result = primary
        for line in secondary {
            let box = line.box
            guard !box.isEmpty, let confidence = line.confidence, (0.75...1).contains(confidence),
                !line.value.contains(where: \.isNewline), line.value.contains(where: { $0.isLetter || $0.isNumber })
            else { continue }
            let matches = result.indices.filter { index in
                let other = result[index].box
                let common = other.intersection(box)
                guard !common.isEmpty else { return false }
                return common.width * common.height >= 0.4 * min(other.width * other.height, box.width * box.height)
            }
            if let index = matches.first {
                // A merged line must never displace individual cells or embedded PDF text.
                let old = result[index]
                guard matches.count == 1, targetIndex == nil || targetIndex == index, let previous = old.confidence,
                    box.intersection(old.box).width >= max(box.width, old.box.width) * 0.75,
                    box.intersection(old.box).height >= max(box.height, old.box.height) * 0.65
                else { continue }
                // Even a strong first reading can disagree with the enhanced image.
                let conflicts = ([line.value] + (line.alternatives ?? [])).filter {
                    !$0.isEmpty && !$0.contains(where: \.isNewline) && numbersDisagree(old.value, $0)
                }
                if !conflicts.isEmpty {
                    var flagged = old
                    var seen = Set<String>()
                    flagged.alternatives = (conflicts + (old.alternatives ?? [])).filter { seen.insert($0).inserted }
                    flagged.uncertainWords = old.value.split(whereSeparator: \.isWhitespace).map(String.init)
                    result[index] = flagged
                } else if previous < (targetIndex == nil ? 0.65 : 0.80), confidence >= previous + 0.20,
                    old.disputedReadings.isEmpty
                {
                    // An isolated retry can return a clipped word while still
                    // reporting a large box. Keep the fuller original reading.
                    if targetIndex != nil && line.value.count * 4 < old.value.count * 3 { continue }
                    var improved = line
                    // Regional observations must not shift the searchable PDF layer.
                    if targetIndex != nil { improved.box = old.box }
                    result[index] = improved
                }
                continue
            }
            // A crop can contain fragments of neighbouring rows. Only full-page
            // recognition is allowed to insert entirely new observations.
            guard targetIndex == nil, confidence >= 0.85 else { continue }
            // Insert missing rows in Vision's bottom-left coordinates. Preserve the
            // relative order of existing observations, including multi-column pages.
            let next = result.firstIndex { item in
                let sameRow = abs(item.box.midY - box.midY) < min(item.box.height, box.height) * 0.45
                return sameRow ? item.box.minX > box.minX : item.box.midY < box.midY
            }
            result.insert(line, at: next ?? result.endIndex)
        }
        return result
    }
}

extension Sheet {
    /// Edits change the searchable text only. The visible scan stays intact.
    var searchableLines: [TextLine] {
        guard let correction else { return lines }
        let values = correction.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        guard !correction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        if values.count == lines.count {
            return zip(values, lines).compactMap { value, line in
                guard !value.isEmpty else { return nil }
                return value == line.value ? line : TextLine(value: value, box: line.box)
            }
        }
        let contents = lines.map(\.value)
        // Anchor unchanged lines around insertions and deletions. Bound diff work
        // for very long pasted transcripts. Same-count edits retain line geometry.
        var anchors: [(Int, Int)] = []
        if values.count + contents.count <= 1500 {
            let changes = values.difference(from: contents)
            let removed = Set(
                changes.removals.map { change -> Int in
                    if case .remove(let index, _, _) = change { return index }
                    return -1
                })
            let inserted = Set(
                changes.insertions.map { change -> Int in
                    if case .insert(let index, _, _) = change { return index }
                    return -1
                })
            anchors = Array(
                zip(
                    contents.indices.filter { !removed.contains($0) },
                    values.indices.filter { !inserted.contains($0) }))
        }
        var output: [TextLine] = []
        var oldStart = 0
        var newStart = 0
        for (oldEnd, newEnd) in anchors + [(lines.count, values.count)] {
            let oldCount = oldEnd - oldStart
            let newCount = newEnd - newStart
            for position in newStart..<newEnd where !values[position].isEmpty {
                let offset = position - newStart
                let box: CGRect
                if oldCount > 0 {
                    let slot = offset * oldCount / newCount
                    let original = lines[oldStart + slot].box
                    let first = (slot * newCount + oldCount - 1) / oldCount
                    let end = ((slot + 1) * newCount + oldCount - 1) / oldCount
                    let height = original.height / CGFloat(end - first)
                    box = CGRect(
                        x: original.minX, y: original.maxY - CGFloat(offset - first + 1) * height,
                        width: original.width, height: height)
                } else {
                    // A newly typed line has no measured location. Use the space
                    // between its unchanged neighbours, or the page for manual text.
                    let top = oldStart > 0 ? lines[oldStart - 1].box.minY : 0.98
                    let bottom = oldEnd < lines.count ? lines[oldEnd].box.maxY : 0.02
                    let height = min(0.025, max(0.001, (top - bottom) / CGFloat(newCount)))
                    box = CGRect(x: 0.04, y: max(0, top - CGFloat(offset + 1) * height), width: 0.92, height: height)
                }
                output.append(TextLine(value: values[position], box: box))
            }
            if oldEnd < lines.count { output.append(lines[oldEnd]) }
            oldStart = oldEnd + 1
            newStart = newEnd + 1
        }
        return output
    }
}
