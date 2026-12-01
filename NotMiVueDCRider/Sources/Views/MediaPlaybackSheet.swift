import AVFoundation
import AVKit
import Observation
import SwiftUI
import UIKit

/// Result of inspecting a local video file before constructing `AVPlayer`.
enum PlaybackPreflightResult: Equatable, Sendable {
    case playable(URL)
    case failed(String)
}

/// Validates saved video files asynchronously before handing them to `AVPlayerViewController`.
enum PlaybackPreflight {
    static func inspectVideo(at url: URL) async -> PlaybackPreflightResult {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return .failed("Video file could not be found on disk.")
        }

        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let fileSize = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        guard fileSize > 0 else {
            return .failed("Video file is empty (0 bytes).")
        }

        let asset = AVURLAsset(url: url)
        do {
            let isPlayable = try await asset.load(.isPlayable)
            let tracks = try await asset.load(.tracks)
            let hasVideoTrack = tracks.contains { $0.mediaType == .video }
            guard isPlayable, hasVideoTrack else {
                return .failed("Unsupported video format for built-in AVPlayer.")
            }
            return .playable(url)
        } catch {
            return .failed("Unable to load video track: \(error.localizedDescription)")
        }
    }
}

/// Readiness state for `VideoPlaybackController`.
enum VideoPlaybackLoadState: Equatable {
    case idle
    case loading
    case ready
    case failed(String)
}

/// Manages `AVAudioSession`, preflight inspection, `AVPlayerItem.status` observation, and clean teardown.
@MainActor
@Observable
final class VideoPlaybackController {
    private(set) var player: AVPlayer?
    private(set) var loadState: VideoPlaybackLoadState = .idle
    var playbackRate: Float = 1.0

    private var loadTask: Task<Void, Never>?
    private var statusObservation: NSKeyValueObservation?

    func loadVideo(at url: URL) {
        tearDown()
        loadState = .loading

        loadTask = Task { [weak self] in
            let preflight = await PlaybackPreflight.inspectVideo(at: url)
            guard !Task.isCancelled, let self else { return }

            switch preflight {
            case .failed(let message):
                self.loadState = .failed(message)
            case .playable(let verifiedURL):
                self.configureSessionAndPlayer(with: verifiedURL)
            }
        }
    }

    func updateRate(_ newRate: Float) {
        playbackRate = newRate
        guard loadState == .ready, let player else { return }
        if player.timeControlStatus == .playing || player.rate != 0 {
            player.playImmediately(atRate: newRate)
        }
    }

    func seek(by seconds: Double) {
        guard loadState == .ready, let player else { return }
        let current = player.currentTime()
        guard current.isValid, current.isNumeric else { return }
        let delta = CMTime(seconds: seconds, preferredTimescale: 600)
        let target = CMTimeAdd(current, delta)
        guard target.isValid, target.isNumeric else { return }
        player.seek(to: max(CMTime.zero, target))
    }

    func tearDown() {
        loadTask?.cancel()
        loadTask = nil
        statusObservation?.invalidate()
        statusObservation = nil
        player?.pause()
        player = nil
        loadState = .idle
    }

    private func configureSessionAndPlayer(with url: URL) {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .moviePlayback)
            try session.setActive(true)
        } catch {
            // Non-fatal on Simulator or when audio route is unavailable; visual playback continues.
        }

        let playerItem = AVPlayerItem(url: url)
        let avPlayer = AVPlayer(playerItem: playerItem)
        self.player = avPlayer

        statusObservation = playerItem.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            Task { @MainActor [weak self] in
                self?.handleItemStatus(item)
            }
        }
    }

    private func handleItemStatus(_ item: AVPlayerItem) {
        guard player?.currentItem === item else { return }
        switch item.status {
        case .readyToPlay:
            guard loadState != .ready else { return }
            loadState = .ready
            player?.playImmediately(atRate: playbackRate)
        case .failed:
            let message = item.error?.localizedDescription ?? "This video could not be decoded by AVPlayer."
            loadState = .failed(message)
            player?.pause()
        case .unknown:
            break
        @unknown default:
            break
        }
    }
}

/// Crash-free `AVPlayerViewController` wrapper avoiding SwiftUI `VideoPlayer` sheet/PiP/NowPlaying bugs.
struct NativeAVPlayerView: UIViewControllerRepresentable {
    let player: AVPlayer?

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.showsPlaybackControls = true
        controller.allowsPictureInPicturePlayback = false
        controller.updatesNowPlayingInfoCenter = false
        controller.exitsFullScreenWhenPlaybackEnds = false
        controller.videoGravity = .resizeAspect
        controller.player = player
        return controller
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {
        if uiViewController.player !== player {
            uiViewController.player = player
        }
    }

    static func dismantleUIViewController(_ uiViewController: AVPlayerViewController, coordinator: ()) {
        uiViewController.player = nil
    }
}

/// Built-in AVPlayer media viewer with 10s skip, speed control, and AirDrop/Share integration.
struct MediaPlaybackSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let item: MediaItem

    @State private var playbackController = VideoPlaybackController()
    @State private var isPreparingShare = false
    @State private var shareFileURL: URL?
    @State private var activeShareItem: ShareableURLItem?

    private var activeLocalURL: URL? {
        item.localFileURL ?? store.storageService.existingLocalURL(for: item) ?? shareFileURL
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                mediaStage
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(RiderColor.bgViewport)

                controlsFooter
                    .padding(RiderSpacing.md)
                    .background(RiderColor.surfaceCard)
            }
            .navigationTitle(item.formattedTimestamp)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }

                if let shareURL = activeLocalURL {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            activeShareItem = ShareableURLItem(url: shareURL)
                        } label: {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
            .sheet(item: $activeShareItem) { shareItem in
                ShareSheetActivityView(activityItems: [shareItem.url])
            }
            .onAppear {
                if item.isVideo, let localURL = activeLocalURL {
                    playbackController.loadVideo(at: localURL)
                }
            }
            .onDisappear {
                playbackController.tearDown()
            }
        }
    }

    @ViewBuilder
    private var mediaStage: some View {
        if let localURL = activeLocalURL {
            if item.isVideo {
                videoStage(localURL: localURL)
            } else if let image = UIImage(contentsOfFile: localURL.path) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                Text("Unable to decode image file.")
                    .foregroundStyle(RiderColor.hudText)
            }
        } else {
            downloadPromptStage
        }
    }

    @ViewBuilder
    private func videoStage(localURL: URL) -> some View {
        if case .failed(let message) = playbackController.loadState {
            failedVideoView(message: message, localURL: localURL)
        } else {
            ZStack {
                NativeAVPlayerView(player: playbackController.player)

                if playbackController.loadState != .ready {
                    ProgressView("Loading video…")
                        .tint(RiderColor.hudText)
                        .foregroundStyle(RiderColor.hudText)
                        .padding(RiderSpacing.md)
                        .background(RiderColor.hudScrim, in: RoundedRectangle(cornerRadius: RiderRadius.chip))
                }
            }
        }
    }

    private func failedVideoView(message: String, localURL: URL) -> some View {
        VStack(spacing: RiderSpacing.md) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 40))
                .foregroundStyle(RiderColor.statusWarning)

            Text("Unable to Play in Built-In Player")
                .font(.headline)
                .foregroundStyle(RiderColor.hudText)

            Text(message)
                .font(.subheadline)
                .foregroundStyle(RiderColor.hudText.opacity(0.8))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)

            Button {
                activeShareItem = ShareableURLItem(url: localURL)
            } label: {
                Label("Open in Another Player", systemImage: "square.and.arrow.up")
                    .font(.headline)
                    .foregroundStyle(RiderColor.onAccent)
                    .frame(maxWidth: 280, minHeight: RiderSpacing.roadsideTap)
                    .background(RiderColor.accentPrimary, in: RoundedRectangle(cornerRadius: RiderRadius.card))
            }
            .buttonStyle(.plain)
        }
        .padding(RiderSpacing.lg)
    }

    private var downloadPromptStage: some View {
        VStack(spacing: RiderSpacing.md) {
            Image(systemName: "arrow.down.doc.fill")
                .font(.system(size: 44))
                .foregroundStyle(RiderColor.accentPrimary)

            Text("Download to Files to Play Smoothly")
                .font(.headline)
                .foregroundStyle(RiderColor.hudText)

            Text(
                "Streaming high-bitrate clips over direct Wi-Fi can stall. " +
                    "Save directly to Files for smooth scrubbing and AirDrop."
            )
            .font(.subheadline)
            .foregroundStyle(RiderColor.hudText.opacity(0.75))
            .multilineTextAlignment(.center)
            .frame(maxWidth: 360)

            Button {
                Task {
                    isPreparingShare = true
                    if let downloaded = await store.downloadAndPrepareShare(for: item) {
                        shareFileURL = downloaded
                        if item.isVideo {
                            playbackController.loadVideo(at: downloaded)
                        }
                    }
                    isPreparingShare = false
                }
            } label: {
                if isPreparingShare {
                    ProgressView()
                        .tint(RiderColor.onAccent)
                        .frame(width: 240, height: RiderSpacing.roadsideTap)
                        .background(RiderColor.accentPrimary, in: RoundedRectangle(cornerRadius: RiderRadius.card))
                } else {
                    Label("Download to Files Now", systemImage: "arrow.down.circle.fill")
                        .font(.headline)
                        .foregroundStyle(RiderColor.onAccent)
                        .frame(width: 240, height: RiderSpacing.roadsideTap)
                        .background(RiderColor.accentPrimary, in: RoundedRectangle(cornerRadius: RiderRadius.card))
                }
            }
            .buttonStyle(.plain)
        }
        .padding(RiderSpacing.lg)
    }

    private var controlsFooter: some View {
        let isReady = playbackController.loadState == .ready

        return VStack(alignment: .leading, spacing: RiderSpacing.sm) {
            HStack(spacing: RiderSpacing.xs) {
                CameraChannelBadge(channel: item.channel)
                if item.isEventLocked {
                    EventLockedBadge()
                }
                Spacer()
                Text("\(item.formattedSize) • \(item.resolutionLabel)")
                    .font(RiderFont.telemetrySM)
                    .foregroundStyle(RiderColor.textSecondary)
            }

            if item.isVideo, activeLocalURL != nil {
                HStack(spacing: RiderSpacing.sm) {
                    Button {
                        playbackController.seek(by: -10)
                    } label: {
                        Label("-10s", systemImage: "gobackward.10")
                            .frame(minWidth: RiderSpacing.roadsideTap, minHeight: RiderSpacing.roadsideTap)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!isReady)

                    Button {
                        playbackController.seek(by: 10)
                    } label: {
                        Label("+10s", systemImage: "goforward.10")
                            .frame(minWidth: RiderSpacing.roadsideTap, minHeight: RiderSpacing.roadsideTap)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!isReady)

                    Spacer()

                    Picker("Speed", selection: Binding(
                        get: { playbackController.playbackRate },
                        set: { playbackController.updateRate($0) }
                    )) {
                        Text("1×").tag(Float(1.0))
                        Text("1.5×").tag(Float(1.5))
                        Text("2×").tag(Float(2.0))
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 180)
                    .disabled(!isReady)
                }
            }
        }
    }
}
