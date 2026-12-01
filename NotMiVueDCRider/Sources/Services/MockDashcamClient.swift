import Foundation

/// Realistic Demo Mode client allowing full Simulator & offline UX verification without physical camera hardware.
actor MockDashcamClient: DashcamClientProtocol {
    private var settings: [CameraSetting]
    private var mediaItems: [MediaItem]
    private var isConnected = false
    private var isRecording = true
    private var gatewayIP = "192.72.1.1"

    var latestRecordingState: Bool? { isRecording }

    init() {
        self.mediaItems = MockDemoFixtures.makeMediaItems()
        self.settings = MockDemoFixtures.makeSettings()
    }

    func connect(gatewayIP: String) async throws -> DashcamDeviceInfo {
        self.gatewayIP = gatewayIP
        try await Task.sleep(for: .milliseconds(350))
        isConnected = true
        return DashcamDeviceInfo(
            model: "MiVue Rider DC Pro",
            firmwareVersion: "V1.04.00 (Demo)",
            gatewayIP: gatewayIP,
            ssidDisplay: "MiVue_Demo",
            isRecording: true,
            sdCardStorage: SDCardStorageInfo(
                totalBytes: 128_000_000_000,
                usedBytes: 34_200_000_000,
                eventsBytes: 8_400_000_000
            ),
            capabilities: .fullDemo,
            isDemoMode: true
        )
    }

    func disconnect() async {
        isConnected = false
    }

    func sendKeepAlive() async throws -> TimeInterval {
        guard isConnected else { throw DashcamServiceError.networkUnreachable }
        try await Task.sleep(for: .milliseconds(35))
        return 0.035
    }

    func fetchMediaList() async throws -> [MediaItem] {
        guard isConnected else { throw DashcamServiceError.networkUnreachable }
        try await Task.sleep(for: .milliseconds(200))
        return mediaItems
    }

    func downloadMedia(
        _ item: MediaItem,
        to stagedURL: URL,
        progress: @escaping @Sendable (Double, Double) -> Void
    ) async throws {
        guard isConnected else { throw DashcamServiceError.networkUnreachable }

        let steps = 10
        for step in 1...steps {
            try Task.checkCancellation()
            try await Task.sleep(for: .milliseconds(110))
            progress(Double(step) / Double(steps), 14_200_000)
        }

        if item.kind == .photo {
            let jpegData = try MockMediaGenerator.generateSyntheticJPEG(for: item)
            try jpegData.write(to: stagedURL, options: .atomic)
        } else {
            try await MockMediaGenerator.generateSyntheticMP4(at: stagedURL, for: item)
        }
    }

    func fetchSettings() async throws -> [CameraSetting] {
        guard isConnected else { throw DashcamServiceError.networkUnreachable }
        return settings
    }

    func updateSetting(_ settingID: String, value: String) async throws -> CameraSetting {
        guard let index = settings.firstIndex(where: { $0.id == settingID }) else {
            throw DashcamServiceError.documentNotFound(endpoint: settingID)
        }
        var item = settings[index]
        if case .unsupported(let reason) = item.availability {
            throw DashcamServiceError.storageFailure(reason)
        }
        try await Task.sleep(for: .milliseconds(180))

        switch item.kind {
        case .toggle:
            item.kind = .toggle(isOn: (value == "true" || value == "1"))
        case .picker(let options, _):
            item.kind = .picker(options: options, selected: value)
        case .info:
            break
        }
        settings[index] = item
        return item
    }

    func captureSnapshot() async throws -> MediaItem {
        guard isConnected else { throw DashcamServiceError.networkUnreachable }
        try await Task.sleep(for: .milliseconds(160))
        let now = Date()
        let item = MediaItem(
            id: "demo_snap_\(UUID().uuidString)",
            filename: "SNAP_\(Int(now.timeIntervalSince1970)).jpg",
            channel: .front,
            kind: .photo,
            createdAt: now,
            durationSeconds: nil,
            sizeBytes: 2_150_000,
            resolutionLabel: "1920×1080",
            remoteURL: URL(string: "http://\(gatewayIP)/DCIM/Photo/snapshot.jpg"),
            thumbnailURL: nil,
            localFileURL: nil
        )
        mediaItems.insert(item, at: 0)
        return item
    }

    func lockCurrentEvent() async throws {
        guard isConnected else { throw DashcamServiceError.networkUnreachable }
        try await Task.sleep(for: .milliseconds(160))
        let now = Date()
        let locked = MediaItem(
            id: "demo_lock_\(UUID().uuidString)",
            filename: "EVENT_\(Int(now.timeIntervalSince1970)).mp4",
            channel: .front,
            kind: .event,
            createdAt: now,
            durationSeconds: 60,
            sizeBytes: 145_000_000,
            resolutionLabel: "1080p60",
            remoteURL: URL(string: "http://\(gatewayIP)/DCIM/Event/locked.mp4"),
            thumbnailURL: nil,
            localFileURL: nil
        )
        mediaItems.insert(locked, at: 0)
    }

    func syncClock(to date: Date) async throws {
        guard isConnected else { throw DashcamServiceError.networkUnreachable }
        try await Task.sleep(for: .milliseconds(140))
    }

    func toggleRecording() async throws -> Bool? {
        guard isConnected else { throw DashcamServiceError.networkUnreachable }
        try await Task.sleep(for: .milliseconds(140))
        isRecording.toggle()
        return isRecording
    }

    func formatSDCard() async throws {
        guard isConnected else { throw DashcamServiceError.networkUnreachable }
        try await Task.sleep(for: .milliseconds(850))
        mediaItems.removeAll()
    }
}
