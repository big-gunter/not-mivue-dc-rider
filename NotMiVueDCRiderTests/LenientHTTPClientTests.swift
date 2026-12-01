import Foundation
import Network
import XCTest

@testable import NotMiVueDCRider

final class LenientHTTPClientTests: XCTestCase {
    func testGetWithMalformedHeaderOverLoopbackNWConnection() async throws {
        let capturedRequest = LockedDataBox()
        let server = try await LoopbackTCPServer.start { connection, requestData in
            capturedRequest.append(requestData)
            let rawResponse = [
                "HTTP/1.1 200 OK",
                "Content-type: text/plain",
                "writing settings to Flash",
                "Content-Length: 5",
                "Connection: close",
                "",
                "0\nOK\n"
            ].joined(separator: "\r\n")
            connection.send(content: Data(rawResponse.utf8), completion: .contentProcessed { _ in
                connection.cancel()
            })
        }
        defer { server.stop() }

        let client = LenientHTTPClient()
        let response = try await client.get(
            host: "127.0.0.1",
            port: server.port,
            pathAndQuery: "/cgi-bin/Config.cgi?action=set&property=VideoRes&value=2K30fps",
            timeout: 3.0
        )

        XCTAssertEqual(response.statusCode, 200)
        XCTAssertTrue(response.rawHeaderLines.contains("writing settings to Flash"))
        XCTAssertEqual(String(data: response.body, encoding: .utf8), "0\nOK\n")

        let requestText = String(data: capturedRequest.data, encoding: .utf8) ?? ""
        XCTAssertTrue(requestText.contains("User-Agent: RiderCam/1.0"))
        XCTAssertTrue(requestText.contains("User-Agent: \(LenientHTTPClient.defaultUserAgent)"))
    }

    func testProbeHeadAndPrefixCancelsEndlessStreamOverLoopbackNWConnection() async throws {
        let server = try await LoopbackTCPServer.start { connection, _ in
            let headers = [
                "HTTP/1.1 200 OK",
                "Content-Type: multipart/x-mixed-replace; boundary=frame",
                "",
                ""
            ].joined(separator: "\r\n")
            let prefixChunk = Data(repeating: 0xAB, count: 1024)
            var payload = Data(headers.utf8)
            payload.append(prefixChunk)

            // Intentionally keep connection open without Content-Length to simulate endless MJPEG stream
            connection.send(content: payload, completion: .contentProcessed { _ in })
        }
        defer { server.stop() }

        let client = LenientHTTPClient()
        let response = try await client.probeHeadAndPrefix(
            host: "127.0.0.1",
            port: server.port,
            pathAndQuery: "/cgi-bin/liveMJPEG",
            maxBodyBytes: 256,
            timeout: 3.0
        )

        XCTAssertEqual(response.statusCode, 200)
        XCTAssertEqual(response.body.count, 256)
    }

    func testDownloadToFileStreamsBytesOverLoopbackNWConnection() async throws {
        let expectedPayload = Data((0..<4096).map { UInt8($0 % 251) })
        let server = try await LoopbackTCPServer.start { connection, _ in
            let headers = [
                "HTTP/1.1 200 OK",
                "Content-Type: application/octet-stream",
                "Content-Length: \(expectedPayload.count)",
                "Connection: close",
                "",
                ""
            ].joined(separator: "\r\n")
            var response = Data(headers.utf8)
            response.append(expectedPayload)
            connection.send(content: response, completion: .contentProcessed { _ in
                connection.cancel()
            })
        }
        defer { server.stop() }

        let destURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("loopback_dl_\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: destURL) }

        let progressBox = LockedDoubleBox()
        let client = LenientHTTPClient()
        let head = try await client.downloadToFile(
            target: HTTPRequestTarget(
                host: "127.0.0.1",
                port: server.port,
                pathAndQuery: "/mnt/mmc/Normal/F/FILE.mp4",
                timeout: 3.0
            ),
            destinationURL: destURL
        ) { fraction, _ in
            progressBox.value = fraction
        }

        XCTAssertEqual(head.statusCode, 200)
        XCTAssertEqual(progressBox.value, 1.0, accuracy: 0.001)
        let saved = try Data(contentsOf: destURL)
        XCTAssertEqual(saved, expectedPayload)
    }

    func testRTSPProbeEndpointOverLoopbackAndFastRefusedOnClosedPort() async throws {
        let server = try await LoopbackTCPServer.start { connection, requestData in
            let requestText = String(data: requestData, encoding: .utf8) ?? ""
            if requestText.contains("OPTIONS") {
                let optionsResp = "RTSP/1.0 200 OK\r\nCSeq: 1\r\nPublic: OPTIONS, DESCRIBE\r\n\r\n"
                connection.send(content: Data(optionsResp.utf8), completion: .contentProcessed { _ in
                    connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { describeData, _, _, _ in
                        let describeText = String(data: describeData ?? Data(), encoding: .utf8) ?? ""
                        if describeText.contains("DESCRIBE") {
                            let describeResp = "RTSP/1.0 404 Not Found\r\nCSeq: 2\r\n\r\n"
                            connection.send(content: Data(describeResp.utf8), completion: .contentProcessed { _ in
                                connection.cancel()
                            })
                        }
                    }
                })
            }
        }

        let rtspResult = await RTSPProbeClient.probeEndpoint(
            host: "127.0.0.1",
            port: server.port,
            path: "/liveRTSP/av1",
            timeout: 3.0
        )
        XCTAssertEqual(rtspResult.statusCode, 404)

        let closedPort = server.port
        server.stop()

        let start = ContinuousClock.now
        let refusedResult = await RTSPProbeClient.probeEndpoint(
            host: "127.0.0.1",
            port: closedPort,
            path: "/liveRTSP/av1",
            timeout: 5.0
        )
        let elapsed = ContinuousClock.now - start
        XCTAssertNil(refusedResult.statusCode)
        XCTAssertEqual(refusedResult.errorDescription, "Port 554 Closed")
        XCTAssertLessThan(elapsed.components.seconds, 2)
    }
}

private final class LoopbackTCPServer: @unchecked Sendable {
    let port: UInt16
    private let listener: NWListener
    private let queue = DispatchQueue(label: "org.notmivue.tests.loopback.\(UUID().uuidString)")

    private init(listener: NWListener, port: UInt16) {
        self.listener = listener
        self.port = port
    }

    static func start(
        onRequest: @escaping @Sendable (NWConnection, Data) -> Void
    ) async throws -> LoopbackTCPServer {
        let listener = try NWListener(using: .tcp, on: .any)
        let queue = DispatchQueue(label: "org.notmivue.tests.listener.\(UUID().uuidString)")

        let assignedPort: UInt16 = try await withCheckedThrowingContinuation { continuation in
            let resumeOnce = OnceContinuationGate<UInt16>(continuation)

            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if let port = listener.port?.rawValue {
                        resumeOnce.resume(returning: port)
                    }
                case .failed(let error):
                    resumeOnce.resume(throwing: error)
                default:
                    break
                }
            }

            listener.newConnectionHandler = { connection in
                connection.start(queue: queue)
                connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, _, _ in
                    onRequest(connection, data ?? Data())
                }
            }
            listener.start(queue: queue)
        }

        return LoopbackTCPServer(listener: listener, port: assignedPort)
    }

    func stop() {
        listener.cancel()
    }
}

private final class OnceContinuationGate<T: Sendable>: @unchecked Sendable {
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

private final class LockedDataBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = Data()

    var data: Data {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func append(_ chunk: Data) {
        lock.lock()
        defer { lock.unlock() }
        storage.append(chunk)
    }
}

private final class LockedDoubleBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: Double = 0

    var value: Double {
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
