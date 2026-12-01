import SwiftUI

/// Thumbnail preview for a video clip or snapshot, gracefully degrading without memory bloat.
struct MediaThumbnailView: View {
    let item: MediaItem

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.08, green: 0.11, blue: 0.17),
                    Color(red: 0.04, green: 0.05, blue: 0.08)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Image(systemName: item.isVideo ? "film" : "photo")
                .font(.title2.weight(.semibold))
                .foregroundStyle(item.channel == .front ? RiderColor.camFront : RiderColor.camRear)

            if let duration = item.formattedDuration {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Text(duration)
                            .font(RiderFont.telemetrySM)
                            .foregroundStyle(RiderColor.hudText)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(RiderColor.hudScrim, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                    .padding(6)
                }
            }
        }
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
        .background(RiderColor.bgViewport)
    }
}

/// Grid card for `LibraryView` with `52×52 pt` primary download/share targets and selection state.
struct MediaGridCard: View {
    let item: MediaItem
    let downloadStatus: DownloadStatus?
    let isSelecting: Bool
    let isSelected: Bool
    let onTap: () -> Void
    let onDownload: () -> Void
    let onCancelDownload: () -> Void
    let onOpenInFiles: () -> Void
    let onPrepareShare: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: RiderSpacing.xs) {
            ZStack(alignment: .topLeading) {
                MediaThumbnailView(item: item)
                    .clipShape(RoundedRectangle(cornerRadius: RiderRadius.chip, style: .continuous))

                HStack(spacing: RiderSpacing.xxs) {
                    CameraChannelBadge(channel: item.channel)
                    if item.isEventLocked {
                        EventLockedBadge()
                    }
                    Spacer(minLength: 0)
                    if isSelecting {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(isSelected ? RiderColor.accentPrimary : RiderColor.hudText)
                            .padding(4)
                            .background(RiderColor.hudScrim, in: Circle())
                    }
                }
                .padding(6)
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)

            Text(item.formattedTimestamp)
                .font(RiderFont.clipTimestamp)
                .foregroundStyle(RiderColor.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    Text(item.formattedSize)
                    Text("•")
                    Text(item.resolutionLabel)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.formattedSize)
                    Text(item.resolutionLabel)
                }
            }
            .font(RiderFont.telemetrySM)
            .foregroundStyle(RiderColor.textSecondary)

            HStack(spacing: RiderSpacing.sm) {
                if let localFileURL = item.localFileURL {
                    Button(action: onOpenInFiles) {
                        Label("Saved", systemImage: "folder.fill.badge.checkmark")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(RiderColor.statusLive)
                            .frame(minHeight: RiderSpacing.minTap)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Saved in Files, open folder")

                    Spacer(minLength: 0)

                    ShareLink(item: localFileURL) {
                        Label("Share", systemImage: "square.and.arrow.up")
                            .labelStyle(.iconOnly)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(RiderColor.onAccent)
                            .frame(width: RiderSpacing.roadsideTap, height: RiderSpacing.roadsideTap)
                            .background(RiderColor.accentPrimary, in: Circle())
                    }
                    .accessibilityLabel("Share or AirDrop item")
                } else {
                    Button(action: onPrepareShare) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(RiderColor.textPrimary)
                            .frame(width: RiderSpacing.minTap, height: RiderSpacing.minTap)
                            .background(RiderColor.surfaceElevated, in: Circle())
                            .overlay(Circle().strokeBorder(RiderColor.surfaceStroke, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Download and Share item")

                    Spacer(minLength: 0)

                    DownloadActionControl(
                        status: downloadStatus,
                        onDownload: onDownload,
                        onCancel: onCancelDownload
                    )
                }
            }
        }
        .padding(RiderSpacing.sm)
        .background(RiderColor.surfaceCard, in: RoundedRectangle(cornerRadius: RiderRadius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: RiderRadius.card, style: .continuous)
                .strokeBorder(isSelected ? RiderColor.accentPrimary : RiderColor.surfaceStroke, lineWidth: isSelected ? 2 : 1)
        )
    }
}

/// Compact list row variant for rapid filename/duration scanning.
struct MediaRowCard: View {
    let item: MediaItem
    let downloadStatus: DownloadStatus?
    let isSelecting: Bool
    let isSelected: Bool
    let onTap: () -> Void
    let onDownload: () -> Void
    let onCancelDownload: () -> Void
    let onOpenInFiles: () -> Void
    let onPrepareShare: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: RiderSpacing.sm) {
            if isSelecting {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(isSelected ? RiderColor.accentPrimary : RiderColor.textSecondary)
            }

            MediaThumbnailView(item: item)
                .frame(width: 120)
                .clipShape(RoundedRectangle(cornerRadius: RiderRadius.chip, style: .continuous))
                .onTapGesture(perform: onTap)

            VStack(alignment: .leading, spacing: RiderSpacing.xxs) {
                HStack(spacing: RiderSpacing.xxs) {
                    CameraChannelBadge(channel: item.channel)
                    if item.isEventLocked {
                        EventLockedBadge()
                    }
                    Spacer(minLength: 0)
                }

                Text(item.formattedTimestamp)
                    .font(RiderFont.clipTimestamp)
                    .foregroundStyle(RiderColor.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Text("\(item.formattedSize) • \(item.resolutionLabel)")
                    .font(RiderFont.telemetrySM)
                    .foregroundStyle(RiderColor.textSecondary)

                if let localFileURL = item.localFileURL {
                    HStack(spacing: RiderSpacing.sm) {
                        Button(action: onOpenInFiles) {
                            Label("Saved", systemImage: "folder.fill.badge.checkmark")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(RiderColor.statusLive)
                                .frame(minHeight: RiderSpacing.minTap)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Spacer(minLength: 0)

                        ShareLink(item: localFileURL) {
                            Label("Share", systemImage: "square.and.arrow.up")
                                .labelStyle(.iconOnly)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(RiderColor.onAccent)
                                .frame(width: RiderSpacing.roadsideTap, height: RiderSpacing.roadsideTap)
                                .background(RiderColor.accentPrimary, in: Circle())
                        }
                        .accessibilityLabel("Share or AirDrop item")
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)

            if item.localFileURL == nil {
                HStack(spacing: RiderSpacing.xs) {
                    Button(action: onPrepareShare) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(RiderColor.textPrimary)
                            .frame(width: RiderSpacing.minTap, height: RiderSpacing.minTap)
                            .background(RiderColor.surfaceElevated, in: Circle())
                            .overlay(Circle().strokeBorder(RiderColor.surfaceStroke, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Download and Share item")

                    DownloadActionControl(
                        status: downloadStatus,
                        onDownload: onDownload,
                        onCancel: onCancelDownload
                    )
                }
            }
        }
        .padding(RiderSpacing.sm)
        .background(RiderColor.surfaceCard, in: RoundedRectangle(cornerRadius: RiderRadius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: RiderRadius.card, style: .continuous)
                .strokeBorder(isSelected ? RiderColor.accentPrimary : RiderColor.surfaceStroke, lineWidth: isSelected ? 2 : 1)
        )
    }
}

/// Shared 52×52 pt download / circular progress cancel button.
struct DownloadActionControl: View {
    let status: DownloadStatus?
    let onDownload: () -> Void
    let onCancel: () -> Void

    var body: some View {
        switch status {
        case .queued:
            Button(action: onCancel) {
                ZStack {
                    ProgressView().controlSize(.small)
                }
                .frame(width: RiderSpacing.roadsideTap, height: RiderSpacing.roadsideTap)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Queued for download, tap to cancel")

        case .downloading(let progress, _):
            Button(action: onCancel) {
                ZStack {
                    Circle().stroke(RiderColor.surfaceStroke, lineWidth: 3)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(RiderColor.accentPrimary, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: "stop.fill")
                        .font(.caption2.bold())
                        .foregroundStyle(RiderColor.textPrimary)
                }
                .frame(width: 34, height: 34)
                .frame(width: RiderSpacing.roadsideTap, height: RiderSpacing.roadsideTap)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cancel download, \(Int(progress * 100)) percent")
            .accessibilityAddTraits(.updatesFrequently)

        case .completed:
            Image(systemName: "checkmark.circle.fill")
                .font(.title2)
                .foregroundStyle(RiderColor.statusLive)
                .frame(width: RiderSpacing.roadsideTap, height: RiderSpacing.roadsideTap)

        case .idle, .none, .paused, .failed:
            Button(action: onDownload) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.title)
                    .foregroundStyle(RiderColor.accentPrimary)
                    .frame(width: RiderSpacing.roadsideTap, height: RiderSpacing.roadsideTap)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Download to Files")
        }
    }
}

private extension DownloadStatus {
    // Helper case matching syntax convenience
    static var idle: DownloadStatus? { nil }
}
