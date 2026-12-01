import AVKit
import SwiftUI
import UIKit

/// Built-in AVPlayer media viewer with 10s skip, speed control, and AirDrop/Share integration.
struct MediaPlaybackSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let item: MediaItem

    @State private var player: AVPlayer?
    @State private var playbackRate: Float = 1.0
    @State private var isPreparingShare = false
    @State private var shareFileURL: URL?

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
                        ShareLink(item: shareURL) {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
            .onAppear {
                configurePlayerIfAvailable()
            }
            .onDisappear {
                player?.pause()
                player = nil
            }
        }
    }

    @ViewBuilder
    private var mediaStage: some View {
        if let localURL = activeLocalURL {
            if item.isVideo {
                if let player {
                    VideoPlayer(player: player)
                        .aspectRatio(16.0 / 9.0, contentMode: .fit)
                } else {
                    ProgressView("Loading video…")
                        .tint(.white)
                }
            } else if let image = UIImage(contentsOfFile: localURL.path) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                Text("Unable to decode image file.")
                    .foregroundStyle(RiderColor.hudText)
            }
        } else {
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
                            configurePlayer(with: downloaded)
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
    }

    private var controlsFooter: some View {
        VStack(alignment: .leading, spacing: RiderSpacing.sm) {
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

            if item.isVideo, let player {
                HStack(spacing: RiderSpacing.sm) {
                    Button {
                        seek(by: -10, player: player)
                    } label: {
                        Label("-10s", systemImage: "gobackward.10")
                            .frame(minWidth: RiderSpacing.roadsideTap, minHeight: RiderSpacing.roadsideTap)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        seek(by: 10, player: player)
                    } label: {
                        Label("+10s", systemImage: "goforward.10")
                            .frame(minWidth: RiderSpacing.roadsideTap, minHeight: RiderSpacing.roadsideTap)
                    }
                    .buttonStyle(.bordered)

                    Spacer()

                    Picker("Speed", selection: $playbackRate) {
                        Text("1×").tag(Float(1.0))
                        Text("1.5×").tag(Float(1.5))
                        Text("2×").tag(Float(2.0))
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 180)
                    .onChange(of: playbackRate) { _, newRate in
                        player.rate = newRate
                    }
                }
            }
        }
    }

    private func configurePlayerIfAvailable() {
        guard item.isVideo, let localURL = activeLocalURL else { return }
        configurePlayer(with: localURL)
    }

    private func configurePlayer(with url: URL) {
        let avPlayer = AVPlayer(url: url)
        player = avPlayer
        avPlayer.play()
        avPlayer.rate = playbackRate
    }

    private func seek(by seconds: Double, player: AVPlayer) {
        let current = player.currentTime()
        let target = CMTimeAdd(current, CMTime(seconds: seconds, preferredTimescale: 600))
        player.seek(to: max(CMTime.zero, target))
    }
}
