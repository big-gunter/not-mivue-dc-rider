import AVFoundation
import CoreMedia
import Foundation
import Network

/// Executes an RTSP-over-TCP (`OPTIONS -> DESCRIBE -> SETUP -> PLAY`) session and feeds H.264 frames to `AVSampleBufferDisplayLayer`.
final class RTSPConnectionDriver: @unchecked Sendable {
    private enum HandshakePhase {
        case options
        case describe
        case setup
        case play
        case streaming
    }

    private let url: URL
    private let queue: DispatchQueue
    private let onStateChange: @Sendable (RTSPPlaybackState) -> Void
    private var onSampleBuffer: (@Sendable (CMSampleBuffer) -> Void)?

    private let lock = NSLock()
    private var retainedSelf: RTSPConnectionDriver?
    private weak var sampleRenderer: AVSampleBufferVideoRenderer?
    private var connection: NWConnection?
    private var isStopped = false

    private var phase: HandshakePhase = .options
    private var cseq = 1
    private var sessionID: String?
    private var keepAliveSeconds: TimeInterval = 20
    private var rtpInterleavedChannel: UInt8 = 0
    private var contentBaseURL: URL?
    private var sessionDescription: RTSPSessionDescription?
    private var depacketizer: H264RTPDepacketizer?
    private var frameParser = RTSPInterleavedFrameParser()
    private var keepAliveTimer: DispatchSourceTimer?
    private var handshakeTimeoutItem: DispatchWorkItem?
    private var reportedPlayingDimensions: (Int, Int)?

    init(
        url: URL,
        sampleRenderer: AVSampleBufferVideoRenderer?,
        onSampleBuffer: (@Sendable (CMSampleBuffer) -> Void)? = nil,
        onStateChange: @escaping @Sendable (RTSPPlaybackState) -> Void
    ) {
        self.url = url
        self.sampleRenderer = sampleRenderer
        self.onSampleBuffer = onSampleBuffer
        self.onStateChange = onStateChange
        self.queue = DispatchQueue(label: "org.notmivue.rtspstream.\(UUID().uuidString)")
    }

    func updateSampleRenderer(_ renderer: AVSampleBufferVideoRenderer) {
        lock.lock()
        sampleRenderer = renderer
        lock.unlock()
    }

    func start() {
        guard let host = url.host,
              let port = NWEndpoint.Port(rawValue: UInt16(url.port ?? 554)) else {
            onStateChange(.failed("Invalid RTSP stream URL"))
            return
        }

        let conn = NWConnection(host: NWEndpoint.Host(host), port: port, using: .tcp)
        lock.lock()
        retainedSelf = self
        connection = conn
        isStopped = false
        lock.unlock()

        scheduleHandshakeTimeout()
        conn.stateUpdateHandler = { [weak self] state in
            self?.handleConnectionState(state)
        }
        conn.start(queue: queue)
    }

    func stop() {
        lock.lock()
        if isStopped {
            lock.unlock()
            return
        }
        isStopped = true
        lock.unlock()

        queue.async { [self] in
            let conn = connection
            connection = nil
            if let currentSession = sessionID, let conn {
                let teardown = buildRTSPRequest(
                    method: "TEARDOWN",
                    targetURL: contentBaseURL ?? url,
                    extraHeaders: ["Session": currentSession]
                )
                conn.send(content: teardown, completion: .contentProcessed { _ in
                    conn.cancel()
                })
            } else {
                conn?.cancel()
            }
            cleanupResources()
        }
    }

    // MARK: - Connection State & IO

    private func scheduleHandshakeTimeout() {
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if self.phase != .streaming {
                self.fail(with: "RTSP stream handshake timed out")
            }
        }
        handshakeTimeoutItem = item
        queue.asyncAfter(deadline: .now() + 8.0, execute: item)
    }

    private func handleConnectionState(_ state: NWConnection.State) {
        switch state {
        case .ready:
            sendOptions()
            receiveLoop()
        case .waiting(let error):
            if case .posix(let code) = error,
               code == .ECONNREFUSED || code == .ENETUNREACH || code == .EHOSTUNREACH {
                fail(with: "RTSP port 554 unreachable")
            }
        case .failed(let error):
            fail(with: "Stream error: \(error.localizedDescription)")
        case .cancelled:
            cleanupResources()
        default:
            break
        }
    }

    private func receiveLoop() {
        lock.lock()
        let activeConn = connection
        let stopped = isStopped
        lock.unlock()
        guard !stopped, let activeConn else { return }

        activeConn.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                let messages = self.frameParser.append(data)
                for msg in messages {
                    self.handleDemuxedMessage(msg)
                }
            }

            if isComplete {
                self.fail(with: "Camera closed live stream")
                return
            }
            if let error {
                self.fail(with: "Stream interrupted: \(error.localizedDescription)")
                return
            }
            self.receiveLoop()
        }
    }

    // MARK: - RTSP State Machine

    private func handleDemuxedMessage(_ message: RTSPDemuxedMessage) {
        switch message {
        case .interleaved(let channel, let payload):
            guard phase == .streaming, channel == rtpInterleavedChannel else { return }
            handleRTPPacket(payload)

        case .rtspResponse(let statusCode, let headers, let body):
            guard statusCode == 200 else {
                if phase != .streaming {
                    fail(with: "RTSP \(statusCode) from camera")
                }
                return
            }
            advanceHandshake(headers: headers, body: body)
        }
    }

    private func advanceHandshake(headers: [String: String], body: Data) {
        switch phase {
        case .options:
            phase = .describe
            sendDescribe()

        case .describe:
            let base = headerValue("Content-Base", in: headers).flatMap { URL(string: $0) }
            contentBaseURL = base ?? url
            let sdpText = String(data: body, encoding: .utf8) ?? ""
            guard let parsedSDP = RTSPSessionDescriptionParser.parse(
                sdp: sdpText,
                contentBase: base,
                fallbackURL: url
            ) else {
                fail(with: "Unsupported SDP format from camera")
                return
            }
            sessionDescription = parsedSDP
            depacketizer = H264RTPDepacketizer(
                sps: parsedSDP.sps,
                pps: parsedSDP.pps,
                payloadType: parsedSDP.payloadType
            )
            phase = .setup
            sendSetup(trackURL: parsedSDP.controlURL)

        case .setup:
            if let sessionHeader = headerValue("Session", in: headers) {
                parseSessionHeader(sessionHeader)
            }
            if let transport = headerValue("Transport", in: headers) {
                parseInterleavedChannel(from: transport)
            }
            phase = .play
            sendPlay()

        case .play:
            phase = .streaming
            handshakeTimeoutItem?.cancel()
            handshakeTimeoutItem = nil
            startKeepAliveTimer()
            if let dims = depacketizer?.videoDimensions {
                reportedPlayingDimensions = (Int(dims.width), Int(dims.height))
                onStateChange(.playing(width: Int(dims.width), height: Int(dims.height)))
            } else {
                reportedPlayingDimensions = (1920, 1080)
                onStateChange(.playing(width: 1920, height: 1080))
            }

        case .streaming:
            break
        }
    }

    private func handleRTPPacket(_ payload: Data) {
        guard let depacketizer else { return }
        let samples = depacketizer.processRTPPacket(payload)
        guard !samples.isEmpty else { return }

        if let dims = depacketizer.videoDimensions {
            let newDims = (Int(dims.width), Int(dims.height))
            if reportedPlayingDimensions?.0 != newDims.0 || reportedPlayingDimensions?.1 != newDims.1 {
                reportedPlayingDimensions = newDims
                onStateChange(.playing(width: newDims.0, height: newDims.1))
            }
        }

        for sample in samples {
            onSampleBuffer?(sample)
            enqueueSampleBuffer(sample)
        }
    }

    private func enqueueSampleBuffer(_ sampleBuffer: CMSampleBuffer) {
        lock.lock()
        let renderer = sampleRenderer
        lock.unlock()
        guard let renderer else { return }

        if renderer.status == .failed || renderer.requiresFlushToResumeDecoding {
            renderer.flush()
        }
        renderer.enqueue(sampleBuffer)
    }

    // MARK: - RTSP Request Senders

    private func sendOptions() {
        send(buildRTSPRequest(method: "OPTIONS", targetURL: url))
    }

    private func sendDescribe() {
        send(buildRTSPRequest(method: "DESCRIBE", targetURL: url, extraHeaders: ["Accept": "application/sdp"]))
    }

    private func sendSetup(trackURL: URL) {
        send(buildRTSPRequest(
            method: "SETUP",
            targetURL: trackURL,
            extraHeaders: ["Transport": "RTP/AVP/TCP;unicast;interleaved=0-1"]
        ))
    }

    private func sendPlay() {
        var headers: [String: String] = ["Range": "npt=0.000-"]
        if let sessionID {
            headers["Session"] = sessionID
        }
        send(buildRTSPRequest(method: "PLAY", targetURL: contentBaseURL ?? url, extraHeaders: headers))
    }

    private func startKeepAliveTimer() {
        keepAliveTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + keepAliveSeconds, repeating: keepAliveSeconds)
        timer.setEventHandler { [weak self] in
            guard let self, self.phase == .streaming else { return }
            var headers: [String: String] = [:]
            if let sessionID = self.sessionID {
                headers["Session"] = sessionID
            }
            self.send(self.buildRTSPRequest(
                method: "GET_PARAMETER",
                targetURL: self.contentBaseURL ?? self.url,
                extraHeaders: headers
            ))
        }
        keepAliveTimer = timer
        timer.resume()
    }

    private func send(_ data: Data) {
        lock.lock()
        let conn = connection
        let stopped = isStopped
        lock.unlock()
        guard !stopped, let conn else { return }

        conn.send(content: data, completion: .contentProcessed { [weak self] error in
            if let error {
                self?.fail(with: "RTSP send error: \(error.localizedDescription)")
            }
        })
    }

    private func buildRTSPRequest(
        method: String,
        targetURL: URL,
        extraHeaders: [String: String] = [:]
    ) -> Data {
        let currentCSeq = cseq
        cseq += 1
        var lines = [
            "\(method) \(targetURL.absoluteString) RTSP/1.0",
            "CSeq: \(currentCSeq)",
            "User-Agent: \(LenientHTTPClient.mimickedUserAgent)"
        ]
        for (key, value) in extraHeaders.sorted(by: { $0.key < $1.key }) {
            lines.append("\(key): \(value)")
        }
        lines.append("")
        lines.append("")
        return Data(lines.joined(separator: "\r\n").utf8)
    }

    // MARK: - Header & Cleanup Helpers

    private func headerValue(_ name: String, in headers: [String: String]) -> String? {
        let lower = name.lowercased()
        return headers.first { $0.key.lowercased() == lower }?.value
    }

    private func parseSessionHeader(_ value: String) {
        let parts = value.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        if let id = parts.first, !id.isEmpty {
            sessionID = id
        }
        for part in parts.dropFirst() where part.lowercased().hasPrefix("timeout=") {
            if let timeoutVal = TimeInterval(part.dropFirst("timeout=".count)), timeoutVal > 4 {
                keepAliveSeconds = min(25, max(8, timeoutVal * 0.5))
            }
        }
    }

    private func parseInterleavedChannel(from transport: String) {
        guard let range = transport.range(of: "interleaved=", options: .caseInsensitive) else { return }
        let after = transport[range.upperBound...]
        let token = after.split(separator: ";", maxSplits: 1).first.map(String.init) ?? ""
        if let rtpStr = token.split(separator: "-").first, let ch = UInt8(rtpStr) {
            rtpInterleavedChannel = ch
        }
    }

    private func fail(with message: String) {
        lock.lock()
        if isStopped {
            lock.unlock()
            return
        }
        isStopped = true
        let conn = connection
        connection = nil
        lock.unlock()

        conn?.stateUpdateHandler = nil
        conn?.cancel()
        cleanupResources()
        onStateChange(.failed(message))
    }

    private func cleanupResources() {
        handshakeTimeoutItem?.cancel()
        handshakeTimeoutItem = nil
        keepAliveTimer?.cancel()
        keepAliveTimer = nil

        lock.lock()
        retainedSelf = nil
        lock.unlock()
    }
}
