import Foundation
import CryptoKit

struct Session: Codable, Identifiable, Equatable {
    let id: String
    let start: UInt32
    let stop: UInt32
    let steps: UInt32

    init?(packet: Data, device: UUID) {
        guard packet.count == 12 else { return nil }
        func field(_ offset: Int) -> UInt32 {
            packet.dropFirst(offset).prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        }
        start = field(0)
        stop = field(4)
        steps = field(8)
        guard start > 0, stop >= start, steps <= 50_000 else { return nil }

        // Replayed packets must have the same HealthKit identity, even after relaunch.
        let key = Data(device.uuidString.utf8) + packet
        id = "treadspan." + Data(SHA256.hash(data: key)).base64EncodedString()
    }
}
