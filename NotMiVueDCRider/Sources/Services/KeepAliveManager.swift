import Foundation
import Observation

/// Schedules periodic keep-alive heartbeats (< 180s camera auto-off) and detects Idle Timeout Risk (> 120s).
@MainActor
@Observable
final class KeepAliveManager {
    /// Camera powers off Wi-Fi at 180s; warn at > 120s so rider has a 60-second safety margin.
    static let idleWarningThresholdSeconds: TimeInterval = 120
    static let cameraAutoOffSeconds: TimeInterval = 180

    var interval: KeepAliveInterval
    private(set) var isRunning = false
    private(set) var lastAckDate: Date?
    private(set) var consecutiveFailures = 0
    private(set) var lastRoundTripMs: Int?
    private(set) var isIdleTimeoutRisk = false
    private(set) var tickCount = 0

    private var heartbeatTask: Task<Void, Never>?
    private var pingHandler: (@Sendable () async throws -> TimeInterval)?
    private var onTimeoutRiskChanged: (@MainActor (Bool, TimeInterval) -> Void)?
    private let nowProvider: @Sendable () -> Date
    private let sleepProvider: @Sendable (TimeInterval) async throws -> Void

    init(
        interval: KeepAliveInterval = .fifteenSeconds,
        nowProvider: @escaping @Sendable () -> Date = { Date() },
        sleepProvider: @escaping @Sendable (TimeInterval) async throws -> Void = { seconds in
            try await Task.sleep(for: .seconds(seconds))
        }
    ) {
        self.interval = interval
        self.nowProvider = nowProvider
        self.sleepProvider = sleepProvider
    }

    var secondsSinceLastAck: TimeInterval {
        guard let lastAckDate else { return 0 }
        return max(0, nowProvider().timeIntervalSince(lastAckDate))
    }

    var statusSummary: String {
        if !isRunning {
            return "Inactive"
        }
        let ackAge = Int(secondsSinceLastAck.rounded())
        if isIdleTimeoutRisk {
            return "Idle Timeout Risk (\(interval.label) • Last OK \(ackAge)s ago)"
        }
        return "Active (\(interval.label) • Last OK \(ackAge)s ago)"
    }

    func start(
        initialAckDate: Date? = nil,
        pingHandler: @escaping @Sendable () async throws -> TimeInterval,
        onTimeoutRiskChanged: (@MainActor (Bool, TimeInterval) -> Void)? = nil
    ) {
        stop()
        self.pingHandler = pingHandler
        self.onTimeoutRiskChanged = onTimeoutRiskChanged
        self.lastAckDate = initialAckDate ?? nowProvider()
        self.consecutiveFailures = 0
        self.isIdleTimeoutRisk = false
        self.isRunning = true

        heartbeatTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                do {
                    try await self.sleepProvider(self.interval.seconds)
                } catch {
                    break
                }
                if Task.isCancelled { break }
                await self.performSinglePing()
            }
        }
    }

    func updateInterval(_ newInterval: KeepAliveInterval) {
        guard interval != newInterval else { return }
        interval = newInterval
        if isRunning, let pingHandler {
            start(
                initialAckDate: lastAckDate,
                pingHandler: pingHandler,
                onTimeoutRiskChanged: onTimeoutRiskChanged
            )
        }
    }

    func stop() {
        heartbeatTask?.cancel()
        heartbeatTask = nil
        isRunning = false
        consecutiveFailures = 0
        isIdleTimeoutRisk = false
    }

    /// Executes one heartbeat probe immediately and updates Idle Timeout Risk state.
    @discardableResult
    func performSinglePing() async -> Bool {
        guard let pingHandler else { return false }
        tickCount += 1

        do {
            let rttSeconds = try await pingHandler()
            lastAckDate = nowProvider()
            consecutiveFailures = 0
            lastRoundTripMs = max(1, Int((rttSeconds * 1_000).rounded()))
            evaluateHealth(at: nowProvider())
            return true
        } catch {
            consecutiveFailures += 1
            evaluateHealth(at: nowProvider())
            return false
        }
    }

    /// Evaluates whether consecutive failures or > 120s since last ACK triggers Idle Timeout Risk.
    func evaluateHealth(at now: Date) {
        let elapsed = lastAckDate.map { now.timeIntervalSince($0) } ?? 0
        let shouldWarn = consecutiveFailures >= 2 || elapsed > Self.idleWarningThresholdSeconds
        if shouldWarn != isIdleTimeoutRisk {
            isIdleTimeoutRisk = shouldWarn
            onTimeoutRiskChanged?(shouldWarn, elapsed)
        } else if shouldWarn {
            onTimeoutRiskChanged?(true, elapsed)
        }
    }
}
