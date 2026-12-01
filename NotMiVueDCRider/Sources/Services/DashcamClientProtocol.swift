import Foundation

/// Protocol abstracting all MiVue dashcam networking so real HTTP and Demo Mode share one UI & state machine.
protocol DashcamClientProtocol: Sendable {
    var latestRecordingState: Bool? { get async }
    func connect(gatewayIP: String) async throws -> DashcamDeviceInfo
    func disconnect() async
    func sendKeepAlive() async throws -> TimeInterval
    func fetchMediaList() async throws -> [MediaItem]
    func downloadMedia(
        _ item: MediaItem,
        to stagedURL: URL,
        progress: @escaping @Sendable (Double, Double) -> Void
    ) async throws
    func fetchSettings() async throws -> [CameraSetting]
    func updateSetting(_ settingID: String, value: String) async throws -> CameraSetting
    func captureSnapshot() async throws -> MediaItem
    func lockCurrentEvent() async throws
    func syncClock(to date: Date) async throws
    func toggleRecording() async throws -> Bool?
    func formatSDCard() async throws
}
