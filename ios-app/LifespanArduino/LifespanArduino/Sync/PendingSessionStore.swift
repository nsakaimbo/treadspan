import Foundation

// Accessed serially by the sync coordinator. Never acknowledge a packet until
// the atomic replace succeeds. A damaged or inaccessible file must not be reset.
struct PendingSessionStore {
    private let directory: URL
    private var file: URL { directory.appending(path: "pending.json") }

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "TreadSpanSync")) {
        self.directory = directory
    }

    func load() throws -> [Session] {
        do {
            return try JSONDecoder().decode([Session].self, from: Data(contentsOf: file))
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
    }

    func enqueue(_ session: Session) throws -> [Session] {
        var pending = try load()
        guard !pending.contains(where: { $0.id == session.id }) else { return pending }
        pending.append(session)
        try replace(pending)
        return pending
    }

    func remove(_ session: Session) throws -> [Session] {
        let pending = try load().filter { $0.id != session.id }
        try replace(pending)
        return pending
    }

    private func replace(_ pending: [Session]) throws {
        var folder = directory
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        let data = try JSONEncoder().encode(pending)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
