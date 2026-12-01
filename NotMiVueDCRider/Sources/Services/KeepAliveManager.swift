import Foundation
import Observation

/// Single heartbeat ping result recorded by `KeepAliveManager` for hardware diagnostics.
struct KeepAlivePingLogEntry: Identifiable, Equatable, Sendable {
    let id: UUID
    let timestamp: Date
    let succeeded: Bool
    let roundTripMs: Int?
    let summary: String

    init(
        id: UUID = UUID(),
        timestamp: Date,
        succeeded: Bool,
        roundTripMs: Int?,
        summary: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.succeeded = succeeded
        self.roundTripMs = roundTripMs
        self.summary = summary
    }
}

/// Schedules periodic keep-alive heartbeats (< 180s camera auto-off) and detects Idle Timeout Risk (> 120s).
@MainActor
@Observable
final class KeepAliveManager {
    /// Camera powers off Wi-Fi at 180s; warn at > 120s so rider has a 60-second safety margin.
    static let idleWarningThresholdSeconds: TimeInterval = 120
    static let cameraAutoOffSeconds: TimeInterval = 180
    static let maxRecentPingLogs = 20

    var interval: KeepAliveInterval
    private(set) var isRunning = false
    private(set) var lastAckDate: Date?
    private(set) var consecutiveFailures = 0
    private(set) var lastRoundTripMs: Int?
    private(set) var isIdleTimeoutRisk = false
    private(set) var tickCount = 0
    /// Most recent heartbeat logs (newest first, capped at `maxRecentPingLogs`).
    private(set) var recentPingLogs: [KeepAlivePingLogEntry] = []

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

    var diagnosticReportSummary: String {
        guard !recentPingLogs.isEmpty else { return statusSummary }
        let iso = ISO8601DateFormatter()
        let recent = recentPingLogs.prefix(5).map { entry in
            "[\(iso.string(from: entry.timestamp))] \(entry.summary)"
        }.joined(separator: "; ")
        return "\(statusSummary) | Recent: \(recent)"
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
        self.recentPingLogs = []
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
            let now = nowProvider()
            let rttMs = max(1, Int((rttSeconds * 1_000).rounded()))
            lastAckDate = now
            consecutiveFailures = 0
            lastRoundTripMs = rttMs
            appendPingLog(
                KeepAlivePingLogEntry(
                    timestamp: now,
                    succeeded: true,
                    roundTripMs: rttMs,
                    summary: "OK (\(rttMs) ms)"
                )
            )
            evaluateHealth(at: now)
            return true
        } catch {
            let now = nowProvider()
            consecutiveFailures += 1
            let sanitizedError = PrivacySanitizer.sanitize(error.localizedDescription)
            appendPingLog(
                KeepAlivePingLogEntry(
                    timestamp: now,
                    succeeded: false,
                    roundTripMs: nil,
                    summary: "Failed: \(sanitizedError)"
                )
            )
            evaluateHealth(at: now)
            return false
        }
    }

    private func appendPingLog(_ entry: KeepAlivePingLogEntry) {
        recentPingLogs.insert(entry, at: 0)
        if recentPingLogs.count > Self.maxRecentPingLogs {
            recentPingLogs.removeLast(recentPingLogs.count - Self.maxRecentPingLogs)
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
