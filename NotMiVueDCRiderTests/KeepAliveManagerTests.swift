import Foundation
import XCTest

@testable import NotMiVueDCRider

@MainActor
final class KeepAliveManagerTests: XCTestCase {
    func testDefaultIntervalAndCadenceUpdate() {
        let manager = KeepAliveManager()
        XCTAssertEqual(manager.interval, .fifteenSeconds)
        XCTAssertEqual(manager.interval.seconds, 15)

        manager.updateInterval(.tenSeconds)
        XCTAssertEqual(manager.interval, .tenSeconds)

        manager.updateInterval(.thirtySeconds)
        XCTAssertEqual(manager.interval, .thirtySeconds)
    }

    func testIdleTimeoutRiskTriggeredAfter120SecondsWithoutAck() {
        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)
        let nowBox = LockedBox(baseDate)

        let manager = KeepAliveManager(
            interval: .fifteenSeconds,
            nowProvider: { nowBox.value },
            sleepProvider: { _ in try await Task.sleep(for: .seconds(3600)) }
        )

        var riskEvents: [(Bool, TimeInterval)] = []
        manager.start(
            initialAckDate: baseDate,
            pingHandler: { 0.02 },
            onTimeoutRiskChanged: { isRisk, elapsed in
                riskEvents.append((isRisk, elapsed))
            }
        )

        // At 110s (< 120s), still safe before 180s camera auto-off
        nowBox.value = baseDate.addingTimeInterval(110)
        manager.evaluateHealth(at: nowBox.value)
        XCTAssertFalse(manager.isIdleTimeoutRisk)

        // At 125s (> 120s), Idle Timeout Risk triggers
        nowBox.value = baseDate.addingTimeInterval(125)
        manager.evaluateHealth(at: nowBox.value)
        XCTAssertTrue(manager.isIdleTimeoutRisk)
        XCTAssertEqual(riskEvents.last?.0, true)

        manager.stop()
    }

    func testConsecutiveFailuresTriggerIdleTimeoutRiskAndSuccessRecovers() async {
        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)
        let shouldFailBox = LockedBox(true)

        let manager = KeepAliveManager(
            interval: .fifteenSeconds,
            nowProvider: { baseDate },
            sleepProvider: { _ in try await Task.sleep(for: .seconds(3600)) }
        )

        manager.start(
            initialAckDate: baseDate,
            pingHandler: {
                if shouldFailBox.value {
                    throw DashcamServiceError.timeout
                }
                return 0.015
            }
        )

        _ = await manager.performSinglePing()
        XCTAssertEqual(manager.consecutiveFailures, 1)
        XCTAssertFalse(manager.isIdleTimeoutRisk)

        _ = await manager.performSinglePing()
        XCTAssertEqual(manager.consecutiveFailures, 2)
        XCTAssertTrue(manager.isIdleTimeoutRisk)

        shouldFailBox.value = false
        let recovered = await manager.performSinglePing()
        XCTAssertTrue(recovered)
        XCTAssertEqual(manager.consecutiveFailures, 0)
        XCTAssertFalse(manager.isIdleTimeoutRisk)

        manager.stop()
    }

    func testRecentPingLogsRecordSuccessFailureAndCapAt20Entries() async {
        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)
        let nowBox = LockedBox(baseDate)
        let shouldFailBox = LockedBox(false)

        let manager = KeepAliveManager(
            interval: .fifteenSeconds,
            nowProvider: { nowBox.value },
            sleepProvider: { _ in try await Task.sleep(for: .seconds(3600)) }
        )

        manager.start(
            initialAckDate: baseDate,
            pingHandler: {
                if shouldFailBox.value {
                    throw DashcamServiceError.timeout
                }
                return 0.025
            }
        )

        for step in 1...25 {
            nowBox.value = baseDate.addingTimeInterval(TimeInterval(step * 15))
            shouldFailBox.value = (step % 5 == 0)
            _ = await manager.performSinglePing()
        }

        XCTAssertEqual(manager.recentPingLogs.count, KeepAliveManager.maxRecentPingLogs)
        // Step 25 was a failure (25 % 5 == 0), so newest log at index 0 must be a failure.
        XCTAssertEqual(manager.recentPingLogs.first?.succeeded, false)
        XCTAssertNil(manager.recentPingLogs.first?.roundTripMs)
        XCTAssertTrue(manager.recentPingLogs.first?.summary.hasPrefix("Failed:") == true)
        XCTAssertEqual(manager.recentPingLogs.first?.timestamp, baseDate.addingTimeInterval(25 * 15))

        // Step 24 succeeded with 25 ms RTT.
        XCTAssertEqual(manager.recentPingLogs[1].succeeded, true)
        XCTAssertEqual(manager.recentPingLogs[1].roundTripMs, 25)
        XCTAssertEqual(manager.recentPingLogs[1].summary, "OK (25 ms)")

        // Oldest retained entry should be step 6 (25 - 20 + 1 = 6).
        XCTAssertEqual(manager.recentPingLogs.last?.timestamp, baseDate.addingTimeInterval(6 * 15))
        XCTAssertTrue(manager.diagnosticReportSummary.contains("Recent:"))

        manager.stop()
    }
}

private final class LockedBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: Value

    init(_ value: Value) {
        self.storage = value
    }

    var value: Value {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            storage = newValue
        }
    }
}
