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

        let rtt = try await client.sendKeepAlive()
        XCTAssertGreaterThan(rtt, 0)

        await client.disconnect()
        let recordedPaths = await mockTransport.recordedPaths
        XCTAssertTrue(recordedPaths.contains { $0.contains("property=AppExit&value=YES") })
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
