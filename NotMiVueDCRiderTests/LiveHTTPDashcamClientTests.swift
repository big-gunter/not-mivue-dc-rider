import Foundation
import XCTest

@testable import NotMiVueDCRider

final class LiveHTTPDashcamClientTests: XCTestCase {
    func testHandshakeKeepAliveAndDisconnect() async throws {
        let mockTransport = makeMockTransport()
        let client = LiveHTTPDashcamClient(httpClient: mockTransport)

        let info = try await client.connect(gatewayIP: "192.168.0.1")
        XCTAssertEqual(info.model, "MiVue Rider DC")
        XCTAssertEqual(info.firmwareVersion, "VO07.08.11.BA1WD.26")
        XCTAssertEqual(info.isRecording, false)

        let pathsAfterConnect = await mockTransport.recordedPaths
        XCTAssertTrue(pathsAfterConnect.contains { $0.contains("property=broadcast") })

        let rttTick1 = try await client.sendKeepAlive()
        XCTAssertGreaterThan(rttTick1, 0)
        let latestAfterTick1 = await client.latestRecordingState
        XCTAssertEqual(latestAfterTick1, true)

        let pathsAfterTick1 = await mockTransport.recordedPaths
        XCTAssertTrue(pathsAfterTick1.contains { $0.contains("property=status") })
        XCTAssertTrue(pathsAfterTick1.contains { $0.contains("property=Camera.Preview.MJPEG.status.record") })
        // Broadcast was only sent once during connect(), not on tick 1.
        XCTAssertEqual(pathsAfterTick1.filter { $0.contains("property=broadcast") }.count, 1)

        let rttTick2 = try await client.sendKeepAlive()
        XCTAssertGreaterThan(rttTick2, 0)
        let pathsAfterTick2 = await mockTransport.recordedPaths
        // Every 2nd tick also sends broadcast (so now 2 total: 1 on connect + 1 on tick 2).
        XCTAssertEqual(pathsAfterTick2.filter { $0.contains("property=broadcast") }.count, 2)

        await client.disconnect()
        let recordedPaths = await mockTransport.recordedPaths
        XCTAssertTrue(recordedPaths.contains { $0.contains("property=AppExit&value=YES") })
    }

    func testConnectSucceedsWhenBroadcastReturns404AndFallsBackOnURLSessionCannotParse() async throws {
        let mockTransport = MockHTTPTransportClient { path in
            if path.contains("property=broadcast") {
                return LenientHTTPResponse(
                    head: LenientHTTPResponseHead(statusCode: 404, reasonPhrase: "Not Found", headers: [:], rawHeaderLines: []),
                    body: Data("404 Not Found".utf8)
                )
            }
            return Self.routeMockPath(path)
        }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FailingCannotParseURLProtocol.self]
        let fallbackSession = URLSession(configuration: config)

        let client = LiveHTTPDashcamClient(httpClient: mockTransport, keepAliveSession: fallbackSession)
        let info = try await client.connect(gatewayIP: "192.168.0.1")
        XCTAssertEqual(info.model, "MiVue Rider DC")

        _ = try await client.sendKeepAlive()
        let recordedPaths = await mockTransport.recordedPaths
        XCTAssertTrue(recordedPaths.contains { $0.contains("property=broadcast") })
        XCTAssertTrue(recordedPaths.contains { $0.contains("property=status") })
        XCTAssertTrue(recordedPaths.contains { $0.contains("property=Camera.Preview.MJPEG.status.record") })
    }

    func testPaginatedMediaListingAndDownloadToFiles() async throws {
        let mockTransport = makeMockTransport()
        let client = LiveHTTPDashcamClient(httpClient: mockTransport)
        _ = try await client.connect(gatewayIP: "192.168.0.1")

        let media = try await client.fetchMediaList()
        // 16 from page 0 + 1 new from page 16 (duplicate stripped) + 1 from reardir = 18
        XCTAssertEqual(media.count, 18)
        XCTAssertEqual(media.filter { $0.channel == .rear }.count, 1)

        let tempBase = FileManager.default.temporaryDirectory
            .appendingPathComponent("LiveClientTests_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempBase) }
        let storage = FilesStorageService(
            baseDocumentsURL: tempBase.appendingPathComponent("Documents", isDirectory: true),
            stagingDirectoryURL: tempBase.appendingPathComponent("Staging", isDirectory: true)
        )
        let targetItem = media[0]
        let stagedURL = try storage.createStagingFileURL(for: targetItem.id)
        try await client.downloadMedia(targetItem, to: stagedURL) { _, _ in }
        let finalURL = try storage.commitStagedFile(at: stagedURL, for: targetItem)
        XCTAssertTrue(FileManager.default.fileExists(atPath: finalURL.path))
    }

    func testSettings703FallbackClockSyncAndRecordToggle() async throws {
        let mockTransport = makeMockTransport()
        let client = LiveHTTPDashcamClient(httpClient: mockTransport)
        _ = try await client.connect(gatewayIP: "192.168.0.1")

        let updated = try await client.updateSetting("VideoRes", value: "2K30fps")
        XCTAssertEqual(updated.kind, .picker(options: ["FHD60fps", "2K30fps"], selected: "2K30fps"))

        try await client.syncClock(to: Date(timeIntervalSince1970: 1_796_114_535))
        let recAfterToggle = try await client.toggleRecording()
        XCTAssertEqual(recAfterToggle, true)
    }

    private func makeMockTransport() -> MockHTTPTransportClient {
        MockHTTPTransportClient { path in
            Self.routeMockPath(path)
        }
    }

    private static func routeMockPath(_ path: String) -> LenientHTTPResponse {
        if path.contains("property=Vendor.DeviceInfo.*") {
            return okResponse("""
            0
            OK
            Vendor.DeviceInfo.Model=MiVue Rider DC
            Vendor.DeviceInfo.Version.Firmware=VO07.08.11.BA1WD.26
            Vendor.DeviceInfo.Platform=AIT
            Camera.Preview.MJPEG.status.record=Standby
            Camera.Menu.VideoRes=FHD60fps
            Camera.Menu.List.VideoRes=FHD60fps,2K30fps
            """)
        }
        if path.contains("property=status") {
            return okResponse("0\nOK\n")
        }
        if path.contains("action=dir&property=Video") && path.contains("from=0") {
            return xmlPageResponse(count: 16, prefix: "F", startIndex: 0)
        }
        if path.contains("action=dir&property=Video") && path.contains("from=16") {
            return xmlResponse(paths: ["/mnt/mmc/Normal/F/FILE_F_00.mp4", "/mnt/mmc/Normal/F/FILE_F_16.mp4"])
        }
        if path.contains("action=reardir&property=Video") && path.contains("from=0") {
            return xmlResponse(paths: ["/mnt/mmc/Normal/R/FILE_R_00.mp4"])
        }
        if path.contains("action=set&property=VideoRes") {
            return okResponse("703\nUnknown CGI-PARAM: Property\n")
        }
        if path.contains("action=set&property=Camera.Menu.VideoRes") {
            let head = LenientHTTPResponseHead(
                statusCode: 200,
                reasonPhrase: "OK",
                headers: ["Content-type": "text/plain"],
                rawHeaderLines: ["Content-type: text/plain", "writing settings to Flash"]
            )
            return LenientHTTPResponse(head: head, body: Data("0\nOK\n".utf8))
        }
        if path.contains("property=Camera.Preview.MJPEG.status.record") {
            return okResponse("0\nOK\nCamera.Preview.MJPEG.status.record=Recording\n")
        }
        if path.contains("action=set&property=TimeSettings")
            || path.contains("action=set&property=Video&value=record")
            || path.contains("action=set&property=AppExit&value=YES") {
            return okResponse("0\nOK\n")
        }
        return okResponse("703\nUnknown CGI-PARAM: Property\n")
    }

    private static func okResponse(_ body: String) -> LenientHTTPResponse {
        LenientHTTPResponse(
            head: LenientHTTPResponseHead(statusCode: 200, reasonPhrase: "OK", headers: [:], rawHeaderLines: []),
            body: Data(body.utf8)
        )
    }

    private static func xmlPageResponse(count: Int, prefix: String, startIndex: Int) -> LenientHTTPResponse {
        let paths = (0..<count).map { idx in
            String(format: "/mnt/mmc/Normal/\(prefix)/FILE_\(prefix)_%02d.mp4", startIndex + idx)
        }
        return xmlResponse(paths: paths)
    }

    private static func xmlResponse(paths: [String]) -> LenientHTTPResponse {
        let entries = paths.map { path in
            """
            <file>
               <name>\(path)</name>
               <format>mp4</format>
               <size>1024</size>
               <attr>RW</attr>
               <time>2026-12-01 16:51:12</time>
            </file>
            """
        }.joined(separator: "\n")
        let xml = "<?xml version=\"1.0\" encoding=\"UTF-8\" ?>\n<Normal>\n\(entries)\n</Normal>"
        return okResponse(xml)
    }
}

private actor MockHTTPTransportClient: HTTPTransportClient {
    private let responder: @Sendable (String) -> LenientHTTPResponse
    private(set) var recordedPaths: [String] = []

    init(responder: @escaping @Sendable (String) -> LenientHTTPResponse) {
        self.responder = responder
    }

    func get(
        host: String,
        port: UInt16,
        pathAndQuery: String,
        timeout: TimeInterval
    ) async throws -> LenientHTTPResponse {
        recordedPaths.append(pathAndQuery)
        return responder(pathAndQuery)
    }

    func downloadToFile(
        target: HTTPRequestTarget,
        destinationURL: URL,
        progress: @escaping @Sendable (Double, Double) -> Void
    ) async throws -> LenientHTTPResponseHead {
        recordedPaths.append(target.pathAndQuery)
        try Data("synthetic-ait-mp4-stream".utf8).write(to: destinationURL, options: .atomic)
        progress(1.0, 5_000_000)
        return LenientHTTPResponseHead(statusCode: 200, reasonPhrase: "OK", headers: [:], rawHeaderLines: [])
    }
}

private final class FailingCannotParseURLProtocol: URLProtocol, @unchecked Sendable {
    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        client?.urlProtocol(self, didFailWithError: URLError(.cannotParseResponse))
    }

    override func stopLoading() {}
}
