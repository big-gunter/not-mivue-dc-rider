import Foundation
import XCTest

@testable import NotMiVueDCRider

final class ProtocolProbeServiceTests: XCTestCase {
    func testPrivacySanitizerRedactsSensitiveFields() {
        let raw = """
        SSID=MiVue_98A7BC
        password="mySecretWifiPass"
        serial=SN1234567890
        mac=AA:BB:CC:DD:EE:FF
        lat=-33.8688,lon=151.2093
        $GPRMC,084215.00,A,3352.1234,S,15112.5678,E,42.0,180.0,011226,,,A*7F
        file=20261201_084215_EF.mp4
        """

        let clean = PrivacySanitizer.sanitize(raw)

        XCTAssertFalse(clean.contains("MiVue_98A7BC"))
        XCTAssertTrue(clean.contains("MiVue_[REDACTED]"))
        XCTAssertFalse(clean.contains("mySecretWifiPass"))
        XCTAssertFalse(clean.contains("SN1234567890"))
        XCTAssertFalse(clean.contains("AA:BB:CC:DD:EE:FF"))
        XCTAssertFalse(clean.contains("-33.8688"))
        XCTAssertFalse(clean.contains("151.2093"))
        XCTAssertFalse(clean.contains("$GPRMC"))
        XCTAssertFalse(clean.contains("20261201_084215_EF.mp4"))
        XCTAssertTrue(clean.contains("[MEDIA_FILE].mp4"))
    }

    func testPrivacySanitizerRedactsQuotedAndNumericJSON() {
        let json = """
        {"ssid":"MiVue_XYZ123","serial":"ABC999","password":"secret","lat":-33.8688,"lon":151.2093,"model":"DC Pro"}
        """

        let clean = PrivacySanitizer.sanitize(json)

        XCTAssertFalse(clean.contains("MiVue_XYZ123"))
        XCTAssertFalse(clean.contains("ABC999"))
        XCTAssertFalse(clean.contains("secret"))
        XCTAssertFalse(clean.contains("-33.8688"))
        XCTAssertFalse(clean.contains("151.2093"))
        XCTAssertTrue(clean.contains("MiVue_[REDACTED]"))
        XCTAssertTrue(clean.contains("\"serial\":\"[REDACTED]\""))
        XCTAssertTrue(clean.contains("\"password\":\"[REDACTED]\""))
        XCTAssertTrue(clean.contains("\"lat\":[REDACTED_GPS]"))
        XCTAssertTrue(clean.contains("\"lon\":[REDACTED_GPS]"))
        XCTAssertTrue(clean.contains("\"model\":\"DC Pro\"}"))
    }

    func testPrivacySanitizerRedactsAITWiFiAPCryptoKeyAndCustomSSID() {
        let raw = """
        Net.WIFI_AP.SSID=CustomRiderCam
        Net.WIFI_AP.CryptoKey=MySecretPass123
        """

        let clean = PrivacySanitizer.sanitize(raw)

        XCTAssertFalse(clean.contains("CustomRiderCam"))
        XCTAssertFalse(clean.contains("MySecretPass123"))
        XCTAssertTrue(clean.contains("Net.WIFI_AP.SSID=[REDACTED]"))
        XCTAssertTrue(clean.contains("Net.WIFI_AP.CryptoKey=[REDACTED]"))
    }

    func testRunSafeProbeAgainstMockedURLProtocol() async {
        MockProbeURLProtocol.handler = { request in
            let url = request.url!
            let pathWithQuery = url.query.map { "\(url.path)?\($0)" } ?? url.path
            switch pathWithQuery {
            case "/api/v1/info":
                let body = Data("{\"ssid\":\"MiVue_XYZ123\",\"serial\":\"ABC999\"}".utf8)
                let response = HTTPURLResponse(
                    url: url,
                    statusCode: 200,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Content-Type": "application/json"]
                )!
                return (response, body)

            default:
                let body = Data("Document Not found".utf8)
                let response = HTTPURLResponse(
                    url: url,
                    statusCode: 200,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Content-Type": "text/plain"]
                )!
                return (response, body)
            }
        }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockProbeURLProtocol.self]
        let session = URLSession(configuration: config)
        let service = ProtocolProbeService(urlSession: session)

        let endpoints = [
            ProbeEndpointDescriptor(id: "info", name: "REST Info", path: "/api/v1/info"),
            ProbeEndpointDescriptor(id: "missing", name: "Config", path: "/cgi-bin/Config.cgi?action=get&property=*")
        ]

        let report = await service.runSafeProbe(
            gatewayIP: "192.72.1.1",
            localNetworkStatus: .granted,
            activeInterface: "en0 (192.72.1.50)",
            keepAliveSummary: "Active (15s)",
            endpoints: endpoints
        )

        XCTAssertTrue(report.port80Reachable)
        XCTAssertEqual(report.results.count, 2)
        XCTAssertTrue(report.results[0].isHealthy200)
        XCTAssertTrue(report.results[1].isCapabilityUnsupported)
        XCTAssertFalse(report.formattedTextReport.contains("MiVue_XYZ123"))
        XCTAssertFalse(report.formattedTextReport.contains("ABC999"))
        XCTAssertFalse(report.formattedJSONReport.contains("MiVue_XYZ123"))
        XCTAssertTrue(report.formattedTextReport.contains("MiVue_[REDACTED]"))
    }
}

private final class MockProbeURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
