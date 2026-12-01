import Foundation
import Observation
import SwiftUI
import UIKit

/// Top-level canonical 3-tab destinations.
enum AppTab: Hashable, Sendable {
    case liveView
    case library
    case camera
}

/// Central `@Observable` application state coordinator for connection, keep-alive, media, downloads, settings, and probing.
@MainActor
@Observable
final class AppStore {
    // MARK: - Navigation & Sheets
    var selectedTab: AppTab = .liveView
    var libraryScope: MediaLibraryScope = .onCamera
    var isGuidedConnectPresented = false
    var isDiagnosticsPresented = false
    var isConnectionPopoverPresented = false

    // MARK: - Connection & Network
    var connectionState: ConnectionState = .disconnected
    var localNetworkStatus: LocalNetworkPermissionStatus = .unknown
    var wifiInterfaceInfo: WiFiInterfaceInfo?
    var customGatewayOverride: String = ""
    var port80Reachable: Bool = false
    var port80LatencyMs: Int?

    // MARK: - User Preferences
    var isDemoMode: Bool = false
    var defaultViewMode: CameraViewMode = .dual
    var autoHideHUDSeconds: Int = 5
    var keepScreenAwakeInLiveView: Bool = true

    var selectedTheme: AppTheme {
        get { ThemeStore.shared.selectedTheme }
        set { ThemeStore.shared.selectedTheme = newValue }
    }

    // MARK: - Media & Downloads
    var onCameraMedia: [MediaItem] = []
    var savedInFilesMedia: [MediaItem] = []
    var downloadQueue: [DownloadItem] = []
    var isLoadingCameraMedia = false

    // MARK: - Camera Settings & Diagnostics
    var cameraSettings: [CameraSetting] = []
    var isUpdatingSettingID: String?
    var isFormattingSD = false
    var lastClockSyncLabel: String?
    var lastProbeReport: ProbeReport?
    var liveProbeResults: [ProbeEndpointResult] = []
    var isProbing = false
    var toastMessage: String?

    // MARK: - Dependencies
    let gatewayDiscovery: GatewayDiscoveryProviding
    let probeService: ProtocolProbeService
    let storageService: FilesStorageProviding
    let keepAliveManager: KeepAliveManager

    private let liveClient: DashcamClientProtocol
    private let mockClient: DashcamClientProtocol
    var activeDownloadTasks: [String: Task<Void, Never>] = [:]
    var downloadsPaused = false
    var isLiveViewVisible = false

    init(
        gatewayDiscovery: GatewayDiscoveryProviding = GatewayDiscoveryService(),
        probeService: ProtocolProbeService = ProtocolProbeService(),
        storageService: FilesStorageProviding = FilesStorageService(),
        liveClient: DashcamClientProtocol = LiveHTTPDashcamClient(),
        mockClient: DashcamClientProtocol = MockDashcamClient(),
        keepAliveManager: KeepAliveManager? = nil
    ) {
        self.gatewayDiscovery = gatewayDiscovery
        self.probeService = probeService
        self.storageService = storageService
        self.liveClient = liveClient
        self.mockClient = mockClient
        self.keepAliveManager = keepAliveManager ?? KeepAliveManager(interval: .fifteenSeconds)

        try? storageService.ensureDirectoryStructure()
        refreshSavedMedia()
        refreshWiFiEnvironment()
    }

    var activeClient: DashcamClientProtocol {
        isDemoMode ? mockClient : liveClient
    }

    var detectedGatewayDisplay: String {
        let override = customGatewayOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        if GatewayDiscoveryService.isValidIPv4(override) {
            return override
        }
        return gatewayDiscovery.rankedCandidateGateways(manualOverride: nil).first ?? "192.168.0.1"
    }

    var shouldShowCameraAlertBadge: Bool {
        switch connectionState {
        case .localNetworkDenied, .keepAliveWarning:
            return true
        default:
            return false
        }
    }

    // MARK: - Environment & Connection

    func refreshWiFiEnvironment() {
        wifiInterfaceInfo = gatewayDiscovery.inspectActiveWiFiInterface()
    }

    func updateKeepAliveInterval(_ interval: KeepAliveInterval) {
        keepAliveManager.updateInterval(interval)
    }

    func connectToCamera(enableDemoMode: Bool? = nil) async {
        if let enableDemoMode {
            isDemoMode = enableDemoMode
        }

        refreshWiFiEnvironment()
        let candidates: [String]
        if isDemoMode {
            candidates = ["192.72.1.1"]
        } else {
            candidates = gatewayDiscovery.rankedCandidateGateways(manualOverride: customGatewayOverride)
        }

        connectionState = .connecting(step: "Checking Wi-Fi interface…")

        for gateway in candidates {
            connectionState = .connecting(step: "Probing \(gateway):80…")
            do {
                let info = try await activeClient.connect(gatewayIP: gateway)
                localNetworkStatus = .granted
                port80Reachable = true
                connectionState = .connected(deviceInfo: info)
                startKeepAliveLoop(for: info)
                await loadConnectedCameraData()
                showToast(info.isDemoMode ? "Demo camera connected" : "Connected to MiVue")
                return
            } catch let error as DashcamServiceError where error == .localNetworkDenied {
                localNetworkStatus = .denied
                connectionState = .localNetworkDenied
                return
            } catch {
                continue
            }
        }

        port80Reachable = false
        connectionState = .disconnected
        showToast("Camera not reachable on HTTP :80. Check MiVue Wi-Fi.")
    }

    func disconnectCamera() async {
        keepAliveManager.stop()
        await activeClient.disconnect()
        connectionState = .disconnected
        onCameraMedia = []
        cameraSettings = []
        syncIdleTimer()
    }

    func syncIdleTimer() {
        let keepAwakeForLiveView = isLiveViewVisible
            && keepScreenAwakeInLiveView
            && connectionState.isConnectedOrWarning
        let keepAwakeForDownloads = !activeDownloadTasks.isEmpty
        UIApplication.shared.isIdleTimerDisabled = keepAwakeForLiveView || keepAwakeForDownloads
    }

    func retryKeepAliveNow() async {
        let success = await keepAliveManager.performSinglePing()
        if success, case .keepAliveWarning(let info, _) = connectionState {
            connectionState = .connected(deviceInfo: info)
            showToast("Keep-alive restored")
        } else if !success {
            showToast("Heartbeat failed — check camera Wi-Fi")
        }
    }

    private func startKeepAliveLoop(for deviceInfo: DashcamDeviceInfo) {
        let client = activeClient
        keepAliveManager.start(
            pingHandler: { [weak self] in
                let rtt = try await client.sendKeepAlive()
                let updatedRecording = await client.latestRecordingState
                await self?.applyLatestRecordingState(updatedRecording)
                return rtt
            },
            onTimeoutRiskChanged: { [weak self] isRisk, elapsed in
                guard let self else { return }
                let activeInfo = self.connectionState.activeDeviceInfo ?? deviceInfo
                if isRisk {
                    self.connectionState = .keepAliveWarning(deviceInfo: activeInfo, secondsSinceAck: elapsed)
                } else if case .keepAliveWarning(let currentInfo, _) = self.connectionState {
                    self.connectionState = .connected(deviceInfo: currentInfo)
                }
            }
        )
    }

    private func applyLatestRecordingState(_ updatedRecording: Bool?) {
        guard let updatedRecording else { return }
        switch connectionState {
        case .connected(var info) where info.isRecording != updatedRecording:
            info.isRecording = updatedRecording
            connectionState = .connected(deviceInfo: info)
        case .keepAliveWarning(var info, let elapsed) where info.isRecording != updatedRecording:
            info.isRecording = updatedRecording
            connectionState = .keepAliveWarning(deviceInfo: info, secondsSinceAck: elapsed)
        default:
            break
        }
    }

    func loadConnectedCameraData() async {
        isLoadingCameraMedia = true
        defer { isLoadingCameraMedia = false }

        async let mediaTask = activeClient.fetchMediaList()
        async let settingsTask = activeClient.fetchSettings()

        if let fetchedMedia = try? await mediaTask {
            onCameraMedia = fetchedMedia.map { item in
                var copy = item
                copy.localFileURL = storageService.existingLocalURL(for: item)
                return copy
            }
        }

        if let fetchedSettings = try? await settingsTask {
            cameraSettings = fetchedSettings
        }
    }

    // MARK: - Media & Files Storage

    func refreshSavedMedia() {
        savedInFilesMedia = (try? storageService.listSavedMedia()) ?? []
        syncLocalURLsOntoCameraMedia()
    }

    private func syncLocalURLsOntoCameraMedia() {
        onCameraMedia = onCameraMedia.map { item in
            var copy = item
            copy.localFileURL = storageService.existingLocalURL(for: item)
            return copy
        }
    }

    func deleteSavedMedia(_ items: [MediaItem]) {
        for item in items {
            if let url = item.localFileURL {
                try? storageService.deleteFile(at: url)
            }
        }
        refreshSavedMedia()
    }

    func deleteAllSavedMedia() {
        try? storageService.deleteAllSavedMedia()
        refreshSavedMedia()
        showToast("Deleted all saved clips")
    }

    var localStorageUsedFormatted: String {
        ByteCountFormatter.string(fromByteCount: storageService.totalUsedBytes(), countStyle: .file)
    }

    // MARK: - Live Actions & Camera Settings

    func captureSnapshot() async {
        guard let info = connectionState.activeDeviceInfo, info.capabilities.supportsSnapshot else {
            showToast("Not available on this firmware.")
            return
        }
        do {
            let photo = try await activeClient.captureSnapshot()
            onCameraMedia.insert(photo, at: 0)
            showToast("Photo saved on camera")
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func lockCurrentEvent() async {
        guard let info = connectionState.activeDeviceInfo, info.capabilities.supportsEventLock else {
            showToast("Not available on this firmware.")
            return
        }
        do {
            try await activeClient.lockCurrentEvent()
            await loadConnectedCameraData()
            showToast("Event Clip Protected")
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func updateCameraSetting(_ settingID: String, value: String) async {
        isUpdatingSettingID = settingID
        defer { isUpdatingSettingID = nil }
        do {
            let updated = try await activeClient.updateSetting(settingID, value: value)
            if let index = cameraSettings.firstIndex(where: { $0.id == settingID }) {
                cameraSettings[index] = updated
            }
            showToast("Setting updated")
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func syncCameraClock() async {
        guard let info = connectionState.activeDeviceInfo, info.capabilities.supportsClockSync else {
            showToast("Not available on this firmware.")
            return
        }
        let now = Date()
        do {
            try await activeClient.syncClock(to: now)
            let formatter = DateFormatter()
            formatter.timeStyle = .short
            lastClockSyncLabel = "Synced to \(formatter.string(from: now))"
            showToast(lastClockSyncLabel)
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func toggleCameraRecording() async {
        do {
            let updatedRecording = try await activeClient.toggleRecording()
            applyLatestRecordingState(updatedRecording)
            if let updatedRecording {
                showToast(updatedRecording ? "Recording started" : "Camera in Standby")
            } else {
                showToast("Recording toggle sent")
            }
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func formatSDCard() async {
        guard let info = connectionState.activeDeviceInfo, info.capabilities.supportsFormatSD else {
            showToast("Not available on this firmware.")
            return
        }
        isFormattingSD = true
        defer { isFormattingSD = false }
        do {
            try await activeClient.formatSDCard()
            onCameraMedia = []
            showToast("microSD card formatted")
        } catch {
            showToast(error.localizedDescription)
        }
    }

    // MARK: - Protocol Probe Diagnostics

    func runSafeEndpointProbe() async {
        guard !isProbing else { return }
        isProbing = true
        lastProbeReport = nil
        liveProbeResults = []
        refreshWiFiEnvironment()

        let gateway = detectedGatewayDisplay
        let interfaceLabel = wifiInterfaceInfo.map { "\($0.interfaceName) (\($0.localIP))" } ?? "None"

        let report = await probeService.runSafeProbe(
            gatewayIP: gateway,
            localNetworkStatus: localNetworkStatus,
            activeInterface: interfaceLabel,
            keepAliveSummary: keepAliveManager.diagnosticReportSummary,
            includeRTSPProbes: true
        ) { [weak self] result in
            Task { @MainActor [weak self] in
                self?.liveProbeResults.append(result)
            }
        }

        lastProbeReport = report
        port80Reachable = report.port80Reachable
        port80LatencyMs = report.port80LatencyMs
        isProbing = false
    }

    // MARK: - System Deep Links & Helpers

    func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    func openDocumentsInFilesApp() {
        let documentsURL = storageService.baseDocumentsURL
        if let sharedURL = URL(string: "shareddocuments://\(documentsURL.path)") {
            UIApplication.shared.open(sharedURL) { [weak self] success in
                if !success {
                    Task { @MainActor in
                        self?.showToast("Open Apple Files → On My iPhone/iPad → RiderCam")
                    }
                }
            }
        }
    }

    func jumpToSavedInFiles() {
        libraryScope = .savedInFiles
        selectedTab = .library
    }

    func showToast(_ message: String?) {
        toastMessage = message
        guard let message else { return }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.6))
            if self?.toastMessage == message {
                self?.toastMessage = nil
            }
        }
    }
}
