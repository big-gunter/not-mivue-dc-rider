import Foundation

/// Live HTTP port 80 dashcam client using `HTTPResponseClassifier` for honest firmware capability discovery.
actor LiveHTTPDashcamClient: DashcamClientProtocol {
    private let urlSession: URLSession
    private var gatewayIP: String = "192.72.1.1"
    private var capabilities: DashcamCapabilities = .conservative

    init(urlSession: URLSession = .shared) {
        self.urlSession = urlSession
    }

    func connect(gatewayIP: String) async throws -> DashcamDeviceInfo {
        self.gatewayIP = gatewayIP
        guard let rootURL = URL(string: "http://\(gatewayIP)/") else {
            throw DashcamServiceError.networkUnreachable
        }

        var request = URLRequest(url: rootURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4.0)
        request.httpMethod = "GET"

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch let nsError as NSError {
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorTimedOut {
                throw DashcamServiceError.timeout
            }
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorNotConnectedToInternet {
                throw DashcamServiceError.networkUnreachable
            }
            throw DashcamServiceError.networkUnreachable
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw DashcamServiceError.invalidResponse
        }

        let classification = HTTPResponseClassifier.classify(
            statusCode: httpResponse.statusCode,
            data: data,
            contentType: httpResponse.value(forHTTPHeaderField: "Content-Type"),
            endpoint: "/"
        )

        if classification.statusCode >= 500 {
            throw DashcamServiceError.httpError(statusCode: classification.statusCode)
        }

        // Probe read-only config endpoint cleanly to detect `"Document Not found"` firmware limits.
        let supportsConfigRead = await probeEndpointExists("/cgi-bin/Config.cgi?action=get&property=*")
        capabilities = DashcamCapabilities(
            supportsDualStream: true,
            supportsSnapshot: false,
            supportsEventLock: false,
            supportsRecordingStatus: false,
            supportsSettingsWrite: supportsConfigRead,
            supportsFormatSD: false,
            supportsClockSync: supportsConfigRead
        )

        return DashcamDeviceInfo(
            model: "MiVue Rider DC Pro",
            firmwareVersion: "Detected via HTTP :80",
            gatewayIP: gatewayIP,
            ssidDisplay: "MiVue_[REDACTED]",
            isRecording: nil,
            sdCardStorage: nil,
            capabilities: capabilities,
            isDemoMode: false
        )
    }

    func disconnect() async {}

    func sendKeepAlive() async throws -> TimeInterval {
        guard let url = URL(string: "http://\(gatewayIP)/") else {
            throw DashcamServiceError.networkUnreachable
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 3.0)
        request.httpMethod = "GET"

        let start = ContinuousClock.now
        let (_, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse, (100...499).contains(http.statusCode) else {
            throw DashcamServiceError.invalidResponse
        }
        let elapsed = ContinuousClock.now - start
        return Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
    }

    func fetchMediaList() async throws -> [MediaItem] {
        // Real camera file listing parser will be wired after live Endpoint Probe confirmation.
        // Never fabricate clips on real hardware.
        []
    }

    func downloadMedia(
        _ item: MediaItem,
        to stagedURL: URL,
        progress: @Sendable (Double, Double) -> Void
    ) async throws {
        guard let remoteURL = item.remoteURL else {
            throw DashcamServiceError.documentNotFound(endpoint: item.filename)
        }

        let (tempDownloadURL, response) = try await urlSession.download(from: remoteURL)
        guard let http = response as? HTTPURLResponse else {
            throw DashcamServiceError.invalidResponse
        }

        if http.statusCode == 404 {
            throw DashcamServiceError.documentNotFound(endpoint: remoteURL.path)
        }
        guard (200..<300).contains(http.statusCode) else {
            throw DashcamServiceError.httpError(statusCode: http.statusCode)
        }

        if FileManager.default.fileExists(atPath: stagedURL.path) {
            try FileManager.default.removeItem(at: stagedURL)
        }
        try FileManager.default.moveItem(at: tempDownloadURL, to: stagedURL)
        progress(1.0, 0)
    }

    func fetchSettings() async throws -> [CameraSetting] {
        [
            CameraSetting(
                id: "firmware_probe_pending",
                group: .wifiSystem,
                title: "Camera Settings Schema",
                subtitle: "Run Endpoint Probe in Diagnostics to map firmware parameters",
                systemImage: "terminal.fill",
                kind: .info(value: "Probe Required"),
                availability: .unsupported(reason: "Not available on this firmware"),
                warningNote: nil
            )
        ]
    }

    func updateSetting(_ settingID: String, value: String) async throws -> CameraSetting {
        throw DashcamServiceError.documentNotFound(endpoint: settingID)
    }

    func captureSnapshot() async throws -> MediaItem {
        throw DashcamServiceError.documentNotFound(endpoint: "snapshot")
    }

    func lockCurrentEvent() async throws {
        throw DashcamServiceError.documentNotFound(endpoint: "event_lock")
    }

    func syncClock(to date: Date) async throws {
        throw DashcamServiceError.documentNotFound(endpoint: "sync_clock")
    }

    func formatSDCard() async throws {
        throw DashcamServiceError.documentNotFound(endpoint: "format_sd")
    }

    private func probeEndpointExists(_ path: String) async -> Bool {
        guard let url = URL(string: "http://\(gatewayIP)\(path)") else { return false }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 2.5)
        request.httpMethod = "GET"

        do {
            let (data, response) = try await urlSession.data(for: request)
            guard let http = response as? HTTPURLResponse else { return false }
            let classification = HTTPResponseClassifier.classify(
                statusCode: http.statusCode,
                data: data,
                contentType: http.value(forHTTPHeaderField: "Content-Type"),
                endpoint: path
            )
            return http.statusCode == 200 && !classification.isCapabilityUnsupported
        } catch {
            return false
        }
    }
}
