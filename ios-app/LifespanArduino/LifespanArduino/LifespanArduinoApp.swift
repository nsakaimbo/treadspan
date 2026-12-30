import SwiftUI

// Initialize Core Bluetooth during launch, even if iOS restores the app
// in the background without creating a visible SwiftUI scene.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    let sync = SyncCoordinator()
}

@main
struct LifespanArduinoApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(delegate.sync)
                .onChange(of: phase, initial: true) { _, phase in
                    if phase == .active {
                        delegate.sync.retryPending()
                        Task { await delegate.sync.refreshTotal() }
                    }
                }
        }
    }
}
