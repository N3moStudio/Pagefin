import AppIntents
import Foundation
import Observation

@MainActor @Observable
final class ScanLauncher {
    static let shared = ScanLauncher()
    struct Request: Equatable {
        let id = UUID()
        let favorite: UUID?
        let needsFavorite: Bool
    }
    var pending: Request?
    func start(_ favorite: UUID? = nil, required: Bool = false) {
        pending = Request(favorite: favorite, needsFavorite: required)
    }
    func open(_ url: URL) {
        guard url.scheme == "pagefin", url.path.isEmpty, url.query == nil, url.fragment == nil else { return }
        switch url.host {
        case "scan": start()
        case "favorite": start(Favorites.shared.preferred?.id, required: true)
        default: return
        }
    }
}

struct FavoriteEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Export Favorite"
    static let defaultQuery = FavoriteQuery()
    let id: UUID
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct FavoriteQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [FavoriteEntity] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }
    func suggestedEntities() async throws -> [FavoriteEntity] {
        await MainActor.run {
            Favorites.shared.items.map { FavoriteEntity(id: $0.id, name: $0.name) }
        }
    }
}

struct StartPagefinScan: AppIntent {
    static let title: LocalizedStringResource = "Scan Document"
    static let supportedModes: IntentModes = .foreground(.immediate)
    @MainActor func perform() async throws -> some IntentResult {
        ScanLauncher.shared.start()
        return .result()
    }
}

struct ScanToFavorite: AppIntent {
    static let title: LocalizedStringResource = "Scan to Favorite"
    static let supportedModes: IntentModes = .foreground(.immediate)
    @Parameter(title: "Export favorite", description: "Leave empty to use the starred favorite.")
    var favorite: FavoriteEntity?
    static var parameterSummary: some ParameterSummary { Summary("Scan with \(\.$favorite)") }
    @MainActor func perform() async throws -> some IntentResult {
        ScanLauncher.shared.start(favorite?.id ?? Favorites.shared.preferred?.id, required: true)
        return .result()
    }
}

struct PagefinShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartPagefinScan(),
            phrases: [
                "Scan a document in \(.applicationName)", "Scan with \(.applicationName)",
            ], shortTitle: "Scan Document", systemImageName: "doc.viewfinder")
        AppShortcut(
            intent: ScanToFavorite(),
            phrases: [
                "Scan to a favorite in \(.applicationName)"
            ], shortTitle: "Scan to Favorite", systemImageName: "star")
    }
}
