import SwiftUI
import CoreBluetooth

struct SyncView: View {
    @Environment(SyncCoordinator.self) private var sync
    private var bluetooth: BluetoothManager { sync.bluetooth }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label(bluetooth.status, systemImage: "antenna.radiowaves.left.and.right")
                        .accessibilityIdentifier("syncStatus")
                    if let result = bluetooth.lastCheck, !bluetooth.busy {
                        Text(result).font(.footnote).foregroundStyle(.secondary)
                    }
                    if let selected = bluetooth.selected {
                        LabeledContent("TreadSpan", value: String(selected.uuidString.prefix(8)))
                    }
                    Toggle("Automatic Sync", isOn: Binding(
                        get: { bluetooth.automatic || bluetooth.enabling },
                        set: { enabled in
                            if enabled { start(automatic: true) }
                            else { bluetooth.stop() }
                        }
                    ))
                    .disabled(sync.requestingAccess || (bluetooth.busy && !bluetooth.automatic && !bluetooth.enabling))

                    Button(bluetooth.busy ? "Syncing…" : "Sync Now", systemImage: "arrow.triangle.2.circlepath") {
                        start(automatic: bluetooth.automatic)
                    }
                    .disabled(sync.requestingAccess || bluetooth.busy)
                    if bluetooth.selected != nil {
                        Button("Forget Device", role: .destructive) { bluetooth.stop(forget: true) }
                    }
                } footer: {
                    if bluetooth.enabling {
                        Text("Select your TreadSpan below to finish setting up Automatic Sync.")
                    } else {
                        Text("With updated firmware, completed walks sync even when your phone is locked. Leave Bluetooth on and reopen TreadSpan after force-quitting.")
                    }
                }

                if !bluetooth.candidates.isEmpty {
                    Section("Choose your device") {
                        ForEach(bluetooth.candidates, id: \.identifier) { device in
                            Button {
                                bluetooth.select(device)
                            } label: {
                                LabeledContent(device.name ?? "TreadSpan", value: String(device.identifier.uuidString.prefix(8)))
                            }
                        }
                    }
                }

                Section("Apple Health") {
                    if let message = sync.healthMessage { Text(message).foregroundStyle(.secondary) }
                    LabeledContent("Waiting for Apple Health", value: sync.pending.count.formatted())
                    if let date = sync.lastSync {
                        LabeledContent("Last saved") { Text(date, format: .dateTime.month().day().hour().minute()) }
                    }
                    if let total = sync.todayTotal {
                        LabeledContent("Steps today", value: total.formatted())
                    }
                }

                if !sync.recent.isEmpty {
                    Section("Recent walks") {
                        ForEach(sync.recent) { session in
                            let pending = sync.pending.contains { $0.id == session.id }
                            LabeledContent {
                                Text("\(session.steps) steps")
                            } label: {
                                Label {
                                    Text(Date(timeIntervalSince1970: TimeInterval(session.start)),
                                         format: .dateTime.month().day().hour().minute())
                                } icon: {
                                    Image(systemName: pending ? "clock" : "checkmark.circle.fill")
                                        .foregroundStyle(pending ? Color.secondary : Color.green)
                                        .accessibilityLabel(pending ? "Pending" : "Saved")
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("TreadSpan")
        }
    }

    private func start(automatic: Bool) {
        Task { await sync.sync(automatically: automatic) }
    }
}
