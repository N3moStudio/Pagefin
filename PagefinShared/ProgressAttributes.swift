import ActivityKit

struct ReadingProgress: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var completed: Int
    }
    let count: Int
}
