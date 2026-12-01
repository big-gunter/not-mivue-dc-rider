import Foundation
import XCTest

@testable import NotMiVueDCRider

final class HTTPResponseClassifierTests: XCTestCase {
    func testDocumentNotFoundOnHTTP200() {
        let data = Data("Document Not found\n".utf8)
        let result = HTTPResponseClassifier.classify(
            statusCode: 200,
            data: data,
            contentType: "text/plain",
            endpoint: "/cgi-bin/Config.cgi"
        )

        XCTAssertEqual(result.payloadKind, .documentNotFound)
        XCTAssertTrue(result.isCapabilityUnsupported)
        XCTAssertEqual(result.typedError, .documentNotFound(endpoint: "/cgi-bin/Config.cgi"))
        XCTAssertTrue(result.summaryLabel.contains("200"))
    }

    func testDocumentNotFoundOnHTTP404CaseInsensitive() {
        let data = Data("  document not found  ".utf8)
        let result = HTTPResponseClassifier.classify(
            statusCode: 404,
            data: data,
            contentType: "text/plain",
            endpoint: "/api/v1/info"
        )

        XCTAssertEqual(result.payloadKind, .documentNotFound)
        XCTAssertTrue(result.isCapabilityUnsupported)
        XCTAssertEqual(result.typedError, .documentNotFound(endpoint: "/api/v1/info"))
    }

    func testXMLClassification() {
        let xml = "<Function><Cmd>3014</Cmd><Status>0</Status></Function>"
        let result = HTTPResponseClassifier.classify(
            statusCode: 200,
            data: Data(xml.utf8),
            contentType: "application/xml",
            endpoint: "/?custom=1&cmd=3014"
        )

        XCTAssertEqual(result.payloadKind, .xml)
        XCTAssertFalse(result.isCapabilityUnsupported)
        XCTAssertNil(result.typedError)
    }

    func testJSONClassification() {
        let json = "{\"model\":\"MiVue Rider DC Pro\",\"recording\":true}"
        let result = HTTPResponseClassifier.classify(
            statusCode: 200,
            data: Data(json.utf8),
            contentType: "application/json",
            endpoint: "/api/v1/info"
        )

        XCTAssertEqual(result.payloadKind, .json)
        XCTAssertFalse(result.isCapabilityUnsupported)
        XCTAssertNil(result.typedError)
    }

    func testKeyValueAndPlainTextClassification() {
        let kv = "OK\nCamera.Preview.MJPEG.status=ACTIVE\nCamera.Menu.Looping=1MIN"
        let kvBodyOnly = "Camera.Preview.MJPEG.status=ACTIVE\nCamera.Menu.Looping=1MIN"
        let kvResult = HTTPResponseClassifier.classify(
            statusCode: 200,
            data: Data(kvBodyOnly.utf8),
            contentType: "text/plain",
            endpoint: "/cgi-bin/Config.cgi"
        )
        XCTAssertEqual(kvResult.payloadKind, .keyValue)

        let plainResult = HTTPResponseClassifier.classify(
            statusCode: 200,
            data: Data(kv.utf8),
            contentType: "text/plain",
            endpoint: "/cgi-bin/Config.cgi"
        )
        XCTAssertEqual(plainResult.payloadKind, .plainText)
        XCTAssertFalse(plainResult.isCapabilityUnsupported)
    }
}
