import Foundation

/// Parsed response from `/cgi-bin/Config.cgi`.
enum AITCGIResponse: Equatable, Sendable {
    case ok(properties: [String: String], orderedKeys: [String])
    case errorCode(code: Int, message: String)
    case documentNotFound
    case unrecognized(raw: String)
}

/// Metadata table entry for known `Camera.Menu.*` keys on AIT MiVue firmware.
private struct MenuKeyDescriptor {
    let group: CameraSettingGroup
    let title: String
    let subtitle: String?
    let systemImage: String
    let warningNote: String?
    let sortPriority: Int
}

/// Parses AIT MiVue HTTP CGI `0\nOK` responses, `703` errors, dynamic `Camera.Menu.*` options, and XML media directories.
enum AITProtocolParser {
    // MARK: - CGI Key=Value Parser

    static func parseCGIResponse(_ data: Data) -> AITCGIResponse {
        guard let rawText = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1) else {
            return .unrecognized(raw: "<binary \(data.count) bytes>")
        }

        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        if HTTPResponseClassifier.isDocumentNotFoundPayload(trimmed) {
            return .documentNotFound
        }

        let lines = trimmed
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        guard let firstLine = lines.first else {
            return .unrecognized(raw: trimmed)
        }

        if let code = Int(firstLine), code != 0 {
            let message = lines.dropFirst().joined(separator: " ")
            return .errorCode(code: code, message: message.isEmpty ? "CGI Error \(code)" : message)
        }

        guard let bodyLines = extractBodyLines(from: lines) else {
            return .unrecognized(raw: trimmed)
        }

        return parseKeyValueLines(bodyLines)
    }

    private static func extractBodyLines(from lines: [String]) -> ArraySlice<String>? {
        guard let firstLine = lines.first else { return nil }
        if firstLine == "0" {
            if lines.count >= 2 && lines[1].uppercased() == "OK" {
                return lines.dropFirst(2)
            }
            return lines.dropFirst(1)
        }
        if firstLine.uppercased() == "OK" {
            return lines.dropFirst(1)
        }
        if lines.allSatisfy({ $0.contains("=") }) {
            return lines[...]
        }
        return nil
    }

    private static func parseKeyValueLines(_ bodyLines: ArraySlice<String>) -> AITCGIResponse {
        var properties: [String: String] = [:]
        var orderedKeys: [String] = []
        for line in bodyLines {
            guard let eqIndex = line.firstIndex(of: "=") else { continue }
            let key = String(line[..<eqIndex]).trimmingCharacters(in: .whitespaces)
            let valueStart = line.index(after: eqIndex)
            let value = String(line[valueStart...]).trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else { continue }
            if properties[key] == nil {
                orderedKeys.append(key)
            }
            properties[key] = value
        }
        return .ok(properties: properties, orderedKeys: orderedKeys)
    }

    // MARK: - Device Info & Capabilities

    static func parseDeviceInfo(properties: [String: String], gatewayIP: String) -> DashcamDeviceInfo {
        let model = value(forSuffix: "Vendor.DeviceInfo.Model", in: properties) ?? "MiVue Rider DC Pro"
        let firmware = value(forSuffix: "Vendor.DeviceInfo.Version.Firmware", in: properties) ?? "AIT Firmware"
        let platform = value(forSuffix: "Vendor.DeviceInfo.Platform", in: properties)

        let recordStateRaw = value(forSuffix: "Camera.Preview.MJPEG.status.record", in: properties)?.lowercased()
        let isRecording: Bool?
        switch recordStateRaw {
        case "recording": isRecording = true
        case "standby", "idle", "stop": isRecording = false
        default: isRecording = nil
        }

        let previewMode = value(forSuffix: "Camera.Preview.MJPEG.status.mode", in: properties)
        let externalPowerRaw = value(forSuffix: "ExternalPowerExist", in: properties)?.lowercased()
        let externalPower: Bool? = externalPowerRaw.map { $0 == "yes" || $0 == "1" || $0 == "true" }
        let batteryStage = value(forSuffix: "BatteryStageInfo", in: properties)

        let supportsDualURL = isTruthy(value(forSuffix: "SupportDualLiveViewURL", in: properties))
            || isTruthy(value(forSuffix: "SwitchCam", in: properties))
        let hasMenuProperties = properties.keys.contains {
            $0.hasPrefix("Camera.Menu.") && !$0.hasPrefix("Camera.Menu.List.")
        }

        let capabilities = DashcamCapabilities(
            supportsDualStream: supportsDualURL,
            supportsSnapshot: false,
            supportsEventLock: false,
            supportsRecordingStatus: isRecording != nil,
            supportsSettingsWrite: hasMenuProperties,
            supportsFormatSD: false,
            supportsClockSync: true
        )

        let capabilityFlagKeys = [
            "LiveView", "SupportMjpegStream", "SupportDualLiveViewURL", "SupportRtspFilePreview",
            "SwitchCam", "SupportDualCamEV", "SupportGPS", "ExternalPowerExist", "BatteryStageInfo",
            "SDType1", "SDType2"
        ]
        var capFlags: [String: String] = [:]
        for key in capabilityFlagKeys {
            if let val = value(forSuffix: key, in: properties) {
                capFlags[key] = val
            }
        }

        let rawSSID = value(forSuffix: "Net.WIFI_AP.SSID", in: properties) ?? "MiVue_[REDACTED]"
        let sanitizedSSID = PrivacySanitizer.sanitize(rawSSID)

        return DashcamDeviceInfo(
            model: model,
            firmwareVersion: firmware,
            gatewayIP: gatewayIP,
            ssidDisplay: sanitizedSSID,
            isRecording: isRecording,
            sdCardStorage: nil,
            capabilities: capabilities,
            isDemoMode: false,
            platform: platform,
            batteryStage: batteryStage,
            externalPower: externalPower,
            previewMode: previewMode,
            capabilityFlags: capFlags
        )
    }

    // MARK: - Dynamic Camera.Menu.* Settings

    static func parseMenuSettings(properties: [String: String]) -> [CameraSetting] {
        var result: [CameraSetting] = []
        let menuPrefix = "Camera.Menu."
        let listPrefix = "Camera.Menu.List."

        for (fullKey, currentValue) in properties {
            guard fullKey.hasPrefix(menuPrefix), !fullKey.hasPrefix(listPrefix) else { continue }
            let shortKey = String(fullKey.dropFirst(menuPrefix.count))
            guard !shortKey.isEmpty, !shortKey.contains(".") else { continue }

            let descriptor = menuDescriptors[shortKey] ?? MenuKeyDescriptor(
                group: .wifiSystem,
                title: humanizeMenuKey(shortKey),
                subtitle: nil,
                systemImage: "slider.horizontal.3",
                warningNote: nil,
                sortPriority: 999
            )

            let listRaw = properties["\(listPrefix)\(shortKey)"] ?? ""
            let options = listRaw
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }

            let kind: CameraSettingKind
            if options.isEmpty {
                kind = .info(value: currentValue)
            } else if isBinaryOnOffOptions(options) {
                let isOn = currentValue.uppercased() == "ON" || currentValue == "1" || currentValue.lowercased() == "true"
                kind = .toggle(isOn: isOn)
            } else {
                let mergedOptions = options.contains(currentValue) || currentValue.isEmpty
                    ? options
                    : [currentValue] + options
                kind = .picker(options: mergedOptions, selected: currentValue)
            }

            let availability: SettingAvailability = options.isEmpty
                ? .readOnly(reason: "Reported by firmware")
                : .supported

            result.append(
                CameraSetting(
                    id: shortKey,
                    group: descriptor.group,
                    title: descriptor.title,
                    subtitle: descriptor.subtitle,
                    systemImage: descriptor.systemImage,
                    kind: kind,
                    availability: availability,
                    warningNote: descriptor.warningNote
                )
            )
        }

        appendWiFiAPInfoSettings(from: properties, into: &result)

        return result.sorted { lhs, rhs in
            let p1 = menuDescriptors[lhs.id]?.sortPriority ?? 999
            let p2 = menuDescriptors[rhs.id]?.sortPriority ?? 999
            if p1 != p2 { return p1 < p2 }
            return lhs.title < rhs.title
        }
    }

    private static func appendWiFiAPInfoSettings(
        from properties: [String: String],
        into result: inout [CameraSetting]
    ) {
        if let rawSSID = value(forSuffix: "Net.WIFI_AP.SSID", in: properties) {
            result.append(
                CameraSetting(
                    id: "wifi_ap_ssid",
                    group: .wifiSystem,
                    title: "Camera Wi-Fi SSID",
                    subtitle: nil,
                    systemImage: "wifi",
                    kind: .info(value: PrivacySanitizer.sanitize(rawSSID)),
                    availability: .readOnly(reason: "Redacted for privacy"),
                    warningNote: nil
                )
            )
        }

        if properties.keys.contains(where: { $0.hasPrefix("Net.WIFI_AP.") && $0.lowercased().contains("key") }) {
            result.append(
                CameraSetting(
                    id: "wifi_ap_key",
                    group: .wifiSystem,
                    title: "Camera Wi-Fi Passphrase",
                    subtitle: nil,
                    systemImage: "key.fill",
                    kind: .info(value: "••••••••"),
                    availability: .readOnly(reason: "Hidden by app privacy policy"),
                    warningNote: nil
                )
            )
        }
    }

    // MARK: - Media Directory XML Parser

    static func parseMediaDirectoryXML(_ data: Data, gatewayIP: String) -> [MediaItem] {
        let delegate = AITDirectoryXMLParserDelegate(gatewayIP: gatewayIP)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.items
    }

    static func channel(fromRemotePath path: String) -> CameraChannel {
        let upper = path.uppercased()
        if upper.contains("/F/") { return .front }
        if upper.contains("/R/") { return .rear }

        let filename = (path as NSString).lastPathComponent
        let stem = (filename as NSString).deletingPathExtension.uppercased()
        if stem.hasSuffix("R") { return .rear }
        if stem.hasSuffix("F") { return .front }
        return .front
    }

    static func mediaKind(fromRemotePath path: String, format: String?) -> MediaKind {
        let lowerPath = path.lowercased()
        let lowerExt = (format ?? (path as NSString).pathExtension).lowercased()
        if lowerPath.contains("/event/") {
            return .event
        }
        if lowerExt == "jpg" || lowerExt == "jpeg" || lowerExt == "heic" {
            return .photo
        }
        return .loop
    }

    /// Formats a `Date` for AIT `TimeSettings`: `YYYY%24MM%24DD%24HH%24MM%24SS`.
    static func formatTimeSettingsValue(for date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy'$'MM'$'dd'$'HH'$'mm'$'ss"
        let raw = formatter.string(from: date)
        return raw.replacingOccurrences(of: "$", with: "%24")
    }

    // MARK: - Helpers

    private static func value(forSuffix suffix: String, in properties: [String: String]) -> String? {
        if let exact = properties[suffix], !exact.isEmpty {
            return exact
        }
        return properties.first {
            ($0.key == suffix || $0.key.hasSuffix(".\(suffix)")) && !$0.value.isEmpty
        }?.value
    }

    private static func isTruthy(_ value: String?) -> Bool {
        guard let lower = value?.trimmingCharacters(in: .whitespaces).lowercased() else { return false }
        return lower == "yes" || lower == "true" || lower == "1" || lower == "on"
    }

    private static func isBinaryOnOffOptions(_ options: [String]) -> Bool {
        guard options.count == 2 else { return false }
        let normalized = Set(options.map { $0.uppercased() })
        return normalized == ["ON", "OFF"]
    }

    private static func humanizeMenuKey(_ key: String) -> String {
        var spaced = ""
        for char in key {
            if char.isUppercase, let last = spaced.last, last.isLowercase {
                spaced.append(" ")
            }
            spaced.append(char)
        }
        return spaced
    }

    private static let menuDescriptors: [String: MenuKeyDescriptor] = [
        "VideoClipTime": MenuKeyDescriptor(
            group: .recording,
            title: "Loop Clip Duration",
            subtitle: nil,
            systemImage: "repeat",
            warningNote: nil,
            sortPriority: 10
        ),
        "GSensor": MenuKeyDescriptor(
            group: .recording,
            title: "G-Sensor Sensitivity",
            subtitle: nil,
            systemImage: "waveform.path.ecg",
            warningNote: nil,
            sortPriority: 20
        ),
        "Triplapse": MenuKeyDescriptor(
            group: .recording,
            title: "TripLapse",
            subtitle: nil,
            systemImage: "timelapse",
            warningNote: nil,
            sortPriority: 30
        ),
        "StorageAllocation": MenuKeyDescriptor(
            group: .recording,
            title: "Storage Allocation",
            subtitle: nil,
            systemImage: "sdcard.fill",
            warningNote: nil,
            sortPriority: 40
        ),
        "STR": MenuKeyDescriptor(
            group: .recording,
            title: "Quick Resume (STR)",
            subtitle: nil,
            systemImage: "bolt.fill",
            warningNote: nil,
            sortPriority: 50
        ),
        "VideoRes": MenuKeyDescriptor(
            group: .videoQuality,
            title: "Video Resolution & FPS",
            subtitle: nil,
            systemImage: "video.badge.waveform",
            warningNote: "Changing resolution may briefly restart recording.",
            sortPriority: 110
        ),
        "EV": MenuKeyDescriptor(
            group: .videoQuality,
            title: "Front Exposure (EV)",
            subtitle: nil,
            systemImage: "sun.max.fill",
            warningNote: nil,
            sortPriority: 120
        ),
        "REV": MenuKeyDescriptor(
            group: .videoQuality,
            title: "Rear Exposure (EV)",
            subtitle: nil,
            systemImage: "sun.min.fill",
            warningNote: nil,
            sortPriority: 130
        ),
        "Flicker": MenuKeyDescriptor(
            group: .videoQuality,
            title: "Anti-Flicker",
            subtitle: nil,
            systemImage: "lightbulb.fill",
            warningNote: nil,
            sortPriority: 140
        ),
        "StampType": MenuKeyDescriptor(
            group: .videoQuality,
            title: "Video Stamp",
            subtitle: nil,
            systemImage: "text.below.photo",
            warningNote: nil,
            sortPriority: 150
        ),
        "SpeedStamp": MenuKeyDescriptor(
            group: .videoQuality,
            title: "Speed Stamp",
            subtitle: nil,
            systemImage: "speedometer",
            warningNote: nil,
            sortPriority: 160
        ),
        "SndRecord": MenuKeyDescriptor(
            group: .audioAlerts,
            title: "Microphone Audio",
            subtitle: nil,
            systemImage: "mic.fill",
            warningNote: nil,
            sortPriority: 210
        ),
        "DistanceUnit": MenuKeyDescriptor(
            group: .wifiSystem,
            title: "Distance Unit",
            subtitle: nil,
            systemImage: "ruler.fill",
            warningNote: nil,
            sortPriority: 310
        ),
        "RtcGps": MenuKeyDescriptor(
            group: .wifiSystem,
            title: "GPS Time Sync",
            subtitle: nil,
            systemImage: "location.fill",
            warningNote: nil,
            sortPriority: 320
        ),
        "RtcTimezone": MenuKeyDescriptor(
            group: .wifiSystem,
            title: "Timezone",
            subtitle: nil,
            systemImage: "globe",
            warningNote: nil,
            sortPriority: 330
        ),
        "RtcDaylight": MenuKeyDescriptor(
            group: .wifiSystem,
            title: "Daylight Saving",
            subtitle: nil,
            systemImage: "clock.fill",
            warningNote: nil,
            sortPriority: 340
        )
    ]
}

// MARK: - XMLParser Delegate

private final class AITDirectoryXMLParserDelegate: NSObject, XMLParserDelegate {
    private let gatewayIP: String
    private(set) var items: [MediaItem] = []

    private var insideFile = false
    private var currentElement = ""
    private var currentText = ""

    private var fileName = ""
    private var fileFormat = ""
    private var fileSize: Int64 = 0
    private var fileTime = ""

    init(gatewayIP: String) {
        self.gatewayIP = gatewayIP
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        currentElement = elementName.lowercased()
        currentText = ""
        if currentElement == "file" {
            insideFile = true
            fileName = ""
            fileFormat = ""
            fileSize = 0
            fileTime = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if insideFile {
            currentText += string
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let lower = elementName.lowercased()
        guard insideFile else { return }

        let value = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        switch lower {
        case "name":
            fileName = value
        case "format":
            fileFormat = value
        case "size":
            fileSize = Int64(value) ?? 0
        case "time":
            fileTime = value
        case "file":
            insideFile = false
            appendCurrentFile()
        default:
            break
        }
    }

    private func appendCurrentFile() {
        guard !fileName.isEmpty else { return }

        let normalizedPath = fileName.hasPrefix("/") ? fileName : "/\(fileName)"
        let channel = AITProtocolParser.channel(fromRemotePath: normalizedPath)
        let kind = AITProtocolParser.mediaKind(fromRemotePath: normalizedPath, format: fileFormat)
        let createdAt = Self.xmlDateFormatter.date(from: fileTime) ?? Date()

        let encodedPath = normalizedPath.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? normalizedPath
        let remoteURL = URL(string: "http://\(gatewayIP)\(encodedPath)")
        let basename = (normalizedPath as NSString).lastPathComponent

        items.append(
            MediaItem(
                id: "ait_\(normalizedPath)",
                filename: basename,
                channel: channel,
                kind: kind,
                createdAt: createdAt,
                durationSeconds: kind == .photo ? nil : 60,
                sizeBytes: fileSize,
                resolutionLabel: kind == .photo ? "Photo" : (fileFormat.isEmpty ? "MP4" : fileFormat.uppercased()),
                remoteURL: remoteURL,
                thumbnailURL: nil,
                localFileURL: nil
            )
        )
    }

    private static let xmlDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()
}
