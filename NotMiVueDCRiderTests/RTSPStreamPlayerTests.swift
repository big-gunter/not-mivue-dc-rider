import CoreMedia
import Foundation
import Network
import XCTest

@testable import NotMiVueDCRider

final class RTSPStreamPlayerTests: XCTestCase {
    // Verified 1280x720 H.264 Baseline SPS & PPS returning noErr from CMVideoFormatDescriptionCreateFromH264ParameterSets
    private static let sampleSPSBase64 = "Z0IAH5WoFAFuQA=="
    private static let samplePPSBase64 = "aM48gA=="

    func testParseLIVE555SessionDescriptionWithSpropAndTrackControl() throws {
        let sdp = """
        v=0
        o=- 1700000000 1 IN IP4 192.168.0.1
        s=ww live test
        i=LIVE555 Streaming Media v2016.08
        t=0 0
        a=control:*
        m=video 0 RTP/AVP 96
        c=IN IP4 0.0.0.0
        b=AS:8000
        a=rtpmap:96 H264/90000
        a=fmtp:96 packetization-mode=1;profile-level-id=420029;\
        sprop-parameter-sets=\(Self.sampleSPSBase64),\(Self.samplePPSBase64)
        a=control:track1
        """

        let contentBase = URL(string: "rtsp://192.168.0.1/liveRTSP/av4/")!
        let fallbackURL = URL(string: "rtsp://192.168.0.1:554/liveRTSP/av4")!
        let parsed = try XCTUnwrap(
            RTSPSessionDescriptionParser.parse(sdp: sdp, contentBase: contentBase, fallbackURL: fallbackURL)
        )

        XCTAssertEqual(parsed.payloadType, 96)
        XCTAssertEqual(parsed.sessionName, "ww live test")
        XCTAssertEqual(parsed.controlURL.absoluteString, "rtsp://192.168.0.1/liveRTSP/av4/track1")
        XCTAssertEqual(parsed.sps, Data(base64Encoded: Self.sampleSPSBase64))
        XCTAssertEqual(parsed.pps, Data(base64Encoded: Self.samplePPSBase64))
    }

    func testH264DepacketizerSingleNALUSTAPAFUAAndDimensions() throws {
        let sps = try XCTUnwrap(Data(base64Encoded: Self.sampleSPSBase64))
        let pps = try XCTUnwrap(Data(base64Encoded: Self.samplePPSBase64))
        let depacketizer = H264RTPDepacketizer(sps: sps, pps: pps, payloadType: 96)

        XCTAssertNotNil(depacketizer.formatDescription)
        let dims = try XCTUnwrap(depacketizer.videoDimensions)
        XCTAssertEqual(dims.width, 1280)
        XCTAssertEqual(dims.height, 720)

        // 1. Single NAL unit (IDR type 5)
        let singlePacket = makeRTPPacket(seq: 1, timestamp: 90_000, payload: Data([0x65, 0x88, 0x84, 0x21]))
        let singleSamples = depacketizer.processRTPPacket(singlePacket)
        XCTAssertEqual(singleSamples.count, 1)

        // 2. STAP-A (type 24) containing two P-slices (type 1)
        var stapPayload = Data([0x78]) // F=0, NRI=3, Type=24
        let nalA = Data([0x41, 0x9A, 0x01])
        let nalB = Data([0x41, 0x9B, 0x02])
        stapPayload.append(contentsOf: [0x00, UInt8(nalA.count)])
        stapPayload.append(nalA)
        stapPayload.append(contentsOf: [0x00, UInt8(nalB.count)])
        stapPayload.append(nalB)
        let stapSamples = depacketizer.processRTPPacket(
            makeRTPPacket(seq: 2, timestamp: 93_000, payload: stapPayload)
        )
        XCTAssertEqual(stapSamples.count, 2)

        // 3. FU-A (type 28) fragmented IDR across 3 packets
        let fuStart = Data([0x7C, 0x85, 0x11, 0x22]) // S=1, E=0, Type=5
        let fuMid = Data([0x7C, 0x05, 0x33, 0x44])   // S=0, E=0, Type=5
        let fuEnd = Data([0x7C, 0x45, 0x55, 0x66])   // S=0, E=1, Type=5
        XCTAssertEqual(depacketizer.processRTPPacket(makeRTPPacket(seq: 3, timestamp: 96_000, payload: fuStart)).count, 0)
        XCTAssertEqual(depacketizer.processRTPPacket(makeRTPPacket(seq: 4, timestamp: 96_000, payload: fuMid)).count, 0)
        let fuEndSamples = depacketizer.processRTPPacket(makeRTPPacket(seq: 5, timestamp: 96_000, payload: fuEnd))
        XCTAssertEqual(fuEndSamples.count, 1)

        // Verify reassembled AVCC length + payload (4-byte len + 0x65 + 6 bytes = 7 NAL bytes)
        let blockBuffer = try XCTUnwrap(CMSampleBufferGetDataBuffer(fuEndSamples[0]))
        var totalLen = 0
        var ptr: UnsafeMutablePointer<CChar>?
        CMBlockBufferGetDataPointer(
            blockBuffer,
            atOffset: 0,
            lengthAtOffsetOut: nil,
            totalLengthOut: &totalLen,
            dataPointerOut: &ptr
        )
        XCTAssertEqual(totalLen, 11)

        // 4. Incomplete FU-A discarded on sequence gap
        XCTAssertEqual(depacketizer.processRTPPacket(makeRTPPacket(seq: 6, timestamp: 99_000, payload: fuStart)).count, 0)
        XCTAssertEqual(depacketizer.processRTPPacket(makeRTPPacket(seq: 8, timestamp: 99_000, payload: fuEnd)).count, 0)
    }

    func testInterleavedFrameParserDemuxesBinaryAndASCII() {
        var parser = RTSPInterleavedFrameParser()
        let rtspOK = Data("RTSP/1.0 200 OK\r\nCSeq: 5\r\n\r\n".utf8)
        let rtpPayload = Data([0x80, 0x60, 0x00, 0x01, 0xAA, 0xBB])
        var interleavedFrame = Data([0x24, 0x00, 0x00, UInt8(rtpPayload.count)])
        interleavedFrame.append(rtpPayload)

        var combined = Data()
        combined.append(rtspOK)
        combined.append(interleavedFrame)

        // Feed in two fragmented chunks
        let splitIdx = combined.count / 2
        let firstHalf = parser.append(combined.prefix(splitIdx))
        let secondHalf = parser.append(combined.dropFirst(splitIdx))
        let allMessages = firstHalf + secondHalf

        XCTAssertEqual(allMessages.count, 2)
        if case .rtspResponse(let code, _, _) = allMessages[0] {
            XCTAssertEqual(code, 200)
        } else {
            XCTFail("Expected RTSP 200 response first")
        }
        if case .interleaved(let channel, let payload) = allMessages[1] {
            XCTAssertEqual(channel, 0)
            XCTAssertEqual(payload, rtpPayload)
        } else {
            XCTFail("Expected interleaved RTP packet second")
        }
    }

    func testInterleavedFrameParserHandlesMultipleConsecutiveRTSPResponsesAndRTPPackets() {
        var parser = RTSPInterleavedFrameParser()
        let sdp = "v=0\r\ns=ww live\r\n"
        let optionsResp = Data("RTSP/1.0 200 OK\r\nCSeq: 1\r\n\r\n".utf8)
        let describeResp = Data(
            "RTSP/1.0 200 OK\r\nCSeq: 2\r\nContent-Length: \(sdp.utf8.count)\r\n\r\n\(sdp)".utf8
        )
        let rtp1 = Data([0x80, 0x60, 0x00, 0x01])
        let frame1 = Data([0x24, 0x00, 0x00, UInt8(rtp1.count)]) + rtp1
        let setupResp = Data("RTSP/1.0 200 OK\r\nCSeq: 3\r\nSession: 123\r\n\r\n".utf8)
        let rtcp1 = Data([0x80, 0xC8, 0x00, 0x01])
        let frame2 = Data([0x24, 0x01, 0x00, UInt8(rtcp1.count)]) + rtcp1
        let playResp = Data("RTSP/1.0 200 OK\r\nCSeq: 4\r\n\r\n".utf8)
        let rtp2 = Data([0x80, 0x60, 0x00, 0x02, 0x65])
        let frame3 = Data([0x24, 0x00, 0x00, UInt8(rtp2.count)]) + rtp2

        let stream = optionsResp + describeResp + frame1 + setupResp + frame2 + playResp + frame3
        let messages = parser.append(stream)

        XCTAssertEqual(messages.count, 7)
        XCTAssertEqual(messages[0], .rtspResponse(statusCode: 200, headers: ["CSeq": "1"], body: Data()))
        XCTAssertEqual(
            messages[1],
            .rtspResponse(statusCode: 200, headers: ["CSeq": "2", "Content-Length": "\(sdp.utf8.count)"], body: Data(sdp.utf8))
        )
        XCTAssertEqual(messages[2], .interleaved(channel: 0, payload: rtp1))
        XCTAssertEqual(messages[3], .rtspResponse(statusCode: 200, headers: ["CSeq": "3", "Session": "123"], body: Data()))
        XCTAssertEqual(messages[4], .interleaved(channel: 1, payload: rtcp1))
        XCTAssertEqual(messages[5], .rtspResponse(statusCode: 200, headers: ["CSeq": "4"], body: Data()))
        XCTAssertEqual(messages[6], .interleaved(channel: 0, payload: rtp2))

        // Verify feeding a non-zero startIndex Data slice works cleanly
        var slicedChunk = Data([0x00, 0x00]) + Data("RTSP/1.0 200 OK\r\nCSeq: 5\r\n\r\n".utf8)
        slicedChunk.removeFirst(2)
        XCTAssertGreaterThan(slicedChunk.startIndex, 0)
        let slicedMessages = parser.append(slicedChunk)
        XCTAssertEqual(slicedMessages, [.rtspResponse(statusCode: 200, headers: ["CSeq": "5"], body: Data())])
    }

    func testRTSPConnectionDriverHandshakeAndFrameStreamingOverLoopback() async throws {
        let spsB64 = Self.sampleSPSBase64
        let ppsB64 = Self.samplePPSBase64
        let idrRTP = makeRTPPacket(seq: 10, timestamp: 90_000, payload: Data([0x65, 0x88, 0x84, 0x21]))
        var framedRTP = Data([0x24, 0x00, 0x00, UInt8(idrRTP.count)])
        framedRTP.append(idrRTP)

        let server = try await LoopbackRTSPServer.start(sdpBody: """
        v=0
        s=ww live test
        m=video 0 RTP/AVP 96
        a=rtpmap:96 H264/90000
        a=fmtp:96 packetization-mode=1;sprop-parameter-sets=\(spsB64),\(ppsB64)
        a=control:track1
        """, interleavedPacket: framedRTP)
        defer { server.stop() }

        let streamURL = URL(string: "rtsp://127.0.0.1:\(server.port)/liveRTSP/av4")!
        let sampleExpectation = expectation(description: "Decoded H.264 CMSampleBuffer emitted")
        let playingExpectation = expectation(description: "Entered playing state")
        let receivedSampleCount = LockedCounter()

        let driver = RTSPConnectionDriver(
            url: streamURL,
            sampleRenderer: nil,
            onSampleBuffer: { _ in
                if receivedSampleCount.increment() == 1 {
                    sampleExpectation.fulfill()
                }
            },
            onStateChange: { state in
                if state.isPlaying {
                    playingExpectation.fulfill()
                }
            }
        )
        driver.start()
        defer { driver.stop() }

        await fulfillment(of: [playingExpectation, sampleExpectation], timeout: 4.0)
        XCTAssertGreaterThanOrEqual(receivedSampleCount.value, 1)
    }

    private func makeRTPPacket(seq: UInt16, timestamp: UInt32, payload: Data) -> Data {
        var packet = Data([
            0x80, 0x60,
            UInt8((seq >> 8) & 0xFF), UInt8(seq & 0xFF),
            UInt8((timestamp >> 24) & 0xFF),
            UInt8((timestamp >> 16) & 0xFF),
            UInt8((timestamp >> 8) & 0xFF),
            UInt8(timestamp & 0xFF),
            0x12, 0x34, 0x56, 0x78
        ])
        packet.append(payload)
        return packet
    }
}

private final class LoopbackRTSPServer: @unchecked Sendable {
    let port: UInt16
    private let listener: NWListener

    private init(listener: NWListener, port: UInt16) {
        self.listener = listener
        self.port = port
    }

    static func start(sdpBody: String, interleavedPacket: Data) async throws -> LoopbackRTSPServer {
        let listener = try NWListener(using: .tcp, on: .any)
        let queue = DispatchQueue(label: "org.notmivue.tests.rtspserver.\(UUID().uuidString)")

        let assignedPort: UInt16 = try await withCheckedThrowingContinuation { continuation in
            let resumeGate = RTSPTestResumeGate<UInt16>(continuation)

            listener.stateUpdateHandler = { state in
                if case .ready = state, let port = listener.port?.rawValue {
                    resumeGate.resume(returning: port)
                } else if case .failed(let error) = state {
                    resumeGate.resume(throwing: error)
                }
            }

            listener.newConnectionHandler = { connection in
                connection.start(queue: queue)
                Self.handleClient(connection: connection, sdpBody: sdpBody, interleavedPacket: interleavedPacket)
            }
            listener.start(queue: queue)
        }

        return LoopbackRTSPServer(listener: listener, port: assignedPort)
    }

    func stop() {
        listener.cancel()
    }

    private static func handleClient(connection: NWConnection, sdpBody: String, interleavedPacket: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, isComplete, error in
            guard let data, !data.isEmpty, error == nil else {
                if isComplete { connection.cancel() }
                return
            }
            let text = String(data: data, encoding: .utf8) ?? ""
            let cseq = extractCSeq(from: text)

            if text.hasPrefix("OPTIONS") {
                sendText(
                    "RTSP/1.0 200 OK\r\nCSeq: \(cseq)\r\nPublic: OPTIONS, DESCRIBE, SETUP, PLAY, TEARDOWN\r\n\r\n",
                    on: connection
                )
            } else if text.hasPrefix("DESCRIBE") {
                let sdpData = Data(sdpBody.utf8)
                let headers = [
                    "RTSP/1.0 200 OK",
                    "CSeq: \(cseq)",
                    "Content-Type: application/sdp",
                    "Content-Length: \(sdpData.count)",
                    "",
                    ""
                ].joined(separator: "\r\n")
                var payload = Data(headers.utf8)
                payload.append(sdpData)
                connection.send(content: payload, completion: .contentProcessed { _ in })
            } else if text.hasPrefix("SETUP") {
                let setupResp = [
                    "RTSP/1.0 200 OK",
                    "CSeq: \(cseq)",
                    "Transport: RTP/AVP/TCP;unicast;interleaved=0-1",
                    "Session: ABC123;timeout=60",
                    "",
                    ""
                ].joined(separator: "\r\n")
                sendText(setupResp, on: connection)
            } else if text.hasPrefix("PLAY") {
                let playResp = "RTSP/1.0 200 OK\r\nCSeq: \(cseq)\r\nSession: ABC123\r\n\r\n"
                var payload = Data(playResp.utf8)
                payload.append(interleavedPacket)
                connection.send(content: payload, completion: .contentProcessed { _ in })
            } else if text.hasPrefix("TEARDOWN") {
                sendText("RTSP/1.0 200 OK\r\nCSeq: \(cseq)\r\n\r\n", on: connection)
                connection.cancel()
                return
            }

            handleClient(connection: connection, sdpBody: sdpBody, interleavedPacket: interleavedPacket)
        }
    }

    private static func sendText(_ text: String, on connection: NWConnection) {
        connection.send(content: Data(text.utf8), completion: .contentProcessed { _ in })
    }

    private static func extractCSeq(from text: String) -> String {
        for line in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        where line.lowercased().hasPrefix("cseq:") {
            return line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        }
        return "1"
    }
}

private final class RTSPTestResumeGate<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Error>?

    init(_ continuation: CheckedContinuation<T, Error>) {
        self.continuation = continuation
    }

    func resume(returning value: T) {
        lock.lock()
        let cont = continuation
        continuation = nil
        lock.unlock()
        cont?.resume(returning: value)
    }

    func resume(throwing error: Error) {
        lock.lock()
        let cont = continuation
        continuation = nil
        lock.unlock()
        cont?.resume(throwing: error)
    }
}

private final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    func increment() -> Int {
        lock.lock()
        defer { lock.unlock() }
        count += 1
        return count
    }
}
