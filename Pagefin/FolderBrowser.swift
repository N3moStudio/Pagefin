import SwiftUI

struct MoveMenu: View {
    @Environment(Library.self) private var library
    let id: UUID
    var body: some View {
        if !library.index.folders.isEmpty {
            Menu("Move to folder", systemImage: "folder") {
                Button("Unfiled") { library.edit { $0.membership[id] = nil } }
                forEachFolder
            }
        }
    }
    private var forEachFolder: some View {
        ForEach(library.index.folders) { folder in
            Button(folder.name, systemImage: library.isLocked(folder.id) ? "lock" : "folder") {
                library.edit { $0.membership[id] = folder.id }
            }.disabled(library.isLocked(folder.id))
        }
    }
}

private struct LockRequest: Identifiable {
    enum Action: String {
        case add = "Set password"
        case open = "Unlock"
        case remove = "Remove password"
    }
    var id: UUID
    var action: Action
}

struct FolderBrowser: View {
    @Environment(Library.self) private var library
    @Environment(\.look) private var look
    @State private var folder: UUID?
    @State private var name = ""
    @State private var naming = false
    @State private var rename: UUID?
    @State private var deleting: Folder?
    @State private var request: LockRequest?
    let open: (Scan) -> Void
    private var items: [Scan] {
        library.scans.filter { library.index.membership[$0.id] == folder }
    }
    var body: some View {
        List {
            Section {
                ForEach(library.index.folders) { item in
                    let locked = library.isLocked(item.id)
                    HStack {
                        Button {
                            if locked {
                                request = LockRequest(id: item.id, action: .open)
                            } else {
                                folder = folder == item.id ? nil : item.id
                            }
                        } label: {
                            Label(
                                item.name,
                                systemImage: locked ? "lock.fill" : (item.id == folder ? "folder.fill" : "folder")
                            )
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                        }.buttonStyle(.plain).foregroundStyle(item.id == folder ? look.accent : look.ink)
                        Menu {
                            security(item.id)
                            if !locked {
                                Button("Rename", systemImage: "pencil") {
                                    name = item.name
                                    rename = item.id
                                    naming = true
                                }
                                Button("Delete folder", systemImage: "trash", role: .destructive) { deleting = item }
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Options for \(item.name)")
                    }
                }.onMove { from, to in library.edit { $0.folders.move(fromOffsets: from, toOffset: to) } }
                Button("New folder", systemImage: "folder.badge.plus") {
                    name = ""
                    rename = nil
                    naming = true
                }
            } footer: {
                Text(
                    "Tap a folder to view it. Use the menu beside a scan to move or lock it. Tap Edit to drag items into order."
                )
            }
            Section {
                if folder != nil { Button("Show unfiled scans") { folder = nil } }
                ForEach(items) { scan in
                    HStack {
                        Button {
                            open(scan)
                        } label: {
                            Label(scan.title, systemImage: library.index.keys[scan.id] == nil ? "doc" : "lock.open")
                                .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                        }.buttonStyle(.plain)
                        Menu {
                            MoveMenu(id: scan.id)
                            security(scan.id)
                        } label: {
                            Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Scan options")
                    }
                }.onMove { from, to in
                    var subset = items.map(\.id)
                    let original = Set(subset)
                    subset.move(fromOffsets: from, toOffset: to)
                    var ordered = subset.makeIterator()
                    let order = library.scans.map { original.contains($0.id) ? (ordered.next() ?? $0.id) : $0.id }
                    library.edit { index in
                        let hidden = index.order.filter { !order.contains($0) }
                        index.order = order + hidden
                    }
                }
                ForEach(library.lockedScans(in: folder), id: \.self) { id in
                    Button("Locked scan", systemImage: "lock") { request = LockRequest(id: id, action: .open) }
                }
                if items.isEmpty && library.lockedScans(in: folder).isEmpty {
                    Text("No scans here").foregroundStyle(.secondary)
                }
            } header: {
                Text(library.index.folders.first(where: { $0.id == folder })?.name ?? "Unfiled")
            }
            if !library.index.keys.isEmpty {
                Button("Lock all now", systemImage: "lock.fill") {
                    library.lockAll()
                    folder = nil
                }
            }
        }.navigationTitle("Folders").scrollContentBackground(.hidden).background(look.background)
            .toolbar { EditButton() }
            .onChange(of: library.scans.map(\.id)) { if let folder, library.isLocked(folder) { self.folder = nil } }
            .alert(rename == nil ? "New folder" : "Rename folder", isPresented: $naming) {
                TextField("Folder name", text: $name)
                Button("Save") {
                    let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !title.isEmpty else { return }
                    let id = rename ?? UUID()
                    library.edit { next in
                        if let i = next.folders.firstIndex(where: { $0.id == id }) {
                            next.folders[i].name = title
                        } else {
                            next.folders.append(Folder(id: id, name: title))
                        }
                    }
                    folder = id
                }
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog(
                "Delete this folder?",
                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                titleVisibility: .visible, presenting: deleting
            ) { item in
                Button("Delete folder", role: .destructive) {
                    guard !library.isLocked(item.id) else { return }
                    library.edit { index in
                        index.folders.removeAll { $0.id == item.id }
                        index.membership = index.membership.filter { $0.value != item.id }
                        index.keys[item.id] = nil
                    }
                    folder = nil
                }
            } message: { _ in
                Text("Scans move to Unfiled and lose the folder password. Individual scan passwords stay in place.")
            }
            .sheet(item: $request) { request in
                PasswordView(request: request) {
                    if request.action == .open && library.index.folders.contains(where: { $0.id == request.id }) {
                        folder = request.id
                    }
                    if request.action == .add && request.id == folder { folder = nil }
                }
            }
    }

    @ViewBuilder private func security(_ id: UUID) -> some View {
        if library.isLocked(id) {
            Button("Unlock", systemImage: "lock.open") { request = LockRequest(id: id, action: .open) }
        } else if library.index.keys[id] != nil {
            Button("Lock now", systemImage: "lock") {
                library.lock(id)
                if id == folder { folder = nil }
            }
            Button("Remove password", systemImage: "lock.open") { request = LockRequest(id: id, action: .remove) }
        } else {
            Button("Set password", systemImage: "lock") { request = LockRequest(id: id, action: .add) }
        }
    }
}

private struct PasswordView: View {
    let request: LockRequest
    let finish: () -> Void
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var password = ""
    @State private var confirmation = ""
    @State private var message: String?
    @State private var busy = false
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Password", text: $password)
                    if request.action == .add { SecureField("Confirm password", text: $confirmation) }
                } footer: {
                    Text(
                        "This controls access inside Pagefin and locks again in the background. Use at least 8 characters. Lost passwords can’t be reset. To protect a shared PDF, set a password in Export."
                    )
                }
                if let message { Text(message).foregroundStyle(.red) }
                Button(request.action.rawValue) {
                    busy = true
                    Task {
                        defer { busy = false }
                        do {
                            if request.action == .add {
                                guard password.count >= 8, password == confirmation,
                                    !password.trimmingCharacters(in: .whitespaces).isEmpty
                                else {
                                    message = "Enter matching passwords of at least 8 characters."
                                    return
                                }
                                try await library.setPassword(password, for: request.id)
                            } else if try await !library.verify(
                                password, for: request.id, remove: request.action == .remove)
                            {
                                message = "The password didn’t match."
                                return
                            }
                            finish()
                            dismiss()
                        } catch { message = error.localizedDescription }
                    }
                }.disabled(password.isEmpty)
            }.navigationTitle(request.action.rawValue).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }.disabled(busy).interactiveDismissDisabled(busy).onChange(of: phase) { if phase == .background { dismiss() } }
    }
}
