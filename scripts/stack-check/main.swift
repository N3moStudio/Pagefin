import Foundation

// Stable inputs make a failing random edit reproducible on macOS or Linux.
struct Generator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state
    }
}

var rng = Generator(state: 260409)
let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let store = try Archive(folder: folder)
defer { try? FileManager.default.removeItem(at: folder) }
var nextNumber = 0
func page() -> Sheet {
    nextNumber += 1
    return Sheet(lines: [TextLine(value: "Proof \(nextNumber)", box: .zero)])
}

func check(_ document: Scan, expected: [String], step: Int) {
    precondition(document.pages.map(\.text) == expected, "Changed order or text at edit \(step)")
    precondition(Set(document.pages.map(\.id)).count == expected.count, "Page ID collision at edit \(step)")
}

var scan = Scan(title: "Stack", draft: true, pages: (0..<50).map { _ in page() })
var expected = scan.pages.map(\.text)
for step in 1...2500 {
    let a = Int.random(in: expected.indices, using: &rng)
    let b = Int.random(in: expected.indices, using: &rng)
    switch Int.random(in: 0..<6, using: &rng) {
    case 0:
        scan.move(scan.pages[a].id, to: scan.pages[b].id)
        let original = expected.remove(at: a)
        expected.insert(original, at: b)
    case 1:
        let replacement = page()
        let id = scan.pages[a].id
        let previous = scan.replace(at: a, with: replacement)
        precondition(scan.pages[a].id == id && previous.text == expected[a])
        if step.isMultiple(of: 2) {
            expected[a] = replacement.text
        } else {
            _ = scan.replace(at: a, with: previous)
        }
    case 2 where expected.count < 75:
        let addition = page()
        scan.insert(addition, at: a)
        expected.insert(addition.text, at: a)
    case 3 where expected.count > 25:
        scan.pages.remove(at: a)
        expected.remove(at: a)
    case 4:
        let indices = Array(expected.indices.shuffled(using: &rng).prefix(7))
        let range = indices.map { String($0 + 1) }.joined(separator: ",")
        let result = try scan.extracted(range, separate: false)
        precondition(result.count == 1 && result[0].id != scan.id)
        check(result[0], expected: indices.map { expected[$0] }, step: step)
        precondition(Set(result[0].pages.map(\.id)).isDisjoint(with: scan.pages.map(\.id)))
    default:
        try store.save([scan])
        let restored = try store.load()
        precondition(restored.count == 1 && restored[0] == scan, "Round-trip failed at edit \(step)")
        scan = restored[0]
    }
    check(scan, expected: expected, step: step)
}
print("2,500 stack operations preserved expected page order, identities and text.")
