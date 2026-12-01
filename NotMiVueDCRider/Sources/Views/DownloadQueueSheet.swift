import SwiftUI

/// Docked bottom progress bar shown above the tab bar whenever transfers are queued, active, or failed.
struct DownloadQueueBannerBar: View {
    let summaryText: String
    let progress: Double
    let onExpand: () -> Void

    var body: some View {
        Button(action: onExpand) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: RiderSpacing.xs) {
                    Image(systemName: "arrow.down.circle.fill")
                        .foregroundStyle(RiderColor.accentPrimary)
                    Text(summaryText)
                        .font(RiderFont.telemetrySM)
                        .foregroundStyle(RiderColor.textPrimary)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.up")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(RiderColor.textSecondary)
                }

                ProgressView(value: progress)
                    .tint(RiderColor.accentPrimary)
            }
            .padding(.horizontal, RiderSpacing.md)
            .padding(.vertical, 10)
            .background(RiderColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RiderRadius.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: RiderRadius.card, style: .continuous)
                    .strokeBorder(RiderColor.surfaceStroke, lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.12), radius: 8, y: 2)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, RiderSpacing.md)
        .padding(.bottom, RiderSpacing.xs)
        .accessibilityLabel("Download queue: \(summaryText)")
        .accessibilityHint("Opens Download Queue manager")
    }
}

/// Full Download Queue drawer allowing pause all, retry failed, clear completed, and individual cancellation.
struct DownloadQueueSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Group {
                    Section {
                        HStack(spacing: RiderSpacing.xs) {
                            Image(systemName: "info.circle.fill")
                                .foregroundStyle(RiderColor.accentPrimary)
                            Text(
                                "Keep app open or Wi-Fi connected until downloads finish. " +
                                    "Completed clips appear in Apple Files automatically."
                            )
                            .font(.caption)
                            .foregroundStyle(RiderColor.textSecondary)
                        }
                    }

                    Section("Transfers (\(store.downloadQueue.count))") {
                        if store.downloadQueue.isEmpty {
                            Text("No transfers in queue.")
                                .foregroundStyle(RiderColor.textSecondary)
                        } else {
                            ForEach(store.downloadQueue) { entry in
                                HStack(spacing: RiderSpacing.sm) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack(spacing: 6) {
                                            CameraChannelBadge(channel: entry.mediaItem.channel)
                                            Text(entry.mediaItem.formattedTimestamp)
                                                .font(RiderFont.clipTimestamp)
                                                .lineLimit(1)
                                        }

                                        Text(statusSubtitle(for: entry.status))
                                            .font(RiderFont.telemetrySM)
                                            .foregroundStyle(statusColor(for: entry.status))

                                        if case .downloading(let progress, _) = entry.status {
                                            ProgressView(value: progress)
                                                .tint(RiderColor.accentPrimary)
                                        }
                                    }

                                    Spacer(minLength: 0)

                                    Button(role: .destructive) {
                                        store.cancelDownload(id: entry.id)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.title3)
                                            .foregroundStyle(RiderColor.textSecondary)
                                            .frame(width: RiderSpacing.minTap, height: RiderSpacing.minTap)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Remove \(entry.mediaItem.filename) from queue")
                                }
                            }
                        }
                    }

                    if !store.downloadQueue.isEmpty {
                        Section("Queue Actions") {
                            Button {
                                store.pauseAllDownloads()
                            } label: {
                                Label("Pause All", systemImage: "pause.circle")
                            }

                            Button {
                                store.retryFailedDownloads()
                            } label: {
                                Label("Retry Interrupted / Failed", systemImage: "arrow.clockwise")
                            }

                            Button {
                                store.clearCompletedDownloads()
                            } label: {
                                Label("Clear Completed", systemImage: "checkmark.circle")
                            }
                        }
                    }
                }
                .listRowBackground(RiderColor.surfaceCard)
            }
            .scrollContentBackground(.hidden)
            .background(RiderColor.bgGrouped)
            .navigationTitle("Download Queue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func statusSubtitle(for status: DownloadStatus) -> String {
        switch status {
        case .queued:
            return "Queued…"
        case .downloading(let progress, let bps):
            let mbps = bps / 1_000_000.0
            return String(format: "Downloading %d%% (%.1f MB/s)", Int((progress * 100).rounded()), mbps)
        case .paused(let reason):
            return "Paused — \(reason)"
        case .completed:
            return "Saved to Files"
        case .failed(let message):
            return "Failed: \(message)"
        }
    }

    private func statusColor(for status: DownloadStatus) -> Color {
        switch status {
        case .completed: return RiderColor.statusLive
        case .paused: return RiderColor.statusWarning
        case .failed: return RiderColor.statusError
        case .queued, .downloading: return RiderColor.textSecondary
        }
    }
}
