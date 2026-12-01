import Foundation
import Network

/// Executes non-destructive TCP port 554 RTSP `OPTIONS` + `DESCRIBE` discovery checks.
enum RTSPProbeClient {
    static let candidatePaths: [String] = [
        "/liveRTSP/av1",
        "/liveRTSP/av2",
        "/liveRTSP/av3",
        "/liveRTSP/av4",
        "/liveRTSP/av5",
        "/liveRTSP/av6",
        "/liveRTSP/av7",
        "/liveRTSP/av8",
        "/liveRTSP/v1",
        "/liveRTSP/v2",
        "/liveRTSP/front",
        "/liveRTSP/rear",
        "/live0",
        "/live1"
    ]

    static func probeEndpoint(
        host: String,
        port: UInt16 = 554,
        path: String,
        timeout: TimeInterval = 2.0
    ) async -> ProbeEndpointResult {
        let rtspURL = "rtsp://\(host):\(port)\(path)"
        let timestamp = Date()
        let start = ContinuousClock.now

        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            return makeErrorResult(path: path, urlString: rtspURL, summary: "Invalid Port", latencyMs: 0, timestamp: timestamp)
        }

        do {
            let optionsReq = buildRTSPRequest(method: "OPTIONS", urlString: rtspURL, cseq: 1, acceptSDP: false)
            let describeReq = buildRTSPRequest(method: "DESCRIBE", urlString: rtspURL, cseq: 2, acceptSDP: true)
            let rawText = try await performRTSPExchange(
                host: host,
                port: nwPort,
                optionsData: optionsReq,
                describeData: describeReq,
                timeout: timeout
            )
            let latencyMs = elapsedMs(since: start)
            let statusCode = parseRTSPStatusCode(from: rawText)
            let sanitized = PrivacySanitizer.sanitize(rawText).trimmingCharacters(in: .whitespacesAndNewlines)
            let limit = sanitized.contains("v=0") ? 1200 : 400
            let snippet = String(sanitized.prefix(limit))

            let classification: HTTPClassification? = statusCode.map { code in
                HTTPClassification(
                    statusCode: code,
                    payloadKind: .plainText,
                    isCapabilityUnsupported: code == 404 || code == 454,
                    summaryLabel: code == 200 ? "RTSP 200 OK" : "RTSP \(code)",
                    typedError: code >= 400 ? .httpError(statusCode: code) : nil
                )
            }

            return ProbeEndpointResult(
                id: UUID(),
                name: "RTSP \(path)",
                path: path,
                urlString: rtspURL,
                statusCode: statusCode,
                classification: classification,
                errorDescription: statusCode == nil ? "Unrecognized RTSP Response" : nil,
                latencyMs: latencyMs,
                sanitizedHeaders: [:],
                sanitizedSnippet: snippet,
                timestamp: timestamp
            )
        } catch {
            let reason = (error as? DashcamServiceError) == .timeout ? "Timeout" : "Port 554 Closed"
            return makeErrorResult(
                path: path,
                urlString: rtspURL,
                summary: reason,
                latencyMs: elapsedMs(since: start),
                timestamp: timestamp
            )
        }
    }

    static func buildRTSPRequest(
        method: String,
        urlString: String,
        cseq: Int,
        acceptSDP: Bool
    ) -> Data {
        var lines = [
            "\(method) \(urlString) RTSP/1.0",
            "CSeq: \(cseq)",
            "User-Agent: RiderCam/1.0"
        ]
        if acceptSDP {
            lines.append("Accept: application/sdp")
        }
        lines.append("")
        lines.append("")
        return Data(lines.joined(separator: "\r\n").utf8)
    }

    static func parseRTSPStatusCode(from responseText: String) -> Int? {
        let normalized = responseText.replacingOccurrences(of: "\r\n", with: "\n")
        let blocks = normalized.components(separatedBy: "\n\n")

        var statusCodes: [Int] = []
        for block in blocks {
            let lines = block.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            guard let statusLine = lines.first(where: { $0.uppercased().hasPrefix("RTSP/") }) else {
                continue
            }
            let parts = statusLine.split(separator: " ", omittingEmptySubsequences: true)
            guard parts.count >= 2, let code = Int(parts[1]) else {
                continue
            }
            let isDescribeCSeq = lines.contains {
                $0.lowercased().replacingOccurrences(of: " ", with: "") == "cseq:2"
            }
            if isDescribeCSeq {
                return code
            }
            statusCodes.append(code)
        }
        return statusCodes.last
    }

    private static func performRTSPExchange(
        host: String,
        port: NWEndpoint.Port,
        optionsData: Data,
        describeData: Data,
        timeout: TimeInterval
    ) async throws -> String {
        let connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: .tcp)
        let queue = DispatchQueue(label: "org.notmivue.rtspprobe.\(UUID().uuidString)")

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let driver = RTSPProbeDriver(
                    connection: connection,
                    queue: queue,
                    optionsData: optionsData,
                    describeData: describeData,
                    timeout: timeout,
                    continuation: continuation
                )
                driver.start()
            }
        } onCancel: {
            connection.cancel()
        }
    }

    private static func makeErrorResult(
        path: String,
        urlString: String,
        summary: String,
        latencyMs: Int,
        timestamp: Date
    ) -> ProbeEndpointResult {
        ProbeEndpointResult(
            id: UUID(),
            name: "RTSP \(path)",
            path: path,
            urlString: urlString,
            statusCode: nil,
            classification: nil,
            errorDescription: summary,
            latencyMs: latencyMs,
            sanitizedHeaders: [:],
            sanitizedSnippet: "",
            timestamp: timestamp
        )
    }

    private static func elapsedMs(since start: ContinuousClock.Instant) -> Int {
        let elapsed = ContinuousClock.now - start
        let ms = Int(elapsed.components.seconds * 1_000) + Int(elapsed.components.attoseconds / 1_000_000_000_000_000)
        return max(1, ms)
    }
}

private final class RTSPProbeDriver: @unchecked Sendable {
    private let connection: NWConnection
    private let queue: DispatchQueue
    private let optionsData: Data
    private let describeData: Data
    private let timeout: TimeInterval

    private let lock = NSLock()
    private var retainedSelf: RTSPProbeDriver?
    private var continuation: CheckedContinuation<String, Error>?
    private var timeoutItem: DispatchWorkItem?
    private var accumulated = Data()
    private var sentDescribe = false

    init(
        connection: NWConnection,
        queue: DispatchQueue,
        optionsData: Data,
        describeData: Data,
        timeout: TimeInterval,
        continuation: CheckedContinuation<String, Error>
    ) {
        self.connection = connection
        self.queue = queue
        self.optionsData = optionsData
        self.describeData = describeData
        self.timeout = timeout
        self.continuation = continuation
    }

    func start() {
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if !self.accumulated.isEmpty, let text = String(data: self.accumulated, encoding: .utf8) {
                self.finish(with: .success(text))
            } else {
                self.finish(with: .failure(DashcamServiceError.timeout))
            }
        }
        lock.lock()
        retainedSelf = self
        timeoutItem = item
        lock.unlock()
        queue.asyncAfter(deadline: .now() + timeout, execute: item)

        connection.stateUpdateHandler = { [weak self] state in
            self?.handleState(state)
        }
        connection.start(queue: queue)
    }

    private func handleState(_ state: NWConnection.State) {
        switch state {
        case .ready:
            connection.send(content: optionsData, completion: .contentProcessed { [weak self] error in
                if let error {
                    self?.finish(with: .failure(error))
                } else {
                    self?.readLoop()
                }
            })
        case .waiting(let error):
            if case .posix(let code) = error,
               code == .ECONNREFUSED || code == .ENETUNREACH || code == .EHOSTUNREACH {
                finish(with: .failure(DashcamServiceError.networkUnreachable))
            }
        case .failed(let error):
            finish(with: .failure(error))
        case .cancelled:
            finish(with: .failure(DashcamServiceError.cancelled))
        default:
            break
        }
    }

    private func readLoop() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                self.accumulated.append(data)
            }

            if !self.sentDescribe, self.hasCompleteHeaderBlock(in: self.accumulated) {
                self.sentDescribe = true
                self.connection.send(content: self.describeData, completion: .contentProcessed { [weak self] sendErr in
                    if sendErr != nil, let text = String(data: self?.accumulated ?? Data(), encoding: .utf8) {
                        self?.finish(with: .success(text))
                    } else {
                        self?.readLoop()
                    }
                })
                return
            }

            if isComplete || error != nil {
                let text = String(data: self.accumulated, encoding: .utf8) ?? ""
                if !text.isEmpty {
                    self.finish(with: .success(text))
                } else {
                    self.finish(with: .failure(error ?? DashcamServiceError.networkUnreachable))
                }
                return
            }

            if self.sentDescribe,
               self.isDescribeResponseComplete(in: self.accumulated),
               let text = String(data: self.accumulated, encoding: .utf8) {
                self.finish(with: .success(text))
                return
            }

            self.readLoop()
        }
    }

    private func hasCompleteHeaderBlock(in data: Data) -> Bool {
        LenientHTTPClient.findHeaderBodySplit(in: data) != nil
    }

    private func isDescribeResponseComplete(in data: Data) -> Bool {
        guard let text = String(data: data, encoding: .utf8) else { return false }
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        guard let cseq2Range = normalized.range(of: "CSeq: 2", options: .caseInsensitive) else {
            return false
        }
        guard let headerEnd = normalized.range(of: "\n\n", range: cseq2Range.lowerBound..<normalized.endIndex) else {
            return false
        }

        let headerBlock = String(normalized[cseq2Range.lowerBound..<headerEnd.lowerBound])
        let contentLength = headerBlock
            .components(separatedBy: "\n")
            .compactMap { line -> Int? in
                let parts = line.split(separator: ":", maxSplits: 1)
                guard parts.count == 2,
                      parts[0].trimmingCharacters(in: .whitespaces).lowercased() == "content-length" else {
                    return nil
                }
                return Int(parts[1].trimmingCharacters(in: .whitespaces))
            }
            .first ?? 0

        if contentLength <= 0 {
            return true
        }
        let bodyBytesCount = normalized[headerEnd.upperBound...].utf8.count
        return bodyBytesCount >= contentLength
    }

    private func finish(with result: Result<String, Error>) {
        lock.lock()
        guard let cont = continuation else {
            lock.unlock()
            return
        }
        continuation = nil
        let item = timeoutItem
        timeoutItem = nil
        retainedSelf = nil
        lock.unlock()

        item?.cancel()
        connection.stateUpdateHandler = nil
        connection.cancel()
        cont.resume(with: result)
    }
}
