// From ios-app, run swiftc LifespanArduino/LifespanArduino/Sync/{Session,PendingSessionStore}.swift Tests/SessionQueueTests.swift -o /tmp/test-queue && /tmp/test-queue
import Foundation

@main
struct SessionQueueTests {
    static func main() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let device = UUID()
        let packet = Data([0,0,1,0, 0,0,1,30, 0,0,0,26])
        let first = Session(packet: packet, device: device)!
        precondition(first.start == 256 && first.stop == 286 && first.steps == 26)
        precondition(Session(packet: packet, device: device) == first)
        precondition(Session(packet: packet, device: UUID())?.id != first.id)
        precondition(Session(packet: packet.dropLast(), device: device) == nil)
        precondition(Session(packet: Data([0xff]), device: device) == nil)
        precondition(Session(packet: Data([0,0,1,0, 0,0,0,1, 0,0,0,1]), device: device) == nil)

        let queue = PendingSessionStore(directory: directory)
        let initial = try queue.load()
        precondition(initial.isEmpty)
        _ = try queue.enqueue(first)
        let restored = PendingSessionStore(directory: directory)
        let replay = try restored.enqueue(first)
        precondition(replay == [first])
        let second = Session(packet: Data([0,0,2,0, 0,0,2,10, 0,0,0,5]), device: device)!
        _ = try restored.enqueue(second)
        let afterSave = try queue.remove(first)
        precondition(afterSave == [second])
        let afterRetry = try queue.remove(first)
        precondition(afterRetry == [second])
        let file = directory.appending(path: "pending.json")
        try Data([0xff]).write(to: file)
        do {
            _ = try queue.enqueue(first)
            preconditionFailure("Corrupt queue was overwritten")
        } catch is DecodingError {}
        print("Session and persistence tests passed")
    }
}
