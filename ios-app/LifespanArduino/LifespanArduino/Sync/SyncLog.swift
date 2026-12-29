import Foundation

/// Bounded local diagnostics. Keep identifiers, packet contents and health values out.
@MainActor
enum SyncLog {
    private static let file = URL.cachesDirectory.appending(path: "sync-events.log")
    private static var events = (try? String(contentsOf: file, encoding: .utf8))?
        .split(separator: "\n").suffix(100).map(String.init) ?? []

    static func record(_ event: String) {
        events.append("\(Date.now.ISO8601Format()) \(event)")
        if events.count > 100 { events.removeFirst(events.count - 100) }
        let bytes = Data(events.joined(separator: "\n").utf8)
        // Diagnostics are best effort and must never block acknowledgement on failure.
        try? bytes.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
