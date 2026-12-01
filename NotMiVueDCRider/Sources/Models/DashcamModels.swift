import Foundation

/// Physical camera lens channel on the dual-channel dashcam.
enum CameraChannel: String, Codable, CaseIterable, Identifiable, Sendable {
    case front
    case rear

    var id: String { rawValue }

    var badgeTitle: String {
        switch self {
        case .front: return "FRONT"
        case .rear: return "REAR"
        }
    }

    var displayName: String {
        switch self {
        case .front: return "Front"
        case .rear: return "Rear"
        }
    }

    var symbolName: String {
        switch self {
        case .front: return "arrow.up.circle.fill"
        case .rear: return "arrow.down.circle.fill"
        }
    }
}

/// Live View display mode selectable in both Portrait and Landscape.
enum CameraViewMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case front
    case rear
    case dual

    var id: String { rawValue }

    var title: String {
        switch self {
        case .front: return "Front"
        case .rear: return "Rear"
        case .dual: return "Dual"
        }
    }

    func symbolName(isWideLayout: Bool) -> String {
        switch self {
        case .front:
            return "arrow.up.circle.fill"
        case .rear:
            return "arrow.down.circle.fill"
        case .dual:
            return isWideLayout ? "rectangle.split.2x1.fill" : "rectangle.split.1x2.fill"
        }
    }
}

/// Supported keep-alive heartbeat cadences to prevent the 180-second camera Wi-Fi idle timeout.
enum KeepAliveInterval: Int, Codable, CaseIterable, Identifiable, Sendable {
    case tenSeconds = 10
    case fifteenSeconds = 15
    case thirtySeconds = 30

    var id: Int { rawValue }

    var seconds: TimeInterval { TimeInterval(rawValue) }

    var label: String { "\(rawValue)s" }

    var displayTitle: String {
        switch self {
        case .tenSeconds: return "10s (Aggressive)"
        case .fifteenSeconds: return "15s (Default)"
        case .thirtySeconds: return "30s (Power Saver)"
        }
    }
}

/// Local Network permission status observed by the app.
enum LocalNetworkPermissionStatus: String, Sendable {
    case unknown = "Unknown"
    case granted = "Granted"
    case denied = "Denied"
}

/// Firmware capability flags derived from camera responses and `"Document Not found"` probing.
struct DashcamCapabilities: Equatable, Sendable {
    var supportsDualStream: Bool
    var supportsSnapshot: Bool
    var supportsEventLock: Bool
    var supportsRecordingStatus: Bool
    var supportsSettingsWrite: Bool
    var supportsFormatSD: Bool
    var supportsClockSync: Bool

    static let conservative = DashcamCapabilities(
        supportsDualStream: true,
        supportsSnapshot: false,
        supportsEventLock: false,
        supportsRecordingStatus: false,
        supportsSettingsWrite: false,
        supportsFormatSD: false,
        supportsClockSync: false
    )

    static let fullDemo = DashcamCapabilities(
        supportsDualStream: true,
        supportsSnapshot: true,
        supportsEventLock: true,
        supportsRecordingStatus: true,
        supportsSettingsWrite: true,
        supportsFormatSD: true,
        supportsClockSync: true
    )
}

/// microSD storage metrics reported by the camera.
struct SDCardStorageInfo: Equatable, Sendable {
    let totalBytes: Int64
    let usedBytes: Int64
    let eventsBytes: Int64

    var freeBytes: Int64 {
        max(0, totalBytes - usedBytes - eventsBytes)
    }

    var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return Double(usedBytes) / Double(totalBytes)
    }

    var eventsFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return Double(eventsBytes) / Double(totalBytes)
    }

    var formattedSummary: String {
        let total = ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .decimal)
        let consumed = ByteCountFormatter.string(fromByteCount: usedBytes + eventsBytes, countStyle: .decimal)
        return "\(consumed) / \(total)"
    }
}

/// Connected dashcam metadata.
struct DashcamDeviceInfo: Equatable, Sendable {
    let model: String
    let firmwareVersion: String
    let gatewayIP: String
    let ssidDisplay: String
    let isRecording: Bool?
    let sdCardStorage: SDCardStorageInfo?
    let capabilities: DashcamCapabilities
    let isDemoMode: Bool
    var platform: String?
    var batteryStage: String?
    var externalPower: Bool?
    var previewMode: String?
    var capabilityFlags: [String: String]
    var frontStreamURL: URL?
    var rearStreamURL: URL?

    init(
        model: String,
        firmwareVersion: String,
        gatewayIP: String,
        ssidDisplay: String,
        isRecording: Bool?,
        sdCardStorage: SDCardStorageInfo?,
        capabilities: DashcamCapabilities,
        isDemoMode: Bool,
        platform: String? = nil,
        batteryStage: String? = nil,
        externalPower: Bool? = nil,
        previewMode: String? = nil,
        capabilityFlags: [String: String] = [:],
        frontStreamURL: URL? = nil,
        rearStreamURL: URL? = nil
    ) {
        self.model = model
        self.firmwareVersion = firmwareVersion
        self.gatewayIP = gatewayIP
        self.ssidDisplay = ssidDisplay
        self.isRecording = isRecording
        self.sdCardStorage = sdCardStorage
        self.capabilities = capabilities
        self.isDemoMode = isDemoMode
        self.platform = platform
        self.batteryStage = batteryStage
        self.externalPower = externalPower
        self.previewMode = previewMode
        self.capabilityFlags = capabilityFlags
        self.frontStreamURL = frontStreamURL
        self.rearStreamURL = rearStreamURL
    }

    static let demoPreview = DashcamDeviceInfo(
        model: "MiVue Rider DC Pro",
        firmwareVersion: "V1.04.00 (Demo)",
        gatewayIP: "192.72.1.1",
        ssidDisplay: "MiVue_Demo",
        isRecording: true,
        sdCardStorage: SDCardStorageInfo(
            totalBytes: 128_000_000_000,
            usedBytes: 34_200_000_000,
            eventsBytes: 8_400_000_000
        ),
        capabilities: .fullDemo,
        isDemoMode: true,
        platform: "AIT (Demo)",
        batteryStage: "Full",
        externalPower: true,
        previewMode: "Videomode"
    )
}

/// Canonical 5-state dashcam connection model shared by Status Pill, Live View, and Camera tab.
enum ConnectionState: Equatable, Sendable {
    case disconnected
    case connecting(step: String)
    case connected(deviceInfo: DashcamDeviceInfo)
    case keepAliveWarning(deviceInfo: DashcamDeviceInfo, secondsSinceAck: TimeInterval)
    case localNetworkDenied

    var isConnectedOrWarning: Bool {
        switch self {
        case .connected, .keepAliveWarning:
            return true
        case .disconnected, .connecting, .localNetworkDenied:
            return false
        }
    }

    var activeDeviceInfo: DashcamDeviceInfo? {
        switch self {
        case .connected(let info), .keepAliveWarning(let info, _):
            return info
        case .disconnected, .connecting, .localNetworkDenied:
            return nil
        }
    }

    var pillTitle: String {
        switch self {
        case .connected(let info):
            return info.isDemoMode ? "MiVue Demo" : "MiVue Connected"
        case .connecting:
            return "Connecting…"
        case .keepAliveWarning:
            return "Idle Timeout Risk"
        case .disconnected:
            return "Not Connected"
        case .localNetworkDenied:
            return "Local Network Off"
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .connected(let info):
            return info.isDemoMode ? "MiVue Demo connected, keep-alive active" : "MiVue connected, keep-alive active"
        case .connecting(let step):
            return "Connecting to dashcam, \(step)"
        case .keepAliveWarning(_, let seconds):
            return "Idle timeout risk, \(Int(seconds)) seconds since last heartbeat"
        case .disconnected:
            return "Not connected to dashcam"
        case .localNetworkDenied:
            return "Local Network access is off"
        }
    }
}

/// Classification of dashcam media files matching Files app folder organization.
enum MediaKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case loop
    case event
    case photo

    var id: String { rawValue }

    var folderName: String {
        switch self {
        case .loop: return "Videos"
        case .event: return "Events"
        case .photo: return "Photos"
        }
    }

    var displayLabel: String {
        switch self {
        case .loop: return "Loop"
        case .event: return "Event"
        case .photo: return "Photo"
        }
    }

    var fileExtension: String {
        switch self {
        case .loop, .event: return "mp4"
        case .photo: return "jpg"
        }
    }
}

/// Library source scope (`On Camera` vs `Saved in Files`).
enum MediaLibraryScope: String, CaseIterable, Identifiable, Sendable {
    case onCamera = "On Camera"
    case savedInFiles = "Saved in Files"

    var id: String { rawValue }
}

/// Library filter chips.
enum MediaFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case loops = "Loops"
    case events = "Events"
    case photos = "Photos"
    case front = "Front"
    case rear = "Rear"

    var id: String { rawValue }

    func matches(_ item: MediaItem) -> Bool {
        switch self {
        case .all: return true
        case .loops: return item.kind == .loop
        case .events: return item.kind == .event
        case .photos: return item.kind == .photo
        case .front: return item.channel == .front
        case .rear: return item.channel == .rear
        }
    }
}

/// Sort direction for Library media items.
enum MediaSortOrder: String, CaseIterable, Identifiable, Sendable {
    case newestFirst = "Newest First"
    case oldestFirst = "Oldest First"

    var id: String { rawValue }
}

/// Represents a video clip or photo either on the camera SD card or saved locally in Files.
struct MediaItem: Identifiable, Hashable, Sendable {
    let id: String
    let filename: String
    let channel: CameraChannel
    let kind: MediaKind
    let createdAt: Date
    let durationSeconds: TimeInterval?
    let sizeBytes: Int64
    let resolutionLabel: String
    let remoteURL: URL?
    let thumbnailURL: URL?
    var localFileURL: URL?

    var isEventLocked: Bool { kind == .event }

    var isVideo: Bool { kind != .photo }

    var formattedTimestamp: String {
        Self.timestampFormatter.string(from: createdAt)
    }

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file)
    }

    var formattedDuration: String? {
        guard let durationSeconds, isVideo else { return nil }
        let total = Int(durationSeconds.rounded())
        let mins = total / 60
        let secs = total % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    private static let timestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd  HH:mm:ss"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }()
}

/// Transfer status for an item in the persistent Download Queue.
enum DownloadStatus: Equatable, Sendable {
    case queued
    case downloading(progress: Double, bytesPerSecond: Double)
    case paused(reason: String)
    case completed(localURL: URL)
    case failed(message: String)

    var isActiveOrQueued: Bool {
        switch self {
        case .queued, .downloading:
            return true
        case .paused, .completed, .failed:
            return false
        }
    }

    var progressFraction: Double {
        switch self {
        case .queued: return 0
        case .downloading(let progress, _): return min(1, max(0, progress))
        case .paused: return 0
        case .completed: return 1
        case .failed: return 0
        }
    }
}

/// Entry tracked by the Download Queue drawer.
struct DownloadItem: Identifiable, Equatable, Sendable {
    let id: String
    let mediaItem: MediaItem
    var status: DownloadStatus
    let enqueuedAt: Date
}

/// Logical grouping for Camera Settings rows.
enum CameraSettingGroup: String, CaseIterable, Identifiable, Sendable {
    case recording = "Recording"
    case videoQuality = "Video Quality"
    case audioAlerts = "Audio & Alerts"
    case wifiSystem = "Wi-Fi & System"

    var id: String { rawValue }
}

/// Availability state for firmware capability gating (including `"Document Not found"`).
enum SettingAvailability: Equatable, Sendable {
    case supported
    case readOnly(reason: String)
    case unsupported(reason: String)
    case lockedWhileRecording
}

/// Control style for a schema-driven Camera Setting.
enum CameraSettingKind: Equatable, Sendable {
    case toggle(isOn: Bool)
    case picker(options: [String], selected: String)
    case info(value: String)
}

/// Capability-aware dashcam configuration item.
struct CameraSetting: Identifiable, Equatable, Sendable {
    let id: String
    let group: CameraSettingGroup
    let title: String
    let subtitle: String?
    let systemImage: String
    var kind: CameraSettingKind
    var availability: SettingAvailability
    let warningNote: String?
}

/// HTTP payload classification returned by `HTTPResponseClassifier`.
enum HTTPPayloadKind: String, Codable, Equatable, Sendable {
    case documentNotFound = "Document Not found"
    case html = "HTML"
    case xml = "XML"
    case json = "JSON"
    case keyValue = "Key-Value"
    case plainText = "Plain Text"
    case binary = "Binary"
    case empty = "Empty"
}

/// Structured result of classifying an HTTP response from the camera.
struct HTTPClassification: Equatable, Sendable {
    let statusCode: Int
    let payloadKind: HTTPPayloadKind
    let isCapabilityUnsupported: Bool
    let summaryLabel: String
    let typedError: DashcamServiceError?
}

/// Typed networking and capability errors mapped cleanly to user-facing recovery actions.
enum DashcamServiceError: LocalizedError, Equatable, Sendable {
    case documentNotFound(endpoint: String)
    case httpError(statusCode: Int)
    case timeout
    case networkUnreachable
    case localNetworkDenied
    case invalidResponse
    case cancelled
    case storageFailure(String)

    var errorDescription: String? {
        switch self {
        case .documentNotFound:
            return "Not available on this firmware."
        case .httpError(let statusCode):
            return "Camera returned HTTP \(statusCode)."
        case .timeout:
            return "Camera connection timed out."
        case .networkUnreachable:
            return "Cannot reach camera Wi-Fi gateway."
        case .localNetworkDenied:
            return "Local Network access is turned off in iOS Settings."
        case .invalidResponse:
            return "Camera returned an unexpected response."
        case .cancelled:
            return "Operation cancelled."
        case .storageFailure(let detail):
            return "Could not save file: \(detail)"
        }
    }
}

/// Result of probing a single candidate endpoint on the dashcam HTTP server.
struct ProbeEndpointResult: Identifiable, Equatable, Sendable {
    let id: UUID
    let name: String
    let path: String
    let urlString: String
    let statusCode: Int?
    let classification: HTTPClassification?
    let errorDescription: String?
    let latencyMs: Int
    let sanitizedHeaders: [String: String]
    let sanitizedSnippet: String
    let timestamp: Date

    var statusBadgeLabel: String {
        if let classification {
            return classification.summaryLabel
        }
        return errorDescription ?? "Error"
    }

    var isHealthy200: Bool {
        guard let classification else { return false }
        return classification.statusCode == 200 && !classification.isCapabilityUnsupported
    }

    var isCapabilityUnsupported: Bool {
        classification?.isCapabilityUnsupported == true || statusCode == 404
    }
}

/// Complete privacy-sanitized diagnostic probe report ready for display, copy, or share.
struct ProbeReport: Equatable, Sendable {
    let generatedAt: Date
    let localNetworkStatus: LocalNetworkPermissionStatus
    let activeInterface: String
    let detectedGatewayIP: String
    let port80Reachable: Bool
    let port80LatencyMs: Int?
    let keepAliveSummary: String
    let results: [ProbeEndpointResult]
    let formattedTextReport: String
    let formattedJSONReport: String
}
