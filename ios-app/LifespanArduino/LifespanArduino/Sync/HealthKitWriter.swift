import Foundation
import HealthKit

struct HealthKitWriter {
    private let store = HKHealthStore()
    private let steps = HKQuantityType(.stepCount)

    var authorized: Bool {
        HKHealthStore.isHealthDataAvailable() && store.authorizationStatus(for: steps) == .sharingAuthorized
    }

    func requestAccess() async throws -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        try await store.requestAuthorization(toShare: [steps], read: [steps])
        return authorized
    }

    func save(_ session: Session) async throws {
        let sample = HKQuantitySample(
            type: steps,
            quantity: HKQuantity(unit: .count(), doubleValue: Double(session.steps)),
            start: Date(timeIntervalSince1970: TimeInterval(session.start)),
            end: Date(timeIntervalSince1970: TimeInterval(session.stop)),
            metadata: [HKMetadataKeySyncIdentifier: session.id, HKMetadataKeySyncVersion: 1]
        )
        try await store.save(sample)
    }

    func todayTotal() async throws -> Int {
        let now = Date.now
        let predicate = HKQuery.predicateForSamples(
            withStart: Calendar.current.startOfDay(for: now), end: now, options: .strictStartDate
        )
        let query = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: steps, predicate: predicate), options: .cumulativeSum
        )
        let result = try await query.result(for: store)
        return Int(result?.sumQuantity()?.doubleValue(for: .count()) ?? 0)
    }
}
