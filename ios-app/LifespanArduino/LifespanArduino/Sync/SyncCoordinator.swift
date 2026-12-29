import SwiftUI

@MainActor
@Observable
final class SyncCoordinator {
    let bluetooth = BluetoothManager()
    private let queue = PendingSessionStore()
    private let health = HealthKitWriter()
    private var saving = false
    private(set) var pending: [Session] = []
    private(set) var recent: [Session] = []
    private(set) var healthMessage: String?
    private(set) var todayTotal: Int?
    private(set) var lastSync = UserDefaults.standard.object(forKey: "lastHealthSync") as? Date
    private(set) var requestingAccess = false

    init() {
        bluetooth.receive = { [weak self] session in
            guard let self else { return false }
            do {
                pending = try queue.enqueue(session)
                recent.removeAll { $0.id == session.id }
                recent.insert(session, at: 0)
                recent = Array(recent.prefix(10))
                flush()
                return true
            } catch {
                healthMessage = "Couldn’t store this session. It remains on the device."
                return false
            }
        }
        retryPending()
    }

    func sync(automatically: Bool) async {
        guard !requestingAccess else { return }
        requestingAccess = true
        defer { requestingAccess = false }
        do {
            guard try await health.requestAccess() else {
                healthMessage = "Allow TreadSpan to write steps in Apple Health, then try again."
                return
            }
            healthMessage = nil
            retryPending()
            bluetooth.start(automatically: automatically)
        } catch {
            healthMessage = "Couldn’t request Health access. Try again when the phone is unlocked."
        }
    }

    func retryPending() {
        do {
            pending = try queue.load()
            flush()
        } catch {
            healthMessage = "Pending sessions are unavailable. Unlock the phone and retry."
        }
    }

    private func flush() {
        guard !saving, !pending.isEmpty else { return }
        guard health.authorized else {
            healthMessage = "Pending sessions need permission to write steps to Apple Health."
            return
        }
        saving = true
        Task {
            defer { saving = false }
            do {
                while let session = pending.first {
                    try await health.save(session)
                    // An incoming BLE packet can append to the queue during the await.
                    pending = try queue.remove(session)
                    lastSync = .now
                    UserDefaults.standard.set(lastSync, forKey: "lastHealthSync")
                }
                healthMessage = nil
                // Don't hold the writer busy while the independent read is suspended.
                if UIApplication.shared.applicationState == .active {
                    Task { await refreshTotal() }
                }
            } catch {
                healthMessage = "Session saved on this phone. Apple Health sync will retry."
            }
        }
    }

    func refreshTotal() async {
        guard health.authorized else { return }
        // HealthKit reads may be unavailable while the phone is locked.
        todayTotal = try? await health.todayTotal()
    }
}
