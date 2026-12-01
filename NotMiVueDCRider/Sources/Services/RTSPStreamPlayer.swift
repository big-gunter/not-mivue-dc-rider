import AVFoundation
import CoreMedia
import Foundation
import Network
import Observation

/// Observable playback state of a live RTSP-over-TCP stream.
enum RTSPPlaybackState: Equatable, Sendable {
    case idle
    case connecting
    case playing(width: Int, height: Int)
    case failed(String)

    var isPlaying: Bool {
        if case .playing = self { return true }
        return false
    }
}

/// Demuxed item emitted by `RTSPInterleavedFrameParser`.
enum RTSPDemuxedMessage: Equatable, Sendable {
    case rtspResponse(statusCode: Int, headers: [String: String], body: Data)
    case interleaved(channel: UInt8, payload: Data)
}

/// Stateful parser that demuxes RTSP ASCII responses and `$` (0x24) interleaved RTP/RTCP binary packets.
struct RTSPInterleavedFrameParser {
    private var buffer = Data()

    mutating func append(_ chunk: Data) -> [RTSPDemuxedMessage] {
        guard !chunk.isEmpty else { return [] }
        buffer.append(chunk)

        var messages: [RTSPDemuxedMessage] = []
        while !buffer.isEmpty {
            // Skip stray CRLF keep-alive padding between packets/responses
            while buffer.first == 0x0D || buffer.first == 0x0A {
                buffer.removeFirst()
            }
            guard let firstByte = buffer.first else { break }

            if firstByte == 0x24 {
                guard let packet = tryPopInterleavedPacket() else { break }
                messages.append(packet)
            } else if let rtspResponse = tryPopRTSPResponse() {
                messages.append(rtspResponse)
            } else {
                // Wait for more bytes if it looks like a partial "RTSP/" prefix, otherwise resync to next '$' or "RTSP/"
                if buffer.count < 5,
                   let prefixStr = String(data: buffer, encoding: .utf8),
                   "RTSP/".hasPrefix(prefixStr) {
                    break
                }
                if !resyncBuffer() {
                    break
                }
            }
        }
        if buffer.startIndex > 8_192 {
            buffer = Data(buffer)
        }
        return messages
    }

    private mutating func tryPopInterleavedPacket() -> RTSPDemuxedMessage? {
        guard buffer.count >= 4 else { return nil }
        let start = buffer.startIndex
        let channel = buffer[start + 1]
        let length = (Int(buffer[start + 2]) << 8) | Int(buffer[start + 3])
        let totalBytes = 4 + length
        guard buffer.count >= totalBytes else { return nil }

        let payload = buffer.subdata(in: (start + 4)..<(start + totalBytes))
        buffer.removeFirst(totalBytes)
        return .interleaved(channel: channel, payload: payload)
    }

    private mutating func tryPopRTSPResponse() -> RTSPDemuxedMessage? {
        let rtspPrefix = Data("RTSP/".utf8)
        guard buffer.starts(with: rtspPrefix) else { return nil }
        guard let split = LenientHTTPClient.findHeaderBodySplit(in: buffer) else { return nil }

        let start = buffer.startIndex
        let headerAndSeparatorCount = split.bodyStartIndex - start
        let headerData = buffer.subdata(in: start..<split.headerEndIndex)
        guard let headerText = String(data: headerData, encoding: .utf8)
            ?? String(data: headerData, encoding: .isoLatin1) else {
            buffer.removeFirst(headerAndSeparatorCount)
            return nil
        }

        let lines = headerText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .filter { !$0.isEmpty }
        guard let statusLine = lines.first else {
            buffer.removeFirst(headerAndSeparatorCount)
            return nil
        }
        let statusParts = statusLine.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
        guard statusParts.count >= 2, let statusCode = Int(statusParts[1]) else {
            buffer.removeFirst(headerAndSeparatorCount)
            return nil
        }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
                let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                headers[key] = value
            }
        }

        let contentLength = headers.first { $0.key.lowercased() == "content-length" }
            .flatMap { Int($0.value.trimmingCharacters(in: .whitespaces)) } ?? 0

        let bodyByteCount = max(0, contentLength)
        let totalMessageBytes = headerAndSeparatorCount + bodyByteCount
        guard buffer.count >= totalMessageBytes else { return nil }

        let body = bodyByteCount > 0
            ? buffer.subdata(in: split.bodyStartIndex..<(split.bodyStartIndex + bodyByteCount))
            : Data()
        buffer.removeFirst(totalMessageBytes)
        return .rtspResponse(statusCode: statusCode, headers: headers, body: body)
    }

    private mutating func resyncBuffer() -> Bool {
        let dollarRange = buffer.range(of: Data([0x24]))
        let rtspRange = buffer.range(of: Data("RTSP/".utf8))

        let nextOffset: Int?
        switch (dollarRange, rtspRange) {
        case (let dRange?, let rRange?):
            nextOffset = min(dRange.lowerBound, rRange.lowerBound)
        case (let dRange?, nil):
            nextOffset = dRange.lowerBound
        case (nil, let rRange?):
            nextOffset = rRange.lowerBound
        case (nil, nil):
            buffer.removeAll(keepingCapacity: false)
            return false
        }

        if let nextOffset, nextOffset > buffer.startIndex {
            buffer.removeFirst(nextOffset - buffer.startIndex)
            return true
        }
        return false
    }
}

/// Main-actor observable controller driving an `AVSampleBufferDisplayLayer` from a pure-Swift RTSP-over-TCP stream.
@MainActor
@Observable
final class RTSPStreamPlayer {
    private(set) var state: RTSPPlaybackState = .idle
    private(set) var activeURL: URL?
    private(set) var videoAspectRatio: CGFloat?

    private weak var displayLayer: AVSampleBufferDisplayLayer?
    private weak var sampleRenderer: AVSampleBufferVideoRenderer?
    private var driver: RTSPConnectionDriver?

    func attachDisplayLayer(_ layer: AVSampleBufferDisplayLayer) {
        displayLayer = layer
        let renderer = layer.sampleBufferRenderer
        sampleRenderer = renderer
        driver?.updateSampleRenderer(renderer)
    }

    func start(url: URL) {
        if activeURL == url, driver != nil {
            switch state {
            case .connecting, .playing:
                return
            case .idle, .failed:
                break
            }
        }

        stop()
        activeURL = url
        state = .connecting

        let newDriver = RTSPConnectionDriver(
            url: url,
            sampleRenderer: sampleRenderer,
            onStateChange: { [weak self] newState in
                Task { @MainActor [weak self] in
                    self?.applyDriverState(newState)
                }
            }
        )
        driver = newDriver
        newDriver.start()
    }

    func retry() {
        guard let url = activeURL else { return }
        stop()
        start(url: url)
    }

    func stop() {
        driver?.stop()
        driver = nil
        displayLayer?.sampleBufferRenderer.flush(removingDisplayedImage: true)
        if state != .idle {
            state = .idle
        }
    }

    private func applyDriverState(_ newState: RTSPPlaybackState) {
        state = newState
        if case .playing(let width, let height) = newState, width > 0, height > 0 {
            videoAspectRatio = CGFloat(width) / CGFloat(height)
        }
    }
}
