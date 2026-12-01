import Foundation

/// Live AIT-platform MiVue Rider DC Pro HTTP port 80 client using persistent `URLSession` GETs and `LenientHTTPClient`.
actor LiveHTTPDashcamClient: DashcamClientProtocol {
    private static let handshakePath =
        "/cgi-bin/Config.cgi?action=get" +
        "&property=Vendor.DeviceInfo.*" +
        "&property=Camera.Menu.*" +
        "&property=Camera.Preview.MJPEG.status.record" +
        "&property=Net.WIFI_AP.*"

    private static let broadcastPath = "/cgi-bin/Config.cgi?action=get&property=broadcast"
    private static let statusPath = "/cgi-bin/Config.cgi?action=get&property=status"
    private static let recordingStatusPath = "/cgi-bin/Config.cgi?action=get&property=Camera.Preview.MJPEG.status.record"
    private static let sdStatePath = "/cgi-bin/Config.cgi?action=get&property=Camera.Menu.SDState"

    private static let directoryPageSize = 16
    private static let maxDirectoryPages = 100

    private let httpClient: HTTPTransportClient
    private let getSession: URLSession?
    private let discoverRTSPStreams: Bool
    private var gatewayIP: String = "192.168.0.1"
    private var cachedProperties: [String: String] = [:]
    private var cachedSettings: [CameraSetting] = []
    private var cachedDeviceInfo: DashcamDeviceInfo?
    private var keepAliveTickCounter = 0
    private(set) var latestRecordingState: Bool?

    init(
        httpClient: HTTPTransportClient = LenientHTTPClient(),
        keepAliveSession: URLSession? = nil,
        discoverRTSPStreams: Bool? = nil
    ) {
        self.httpClient = httpClient
        if let keepAliveSession {
            self.getSession = keepAliveSession
        } else if httpClient is LenientHTTPClient {
            self.getSession = URLSession(configuration: Self.makeKeepAliveSessionConfiguration())
        } else {
            self.getSession = nil
        }
        self.discoverRTSPStreams = discoverRTSPStreams ?? (httpClient is LenientHTTPClient)
    }

    func connect(gatewayIP: String) async throws -> DashcamDeviceInfo {
        self.gatewayIP = gatewayIP
        self.keepAliveTickCounter = 0
        let response = try await performStandardGet(
            pathAndQuery: Self.handshakePath,
            timeout: 4.0
        )

        if response.statusCode >= 500 {
            throw DashcamServiceError.httpError(statusCode: response.statusCode)
        }

        switch AITProtocolParser.parseCGIResponse(response.body) {
        case .ok(let properties, _):
            cachedProperties = properties
            cachedSettings = AITProtocolParser.parseMenuSettings(properties: properties)
            var deviceInfo = AITProtocolParser.parseDeviceInfo(properties: properties, gatewayIP: gatewayIP)
            latestRecordingState = deviceInfo.isRecording
            // Register active app session with the camera Wi-Fi daemon (non-fatal if unsupported).
            _ = try? await performStandardGet(pathAndQuery: Self.broadcastPath, timeout: 2.0)
            if discoverRTSPStreams {
                let discovered = await discoverLiveRTSPStreams(gatewayIP: gatewayIP)
                deviceInfo.frontStreamURL = discovered.front
                deviceInfo.rearStreamURL = discovered.rear
            }
            cachedDeviceInfo = deviceInfo
            return deviceInfo

        case .documentNotFound:
            throw DashcamServiceError.documentNotFound(endpoint: Self.handshakePath)

        case .errorCode(let code, _):
            throw DashcamServiceError.httpError(statusCode: code)

        case .unrecognized:
            // Non-AIT fallback check: if HTTP 200 responded, treat conservatively without fabricating settings.
            guard (200..<400).contains(response.statusCode) else {
                throw DashcamServiceError.httpError(statusCode: response.statusCode)
            }
            latestRecordingState = nil
            _ = try? await performStandardGet(pathAndQuery: Self.broadcastPath, timeout: 2.0)
            let fallback = DashcamDeviceInfo(
                model: "MiVue Rider DC Pro",
                firmwareVersion: "Detected via HTTP :80",
                gatewayIP: gatewayIP,
                ssidDisplay: "MiVue_[REDACTED]",
                isRecording: nil,
                sdCardStorage: nil,
                capabilities: .conservative,
                isDemoMode: false
            )
            cachedDeviceInfo = fallback
            cachedSettings = []
            return fallback
        }
    }

    func disconnect() async {
        _ = try? await httpClient.get(
            host: gatewayIP,
            port: 80,
            pathAndQuery: "/cgi-bin/Config.cgi?action=set&property=AppExit&value=YES",
            timeout: 2.0
        )
    }

    func sendKeepAlive() async throws -> TimeInterval {
        let start = ContinuousClock.now
        keepAliveTickCounter += 1

        let statusResponse = try await performStandardGet(
            pathAndQuery: Self.statusPath,
            timeout: 3.0
        )

        guard (200..<400).contains(statusResponse.statusCode) else {
            throw DashcamServiceError.httpError(statusCode: statusResponse.statusCode)
        }

        if case .errorCode(let code, _) = AITProtocolParser.parseCGIResponse(statusResponse.body) {
            throw DashcamServiceError.httpError(statusCode: code)
        }

        let recordResponse = try await performStandardGet(
            pathAndQuery: Self.recordingStatusPath,
            timeout: 3.0
        )
        if (200..<400).contains(recordResponse.statusCode),
           let parsedRecording = Self.parseRecordingState(from: recordResponse.body) {
            latestRecordingState = parsedRecording
        }

        if keepAliveTickCounter.isMultiple(of: 2) {
            _ = try? await performStandardGet(pathAndQuery: Self.broadcastPath, timeout: 2.5)
            _ = try? await performStandardGet(pathAndQuery: Self.sdStatePath, timeout: 2.5)
        }

        let elapsed = ContinuousClock.now - start
        return max(0.001, Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18)
    }

    func fetchMediaList() async throws -> [MediaItem] {
        let queries: [(action: String, property: String)] = [
            ("dir", "Video"),
            ("reardir", "Video"),
            ("dir", "Event"),
            ("reardir", "Event"),
            ("dir", "Photo"),
            ("reardir", "Photo"),
            ("dir", "Triplapse"),
            ("reardir", "Triplapse")
        ]

        var collected: [MediaItem] = []
        var seenPaths = Set<String>()

        for query in queries {
            var offset = 0
            for _ in 0..<Self.maxDirectoryPages {
                let path = "/cgi-bin/Config.cgi?action=\(query.action)&property=\(query.property)" +
                    "&count=\(Self.directoryPageSize)&format=all&from=\(offset)&backward="

                let response: LenientHTTPResponse
                do {
                    response = try await httpClient.get(
                        host: gatewayIP,
                        port: 80,
                        pathAndQuery: path,
                        timeout: 5.0
                    )
                } catch {
                    break
                }

                if response.statusCode == 404 || response.statusCode >= 500 {
                    break
                }

                let classification = HTTPResponseClassifier.classify(
                    statusCode: response.statusCode,
                    data: response.body,
                    contentType: response.head.headerValue(for: "Content-Type"),
                    endpoint: path
                )
                if classification.isCapabilityUnsupported {
                    break
                }

                if case .errorCode = AITProtocolParser.parseCGIResponse(response.body) {
                    break
                }

                let pageItems = AITProtocolParser.parseMediaDirectoryXML(response.body, gatewayIP: gatewayIP)
                var addedOnPage = 0
                for item in pageItems {
                    let dedupKey = item.remoteURL?.path ?? item.filename
                    if seenPaths.insert(dedupKey).inserted {
                        collected.append(item)
                        addedOnPage += 1
                    }
                }

                if pageItems.count < Self.directoryPageSize || addedOnPage == 0 {
                    break
                }
                offset += Self.directoryPageSize
            }
        }

        return collected.sorted { $0.createdAt > $1.createdAt }
    }

    func downloadMedia(
        _ item: MediaItem,
        to stagedURL: URL,
        progress: @escaping @Sendable (Double, Double) -> Void
    ) async throws {
        guard let remoteURL = item.remoteURL else {
            throw DashcamServiceError.documentNotFound(endpoint: item.filename)
        }

        let encodedPath = remoteURL.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)
            ?? remoteURL.path
        _ = try await httpClient.downloadToFile(
            target: HTTPRequestTarget(host: gatewayIP, port: 80, pathAndQuery: encodedPath, timeout: 30.0),
            destinationURL: stagedURL,
            progress: progress
        )
    }

    func fetchSettings() async throws -> [CameraSetting] {
        if !cachedSettings.isEmpty {
            return cachedSettings
        }
        _ = try await connect(gatewayIP: gatewayIP)
        return cachedSettings
    }

    func updateSetting(_ settingID: String, value: String) async throws -> CameraSetting {
        guard let index = cachedSettings.firstIndex(where: { $0.id == settingID }) else {
            throw DashcamServiceError.documentNotFound(endpoint: settingID)
        }

        var updated = cachedSettings[index]
        let wireValue = normalizeWireValue(value, for: updated)
        let encodedValue = wireValue.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? wireValue

        let primaryPath = "/cgi-bin/Config.cgi?action=set&property=\(settingID)&value=\(encodedValue)"
        var response = try await httpClient.get(
            host: gatewayIP,
            port: 80,
            pathAndQuery: primaryPath,
            timeout: 5.0
        )

        var parsed = AITProtocolParser.parseCGIResponse(response.body)
        if case .errorCode(let code, _) = parsed, code == 703 {
            let fallbackPath = "/cgi-bin/Config.cgi?action=set&property=Camera.Menu.\(settingID)&value=\(encodedValue)"
            response = try await httpClient.get(
                host: gatewayIP,
                port: 80,
                pathAndQuery: fallbackPath,
                timeout: 5.0
            )
            parsed = AITProtocolParser.parseCGIResponse(response.body)
        }

        switch parsed {
        case .ok:
            switch updated.kind {
            case .toggle:
                updated.kind = .toggle(isOn: wireValue.uppercased() == "ON")
            case .picker(let options, _):
                updated.kind = .picker(options: options, selected: wireValue)
            case .info:
                break
            }
            cachedSettings[index] = updated
            return updated

        case .documentNotFound:
            throw DashcamServiceError.documentNotFound(endpoint: settingID)

        case .errorCode(let code, let message):
            throw DashcamServiceError.storageFailure("Camera rejected setting (\(code)): \(message)")

        case .unrecognized:
            guard (200..<300).contains(response.statusCode) else {
                throw DashcamServiceError.httpError(statusCode: response.statusCode)
            }
            return updated
        }
    }

    func captureSnapshot() async throws -> MediaItem {
        throw DashcamServiceError.documentNotFound(endpoint: "snapshot")
    }

    func lockCurrentEvent() async throws {
        throw DashcamServiceError.documentNotFound(endpoint: "event_lock")
    }

    func syncClock(to date: Date) async throws {
        let formatted = AITProtocolParser.formatTimeSettingsValue(for: date)
        let path = "/cgi-bin/Config.cgi?action=set&property=TimeSettings&value=\(formatted)"
        let response = try await httpClient.get(host: gatewayIP, port: 80, pathAndQuery: path, timeout: 4.0)

        switch AITProtocolParser.parseCGIResponse(response.body) {
        case .ok:
            return
        case .documentNotFound:
            throw DashcamServiceError.documentNotFound(endpoint: "TimeSettings")
        case .errorCode(let code, let message):
            throw DashcamServiceError.storageFailure("Clock sync failed (\(code)): \(message)")
        case .unrecognized:
            guard (200..<300).contains(response.statusCode) else {
                throw DashcamServiceError.httpError(statusCode: response.statusCode)
            }
        }
    }

    func toggleRecording() async throws -> Bool? {
        let path = "/cgi-bin/Config.cgi?action=set&property=Video&value=record"
        let response = try await httpClient.get(host: gatewayIP, port: 80, pathAndQuery: path, timeout: 4.0)
        switch AITProtocolParser.parseCGIResponse(response.body) {
        case .ok:
            break
        case .documentNotFound:
            throw DashcamServiceError.documentNotFound(endpoint: "Video")
        case .errorCode(let code, let message):
            throw DashcamServiceError.storageFailure("Record toggle failed (\(code)): \(message)")
        case .unrecognized:
            guard (200..<300).contains(response.statusCode) else {
                throw DashcamServiceError.httpError(statusCode: response.statusCode)
            }
        }

        let statusResponse = try await performStandardGet(
            pathAndQuery: Self.recordingStatusPath,
            timeout: 3.0
        )
        let parsed = Self.parseRecordingState(from: statusResponse.body)
        if let parsed {
            latestRecordingState = parsed
        }
        return parsed
    }

    func formatSDCard() async throws {
        throw DashcamServiceError.documentNotFound(endpoint: "format_sd")
    }

    // MARK: - Helpers

    private static func makeKeepAliveSessionConfiguration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 4.0
        config.timeoutIntervalForResource = 10.0
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpAdditionalHeaders = [
            "User-Agent": LenientHTTPClient.mimickedUserAgent,
            "Cache-Control": "no-cache"
        ]
        return config
    }

    private func performStandardGet(pathAndQuery: String, timeout: TimeInterval) async throws -> LenientHTTPResponse {
        guard let getSession,
              let url = URL(string: "http://\(gatewayIP)\(pathAndQuery)") else {
            return try await httpClient.get(host: gatewayIP, port: 80, pathAndQuery: pathAndQuery, timeout: timeout)
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = "GET"
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")

        do {
            let (data, urlResponse) = try await getSession.data(for: request)
            guard let httpResponse = urlResponse as? HTTPURLResponse else {
                return try await httpClient.get(host: gatewayIP, port: 80, pathAndQuery: pathAndQuery, timeout: timeout)
            }
            var headers: [String: String] = [:]
            for (key, value) in httpResponse.allHeaderFields {
                if let headerKey = key as? String, let headerValue = value as? String {
                    headers[headerKey] = headerValue
                }
            }
            let head = LenientHTTPResponseHead(
                statusCode: httpResponse.statusCode,
                reasonPhrase: HTTPURLResponse.localizedString(forStatusCode: httpResponse.statusCode),
                headers: headers,
                rawHeaderLines: []
            )
            return LenientHTTPResponse(head: head, body: data)
        } catch let urlError as URLError where urlError.code == .cannotParseResponse {
            return try await httpClient.get(host: gatewayIP, port: 80, pathAndQuery: pathAndQuery, timeout: timeout)
        } catch let nsError as NSError where nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCannotParseResponse {
            return try await httpClient.get(host: gatewayIP, port: 80, pathAndQuery: pathAndQuery, timeout: timeout)
        } catch let urlError as URLError {
            switch urlError.code {
            case .timedOut:
                throw DashcamServiceError.timeout
            case .cannotConnectToHost, .networkConnectionLost, .notConnectedToInternet:
                throw DashcamServiceError.networkUnreachable
            default:
                throw urlError
            }
        }
    }

    private static func parseRecordingState(from body: Data) -> Bool? {
        guard case .ok(let props, _) = AITProtocolParser.parseCGIResponse(body),
              let raw = (props["Camera.Preview.MJPEG.status.record"] ?? props.values.first)?.lowercased() else {
            return nil
        }
        if raw == "recording" { return true }
        if raw == "standby" || raw == "idle" || raw == "stop" { return false }
        return nil
    }

    private func discoverLiveRTSPStreams(gatewayIP: String) async -> (front: URL?, rear: URL?) {
        let paths = ["/liveRTSP/av4", "/liveRTSP/av5", "/liveRTSP/av6"]
        var validURLs: [URL] = []

        for path in paths {
            let probe = await RTSPProbeClient.probeEndpoint(
                host: gatewayIP,
                port: 554,
                path: path,
                timeout: 1.5
            )
            if probe.statusCode == 200, let url = URL(string: "rtsp://\(gatewayIP):554\(path)") {
                validURLs.append(url)
            }
        }

        return (
            front: validURLs.first,
            rear: validURLs.count >= 2 ? validURLs[1] : nil
        )
    }

    private func normalizeWireValue(_ value: String, for setting: CameraSetting) -> String {
        if case .toggle = setting.kind {
            if value == "true" || value == "1" || value.uppercased() == "ON" {
                return "ON"
            }
            if value == "false" || value == "0" || value.uppercased() == "OFF" {
                return "OFF"
            }
        }
        return value
    }
}
