import Foundation
import XCTest

@testable import NotMiVueDCRider

final class AITProtocolParserTests: XCTestCase {
    func testParseVendorDeviceInfoAndDynamicMenuSettings() {
        let payload = """
        0
        OK
        Vendor.DeviceInfo.Model=MiVue Rider DC
        Vendor.DeviceInfo.Version.Firmware=VO07.08.11.BA1WD.26
        Vendor.DeviceInfo.Platform=AIT
        Vendor.DeviceInfo.ExternalPowerExist=YES
        Vendor.DeviceInfo.BatteryStageInfo=Full
        Vendor.DeviceInfo.SupportDualLiveViewURL=YES
        Camera.Preview.MJPEG.status.mode=Videomode
        Camera.Preview.MJPEG.status.record=Recording
        Camera.Menu.VideoRes=FHD60fps
        Camera.Menu.List.VideoRes=FHD60fps,FHD30fpshdr,2K30fps
        Camera.Menu.VideoClipTime=1MIN
        Camera.Menu.List.VideoClipTime=1MIN,2MIN,3MIN
        Camera.Menu.SndRecord=ON
        Camera.Menu.List.SndRecord=OFF,ON
        Net.WIFI_AP.SSID=MiVue_98A7BC
        Net.WIFI_AP.CryptoKey=12345678
        """

        let parsed = AITProtocolParser.parseCGIResponse(Data(payload.utf8))
        guard case .ok(let props, _) = parsed else {
            return XCTFail("Expected .ok response")
        }

        let info = AITProtocolParser.parseDeviceInfo(properties: props, gatewayIP: "192.168.0.1")
        XCTAssertEqual(info.model, "MiVue Rider DC")
        XCTAssertEqual(info.firmwareVersion, "VO07.08.11.BA1WD.26")
        XCTAssertEqual(info.platform, "AIT")
        XCTAssertEqual(info.externalPower, true)
        XCTAssertEqual(info.batteryStage, "Full")
        XCTAssertEqual(info.isRecording, true)
        XCTAssertEqual(info.ssidDisplay, "MiVue_[REDACTED]")
        XCTAssertTrue(info.capabilities.supportsDualStream)
        XCTAssertTrue(info.capabilities.supportsSettingsWrite)

        let settings = AITProtocolParser.parseMenuSettings(properties: props)
        let videoRes = settings.first { $0.id == "VideoRes" }
        XCTAssertEqual(videoRes?.kind, .picker(options: ["FHD60fps", "FHD30fpshdr", "2K30fps"], selected: "FHD60fps"))

        let sndRecord = settings.first { $0.id == "SndRecord" }
        XCTAssertEqual(sndRecord?.kind, .toggle(isOn: true))

        // Wi-Fi passphrase must always be masked
        let wifiKey = settings.first { $0.id == "wifi_ap_key" }
        XCTAssertEqual(wifiKey?.kind, .info(value: "••••••••"))
    }

    func testParseCGIError703AndHTMLDocumentNotFound() {
        let errData = Data("703\nUnknown CGI-PARAM: Property\n".utf8)
        XCTAssertEqual(
            AITProtocolParser.parseCGIResponse(errData),
            .errorCode(code: 703, message: "Unknown CGI-PARAM: Property")
        )

        let htmlNotFound = """
        <head><title lineno="380">Not Found</title></head><body><h1>Document Not Found</h1></body>
        """
        XCTAssertEqual(AITProtocolParser.parseCGIResponse(Data(htmlNotFound.utf8)), .documentNotFound)

        let classified = HTTPResponseClassifier.classify(
            statusCode: 404,
            data: Data(htmlNotFound.utf8),
            contentType: "text/html",
            endpoint: "/thumbt/mmc/Normal/F/FILE.jpg"
        )
        XCTAssertEqual(classified.payloadKind, .documentNotFound)
        XCTAssertTrue(classified.isCapabilityUnsupported)
    }

    func testParseMediaDirectoryXMLChannelAndKind() {
        let xml = """
        <?xml version="1.0" encoding="UTF-8" ?>
        <Normal>
           <file>
              <name>/mnt/mmc/Normal/F/FILE261201-165104F.mp4</name>
              <format>mp4</format>
              <size>20971520</size>
              <attr>RW</attr>
              <time>2026-12-01 16:51:12</time>
           </file>
           <file>
              <name>/mnt/mmc/Event/R/FILE261201-165200R.mp4</name>
              <format>mp4</format>
              <size>15728640</size>
              <attr>RO</attr>
              <time>2026-12-01 16:52:00</time>
           </file>
           <file>
              <name>/mnt/mmc/Photo/F/IMG261201-165300F.jpg</name>
              <format>jpg</format>
              <size>524288</size>
              <attr>RW</attr>
              <time>2026-12-01 16:53:00</time>
           </file>
        </Normal>
        """

        let items = AITProtocolParser.parseMediaDirectoryXML(Data(xml.utf8), gatewayIP: "192.168.0.1")
        XCTAssertEqual(items.count, 3)

        XCTAssertEqual(items[0].channel, .front)
        XCTAssertEqual(items[0].kind, .loop)
        XCTAssertEqual(items[0].sizeBytes, 20_971_520)
        XCTAssertEqual(items[0].remoteURL?.absoluteString, "http://192.168.0.1/mnt/mmc/Normal/F/FILE261201-165104F.mp4")

        XCTAssertEqual(items[1].channel, .rear)
        XCTAssertEqual(items[1].kind, .event)

        XCTAssertEqual(items[2].channel, .front)
        XCTAssertEqual(items[2].kind, .photo)
    }

    func testFormatTimeSettingsValue() {
        var components = DateComponents()
        components.year = 2026
        components.month = 12
        components.day = 1
        components.hour = 16
        components.minute = 51
        components.second = 12
        let tz = TimeZone(secondsFromGMT: 0)!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tz
        let date = calendar.date(from: components)!

        let formatted = AITProtocolParser.formatTimeSettingsValue(for: date, timeZone: tz)
        XCTAssertEqual(formatted, "2026%2412%2401%2416%2451%2412")
    }

    func testLenientHTTPClientToleratesBareHeaderLine() throws {
        let rawHTTP = [
            "HTTP/1.1 200 OK",
            "Content-type: text/plain",
            "writing settings to Flash",
            "Content-Length: 5",
            "Connection: close",
            "",
            "0\nOK\n"
        ].joined(separator: "\r\n")

        let parsed = try LenientHTTPClient.parseResponse(from: Data(rawHTTP.utf8))
        XCTAssertEqual(parsed.statusCode, 200)
        XCTAssertEqual(parsed.head.headerValue(for: "Content-Type"), "text/plain")
        XCTAssertTrue(parsed.rawHeaderLines.contains("writing settings to Flash"))
        XCTAssertEqual(String(data: parsed.body, encoding: .utf8), "0\nOK\n")
    }

    func testRTSPProbeHelpers() {
        let reqData = RTSPProbeClient.buildRTSPRequest(
            method: "DESCRIBE",
            urlString: "rtsp://192.168.0.1:554/liveRTSP/av1",
            cseq: 2,
            acceptSDP: true
        )
        let reqString = String(data: reqData, encoding: .utf8) ?? ""
        XCTAssertTrue(reqString.contains("DESCRIBE rtsp://192.168.0.1:554/liveRTSP/av1 RTSP/1.0"))
        XCTAssertTrue(reqString.contains("Accept: application/sdp"))

        let rtspResponse = "RTSP/1.0 200 OK\r\nCSeq: 2\r\nContent-Type: application/sdp\r\n\r\nv=0\r\n"
        XCTAssertEqual(RTSPProbeClient.parseRTSPStatusCode(from: rtspResponse), 200)

        let optionsThenDescribe404 = [
            "RTSP/1.0 200 OK",
            "CSeq: 1",
            "Public: OPTIONS, DESCRIBE, SETUP, PLAY, TEARDOWN",
            "",
            "RTSP/1.0 404 Not Found",
            "CSeq: 2",
            "",
            ""
        ].joined(separator: "\r\n")
        XCTAssertEqual(RTSPProbeClient.parseRTSPStatusCode(from: optionsThenDescribe404), 404)
    }
}
