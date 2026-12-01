import Foundation

/// Redacts private identifiers (SSIDs, passwords, serials, MACs, GPS, media filenames) from probe output.
enum PrivacySanitizer {
    /// Sanitizes arbitrary response text or log strings before display, copy, or export.
    static func sanitize(_ input: String) -> String {
        var output = input

        let replacements: [(pattern: String, replacement: String)] = [
            // MiVue_XXXXXX SSIDs
            (#"MiVue_[A-Za-z0-9_\-]+"#, "MiVue_[REDACTED]"),
            // Custom / non-MiVue SSIDs (preserving MiVue_[REDACTED])
            (
                #"(?i)(\"?(?:net\.wifi_ap\.ssid|wifi_?ssid|ssid)\"?\s*[:=]\s*\"?)(?!MiVue_\[REDACTED\])[^\"\r\n,&;}]+"#,
                "$1[REDACTED]"
            ),
            // Password / CryptoKey / token / passphrase key-value or JSON pairs
            (
                #"(?i)(\"?(?:net\.wifi_ap\.[a-z0-9_]*key|cryptokey|wifi_?key|wpa_?key|"# +
                    #"password|passwd|pwd|passphrase|psk|token|secret|auth)\"?\s*[:=]\s*\"?)[^\"\r\n,&;}]+"#,
                "$1[REDACTED]"
            ),
            // Serial numbers / UIDs / device IDs
            (
                #"(?i)(\"?(?:serial|sn|serial_?no|uid|device_?id|uuid)\"?\s*[:=]\s*\"?)[^\"\r\n,&;}]+"#,
                "$1[REDACTED]"
            ),
            // MAC addresses (AA:BB:CC:DD:EE:FF or AA-BB-CC-DD-EE-FF)
            (#"(?i)\b([0-9a-f]{2}[:-]){5}[0-9a-f]{2}\b"#, "[REDACTED_MAC]"),
            // GPS key-value or JSON coordinates
            (
                #"(?i)(\"?(?:lat|lon|lng|latitude|longitude|gps)\"?\s*[:=]\s*\"?)[-+]?\d{1,3}\.\d+[^\"\s,&;}]*"#,
                "$1[REDACTED_GPS]"
            ),
            // NMEA GPS sentences
            (#"\$G[PNLA][A-Z]{3},[^\r\n]+"#, "[REDACTED_NMEA]"),
            // User media filenames beyond extension
            (#"(?i)\b[A-Za-z0-9_\-]{3,}\.(mp4|mov|avi|ts|jpg|jpeg|png|heic)\b"#, "[MEDIA_FILE].$1")
        ]

        for item in replacements {
            if let regex = try? NSRegularExpression(pattern: item.pattern) {
                let range = NSRange(output.startIndex..<output.endIndex, in: output)
                output = regex.stringByReplacingMatches(in: output, range: range, withTemplate: item.replacement)
            }
        }

        return output
    }

    /// Sanitizes HTTP response headers, keeping non-sensitive metadata and redacting values.
    static func sanitizeHeaders(_ headers: [AnyHashable: Any]) -> [String: String] {
        var clean: [String: String] = [:]
        for (rawKey, rawValue) in headers {
            let key = String(describing: rawKey)
            let lowerKey = key.lowercased()
            if lowerKey.contains("cookie") || lowerKey.contains("auth") || lowerKey.contains("token") {
                clean[key] = "[REDACTED]"
            } else {
                clean[key] = sanitize(String(describing: rawValue))
            }
        }
        return clean
    }

    /// Produces a single-line or bounded snippet suitable for expandable diagnostics rows.
    static func sanitizedSnippet(from data: Data, maxCharacters: Int = 360) -> String {
        guard !data.isEmpty else { return "<empty body>" }
        guard let text = String(data: data, encoding: .utf8) else {
            return "<binary payload: \(data.count) bytes>"
        }
        let sanitized = sanitize(text).trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveMax = sanitized.contains("v=0") ? max(maxCharacters, 1200) : maxCharacters
        if sanitized.count <= effectiveMax {
            return sanitized
        }
        let index = sanitized.index(sanitized.startIndex, offsetBy: effectiveMax)
        return String(sanitized[..<index]) + "…"
    }
}

/// Candidate endpoint descriptor for non-destructive GET probing.
struct ProbeEndpointDescriptor: Identifiable, Sendable {
    let id: String
    let name: String
    let path: String
    var isStreamHeadProbe: Bool = false
}

/// Executes safe read-only HTTP port 80 GET probes and RTSP port 554 discovery checks.
final class ProtocolProbeService: @unchecked Sendable {
    static let defaultEndpoints: [ProbeEndpointDescriptor] = [
        ProbeEndpointDescriptor(id: "root", name: "Device Root", path: "/"),
        ProbeEndpointDescriptor(
            id: "ait_vendor",
            name: "AIT Vendor & Device Info",
            path: "/cgi-bin/Config.cgi?action=get&property=Vendor.DeviceInfo.*"
        ),
        ProbeEndpointDescriptor(
            id: "ait_preview",
            name: "Camera Preview Properties",
            path: "/cgi-bin/Config.cgi?action=get&property=Camera.Preview.*"
        ),
        ProbeEndpointDescriptor(
            id: "ait_rtsp_props",
            name: "Camera Preview RTSP Properties",
            path: "/cgi-bin/Config.cgi?action=get&property=Camera.Preview.RTSP.*"
        ),
        ProbeEndpointDescriptor(
            id: "ait_mjpeg_props",
            name: "Camera Preview MJPEG Properties",
            path: "/cgi-bin/Config.cgi?action=get&property=Camera.Preview.MJPEG.*"
        ),
        ProbeEndpointDescriptor(
            id: "ait_front_dir",
            name: "Front Video Dir Sample",
            path: "/cgi-bin/Config.cgi?action=dir&property=Video&count=4&format=all&from=0&backward="
        ),
        ProbeEndpointDescriptor(
            id: "ait_rear_dir",
            name: "Rear Video Dir Sample",
            path: "/cgi-bin/Config.cgi?action=reardir&property=Video&count=4&format=all&from=0&backward="
        ),
        ProbeEndpointDescriptor(
            id: "ait_live_mjpeg",
            name: "Live MJPEG Stream Probe",
            path: "/cgi-bin/liveMJPEG",
            isStreamHeadProbe: true
        ),
        ProbeEndpointDescriptor(
            id: "cgi_get_all",
            name: "Config Properties (*)",
            path: "/cgi-bin/Config.cgi?action=get&property=*"
        ),
        ProbeEndpointDescriptor(id: "api_info", name: "REST Device Info", path: "/api/v1/info")
    ]

    private let urlSession: URLSession
    private let lenientClient = LenientHTTPClient()

    init(urlSession: URLSession = .shared) {
        self.urlSession = urlSession
    }

    /// Runs strictly non-destructive GET probes against each candidate path on `gatewayIP`.
    func runSafeProbe(
        gatewayIP: String,
        localNetworkStatus: LocalNetworkPermissionStatus,
        activeInterface: String,
        keepAliveSummary: String,
        endpoints: [ProbeEndpointDescriptor] = defaultEndpoints,
        includeRTSPProbes: Bool = false,
        timeoutPerRequest: TimeInterval = 3.0,
        onProgress: (@Sendable (ProbeEndpointResult) -> Void)? = nil
    ) async -> ProbeReport {
        let cleanHost = gatewayIP.trimmingCharacters(in: .whitespacesAndNewlines)
        var results: [ProbeEndpointResult] = []
        var port80Reachable = false
        var firstPort80Latency: Int?

        for endpoint in endpoints {
            if Task.isCancelled { break }
            let result: ProbeEndpointResult
            if endpoint.isStreamHeadProbe && urlSession === URLSession.shared {
                result = await probeStreamHead(host: cleanHost, endpoint: endpoint, timeout: timeoutPerRequest)
            } else {
                result = await probeSingleEndpoint(host: cleanHost, endpoint: endpoint, timeout: timeoutPerRequest)
            }
            if let status = result.statusCode, (100...599).contains(status) {
                port80Reachable = true
                if firstPort80Latency == nil {
                    firstPort80Latency = result.latencyMs
                }
            }
            results.append(result)
            onProgress?(result)
        }

        if includeRTSPProbes {
            for rtspPath in RTSPProbeClient.candidatePaths {
                if Task.isCancelled { break }
                let rtspResult = await RTSPProbeClient.probeEndpoint(
                    host: cleanHost,
                    port: 554,
                    path: rtspPath,
                    timeout: min(2.0, timeoutPerRequest)
                )
                results.append(rtspResult)
                onProgress?(rtspResult)
            }
        }

        let context = ProbeReportContext(
            generatedAt: Date(),
            localNetworkStatus: localNetworkStatus,
            activeInterface: activeInterface,
            gatewayIP: cleanHost,
            port80Reachable: port80Reachable,
            port80LatencyMs: firstPort80Latency,
            keepAliveSummary: keepAliveSummary,
            results: results
        )
        let textReport = buildTextReport(context: context)
        let jsonReport = buildJSONReport(context: context)

        return ProbeReport(
            generatedAt: context.generatedAt,
            localNetworkStatus: localNetworkStatus,
            activeInterface: activeInterface,
            detectedGatewayIP: cleanHost,
            port80Reachable: port80Reachable,
            port80LatencyMs: firstPort80Latency,
            keepAliveSummary: keepAliveSummary,
            results: results,
            formattedTextReport: textReport,
            formattedJSONReport: jsonReport
        )
    }

    private func probeStreamHead(
        host: String,
        endpoint: ProbeEndpointDescriptor,
        timeout: TimeInterval
    ) async -> ProbeEndpointResult {
        let urlString = "http://\(host)\(endpoint.path)"
        let timestamp = Date()
        let start = ContinuousClock.now

        do {
            let response = try await lenientClient.probeHeadAndPrefix(
                host: host,
                port: 80,
                pathAndQuery: endpoint.path,
                maxBodyBytes: 512,
                timeout: timeout
            )
            let latencyMs = elapsedMilliseconds(since: start)
            let classification = HTTPResponseClassifier.classify(
                statusCode: response.statusCode,
                data: response.body,
                contentType: response.head.headerValue(for: "Content-Type"),
                endpoint: endpoint.path
            )
            return ProbeEndpointResult(
                id: UUID(),
                name: endpoint.name,
                path: endpoint.path,
                urlString: urlString,
                statusCode: response.statusCode,
                classification: classification,
                errorDescription: nil,
                latencyMs: latencyMs,
                sanitizedHeaders: PrivacySanitizer.sanitizeHeaders(response.headers),
                sanitizedSnippet: PrivacySanitizer.sanitizedSnippet(from: response.body),
                timestamp: timestamp
            )
        } catch {
            return makeErrorResult(
                endpoint: endpoint,
                urlString: urlString,
                reason: Self.describeError(error),
                latencyMs: elapsedMilliseconds(since: start),
                timestamp: timestamp
            )
        }
    }

    private func probeSingleEndpoint(
        host: String,
        endpoint: ProbeEndpointDescriptor,
        timeout: TimeInterval
    ) async -> ProbeEndpointResult {
        let urlString = "http://\(host)\(endpoint.path)"
        let timestamp = Date()

        guard let url = URL(string: urlString) else {
            return makeErrorResult(
                endpoint: endpoint,
                urlString: urlString,
                reason: "Invalid URL",
                latencyMs: 0,
                timestamp: timestamp
            )
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = "GET"
        request.setValue(LenientHTTPClient.mimickedUserAgent, forHTTPHeaderField: "User-Agent")

        let start = ContinuousClock.now
        do {
            let (data, response) = try await urlSession.data(for: request)
            let latencyMs = elapsedMilliseconds(since: start)

            guard let httpResponse = response as? HTTPURLResponse else {
                return makeErrorResult(
                    endpoint: endpoint,
                    urlString: urlString,
                    reason: "Non-HTTP Response",
                    latencyMs: latencyMs,
                    timestamp: timestamp
                )
            }

            let contentType = httpResponse.value(forHTTPHeaderField: "Content-Type")
            let classification = HTTPResponseClassifier.classify(
                statusCode: httpResponse.statusCode,
                data: data,
                contentType: contentType,
                endpoint: endpoint.path
            )
            return ProbeEndpointResult(
                id: UUID(),
                name: endpoint.name,
                path: endpoint.path,
                urlString: urlString,
                statusCode: httpResponse.statusCode,
                classification: classification,
                errorDescription: nil,
                latencyMs: latencyMs,
                sanitizedHeaders: PrivacySanitizer.sanitizeHeaders(httpResponse.allHeaderFields),
                sanitizedSnippet: PrivacySanitizer.sanitizedSnippet(from: data),
                timestamp: timestamp
            )
        } catch {
            return makeErrorResult(
                endpoint: endpoint,
                urlString: urlString,
                reason: Self.describeError(error),
                latencyMs: elapsedMilliseconds(since: start),
                timestamp: timestamp
            )
        }
    }

    private func makeErrorResult(
        endpoint: ProbeEndpointDescriptor,
        urlString: String,
        reason: String,
        latencyMs: Int,
        timestamp: Date
    ) -> ProbeEndpointResult {
        ProbeEndpointResult(
            id: UUID(),
            name: endpoint.name,
            path: endpoint.path,
            urlString: urlString,
            statusCode: nil,
            classification: nil,
            errorDescription: reason,
            latencyMs: latencyMs,
            sanitizedHeaders: [:],
            sanitizedSnippet: "",
            timestamp: timestamp
        )
    }

    private static func describeError(_ error: Error) -> String {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorTimedOut {
            return "Timeout"
        }
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCannotConnectToHost {
            return "Connection Refused"
        }
        return PrivacySanitizer.sanitize(error.localizedDescription)
    }

    private func elapsedMilliseconds(since start: ContinuousClock.Instant) -> Int {
        let elapsed = ContinuousClock.now - start
        let ms = Int(elapsed.components.seconds * 1_000) + Int(elapsed.components.attoseconds / 1_000_000_000_000_000)
        return max(1, ms)
    }

    private func buildTextReport(context: ProbeReportContext) -> String {
        let iso = ISO8601DateFormatter()
        var lines: [String] = [
            "=== RiderCam Sanitized Protocol Probe Report ===",
            "Generated: \(iso.string(from: context.generatedAt))",
            "Local Network Permission: \(context.localNetworkStatus.rawValue)",
            "Active Interface: \(context.activeInterface)",
            "Target Gateway IP: \(context.gatewayIP)",
            "HTTP Port 80 Reachable: \(context.port80Reachable ? "Yes (\(context.port80LatencyMs ?? 0) ms)" : "No")",
            "Keep-Alive: \(PrivacySanitizer.sanitize(context.keepAliveSummary))",
            "--- Endpoints ---"
        ]

        for result in context.results {
            lines.append("[\(result.name)] GET \(result.path) -> \(result.statusBadgeLabel) (\(result.latencyMs) ms)")
            if !result.sanitizedSnippet.isEmpty {
                lines.append("  Snippet: \(result.sanitizedSnippet)")
            }
        }

        return PrivacySanitizer.sanitize(lines.joined(separator: "\n"))
    }

    private func buildJSONReport(context: ProbeReportContext) -> String {
        let iso = ISO8601DateFormatter()
        let endpointObjects: [[String: Any]] = context.results.map { item in
            [
                "name": item.name,
                "path": item.path,
                "statusCode": item.statusCode as Any,
                "classification": item.statusBadgeLabel,
                "latencyMs": item.latencyMs,
                "headers": item.sanitizedHeaders,
                "snippet": item.sanitizedSnippet
            ]
        }

        let payload: [String: Any] = [
            "generatedAt": iso.string(from: context.generatedAt),
            "localNetworkPermission": context.localNetworkStatus.rawValue,
            "activeInterface": context.activeInterface,
            "gatewayIP": context.gatewayIP,
            "port80Reachable": context.port80Reachable,
            "port80LatencyMs": context.port80LatencyMs as Any,
            "keepAliveSummary": PrivacySanitizer.sanitize(context.keepAliveSummary),
            "endpoints": endpointObjects
        ]

        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let rawJSON = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return PrivacySanitizer.sanitize(rawJSON)
    }
}

private struct ProbeReportContext {
    let generatedAt: Date
    let localNetworkStatus: LocalNetworkPermissionStatus
    let activeInterface: String
    let gatewayIP: String
    let port80Reachable: Bool
    let port80LatencyMs: Int?
    let keepAliveSummary: String
    let results: [ProbeEndpointResult]
}
