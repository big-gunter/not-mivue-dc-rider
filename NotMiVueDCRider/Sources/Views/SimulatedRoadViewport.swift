import SwiftUI

/// Renders a single camera viewport (`FRONT` or `REAR`) with zero-crop presentation.
struct StreamViewportPane: View {
    let channel: CameraChannel
    let showBadge: Bool
    let isDemoMode: Bool
    let isRecording: Bool?
    var streamURL: URL?
    var player: RTSPStreamPlayer?
    var onSwitchToFront: (() -> Void)?
    var onOpenDiagnostics: (() -> Void)?

    var body: some View {
        ZStack(alignment: .topLeading) {
            if isDemoMode {
                SimulatedRoadCanvas(channel: channel)
            } else if streamURL != nil, let player {
                liveRTSPStage(player: player)
            } else {
                unavailableStreamPlaceholder
            }

            if showBadge {
                HStack(spacing: RiderSpacing.xs) {
                    CameraChannelBadge(channel: channel)
                    Spacer(minLength: 0)
                    Text(resolutionPillLabel)
                        .font(RiderFont.hudPill)
                        .foregroundStyle(RiderColor.hudText.opacity(0.9))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(RiderColor.hudScrim, in: Capsule())
                }
                .padding(RiderSpacing.sm)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            }
        }
        .background(RiderColor.bgViewport)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(channel.displayName) camera live feed, \(accessibilityStateDescription)"
        )
    }

    private var resolutionPillLabel: String {
        if let player, case .playing(let width, let height) = player.state {
            return "\(width)×\(height)"
        }
        return isRecording == true ? "1080p60" : "PREVIEW"
    }

    private var accessibilityStateDescription: String {
        if isDemoMode { return "demo stream playing" }
        if let player {
            switch player.state {
            case .playing: return "live stream playing"
            case .connecting: return "connecting stream"
            case .failed(let msg): return "stream unavailable, \(msg)"
            case .idle: return "stream idle"
            }
        }
        return "awaiting stream URL"
    }

    @ViewBuilder
    private func liveRTSPStage(player: RTSPStreamPlayer) -> some View {
        ZStack {
            RTSPVideoPlayerView(player: player)

            switch player.state {
            case .idle, .connecting:
                HStack(spacing: RiderSpacing.xs) {
                    ProgressView()
                        .tint(RiderColor.hudText)
                    Text("Connecting \(channel.displayName) stream…")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(RiderColor.hudText)
                }
                .padding(.horizontal, RiderSpacing.md)
                .padding(.vertical, RiderSpacing.xs)
                .videoHUDGlass(in: Capsule(), interactive: false)

            case .playing:
                EmptyView()

            case .failed(let message):
                VStack(spacing: RiderSpacing.sm) {
                    Image(systemName: "video.slash.fill")
                        .font(.title2)
                        .foregroundStyle(RiderColor.statusWarning)
                    Text(message)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(RiderColor.hudText)
                        .multilineTextAlignment(.center)

                    HStack(spacing: RiderSpacing.sm) {
                        Button {
                            player.retry()
                        } label: {
                            Label("Retry Stream", systemImage: "arrow.clockwise")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(RiderColor.onAccent)
                                .padding(.horizontal, RiderSpacing.md)
                                .frame(minHeight: RiderSpacing.minTap)
                                .background(RiderColor.accentPrimary, in: Capsule())
                        }
                        .buttonStyle(.plain)

                        if let onOpenDiagnostics {
                            Button(action: onOpenDiagnostics) {
                                Text("Check Connection")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(RiderColor.hudText)
                                    .padding(.horizontal, RiderSpacing.md)
                                    .frame(minHeight: RiderSpacing.minTap)
                                    .videoHUDGlass(in: Capsule(), interactive: true)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(RiderSpacing.md)
                .background(RiderColor.hudScrim, in: RoundedRectangle(cornerRadius: RiderRadius.card))
                .padding(RiderSpacing.md)
            }
        }
    }

    private var unavailableStreamPlaceholder: some View {
        ZStack {
            LinearGradient(
                colors: [Color(white: 0.08), Color.black],
                startPoint: .top,
                endPoint: .bottom
            )

            VStack(spacing: RiderSpacing.xs) {
                Image(systemName: "video.badge.waveform")
                    .font(.largeTitle)
                    .foregroundStyle(channel == .front ? RiderColor.camFront : RiderColor.camRear)
                Text("\(channel.displayName) RTSP Stream Not Found")
                    .font(.headline)
                    .foregroundStyle(RiderColor.hudText)
                Text(
                    channel == .rear
                        ? "Camera exposed /liveRTSP/av4 for Front. Run Endpoint Probe if your firmware uses another Rear stream."
                        : "Run Endpoint Probe in Camera Diagnostics to confirm RTSP/HTTP stream path."
                )
                .font(.caption)
                .foregroundStyle(RiderColor.hudText.opacity(0.75))
                .multilineTextAlignment(.center)
                .padding(.horizontal, RiderSpacing.lg)

                HStack(spacing: RiderSpacing.sm) {
                    if channel == .rear, let onSwitchToFront {
                        Button(action: onSwitchToFront) {
                            Text("Switch to Front")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(RiderColor.onAccent)
                                .padding(.horizontal, 12)
                                .frame(minHeight: RiderSpacing.minTap)
                                .background(RiderColor.accentPrimary, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    if let onOpenDiagnostics {
                        Button(action: onOpenDiagnostics) {
                            Text("Open Diagnostics")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(RiderColor.hudText)
                                .padding(.horizontal, 12)
                                .frame(minHeight: RiderSpacing.minTap)
                                .videoHUDGlass(in: Capsule(), interactive: true)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 4)
            }
        }
    }
}

/// Procedural synthetic road-view stream canvas for Demo Mode (zero real footage or private data).
struct SimulatedRoadCanvas: View {
    let channel: CameraChannel

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
            let elapsed = context.date.timeIntervalSinceReferenceDate
            Canvas { graphics, size in
                drawRoadScene(in: &graphics, size: size, elapsed: elapsed, channel: channel)
            }
            .overlay(alignment: .bottomTrailing) {
                Text(Self.overlayStamp(for: context.date, channel: channel))
                    .font(RiderFont.hudPill)
                    .foregroundStyle(RiderColor.hudText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(RiderColor.hudScrim, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .padding(RiderSpacing.sm)
            }
        }
    }

    private func drawRoadScene(
        in context: inout GraphicsContext,
        size: CGSize,
        elapsed: TimeInterval,
        channel: CameraChannel
    ) {
        let horizonY = size.height * 0.42

        // Sky gradient
        let skyGradient = Gradient(colors: channel == .front
            ? [Color(red: 0.06, green: 0.14, blue: 0.25), Color(red: 0.16, green: 0.28, blue: 0.42)]
            : [Color(red: 0.10, green: 0.09, blue: 0.22), Color(red: 0.22, green: 0.16, blue: 0.34)])
        context.fill(
            Path(CGRect(x: 0, y: 0, width: size.width, height: horizonY)),
            with: .linearGradient(skyGradient, startPoint: .zero, endPoint: CGPoint(x: 0, y: horizonY))
        )

        // Asphalt road
        let roadRect = CGRect(x: 0, y: horizonY, width: size.width, height: size.height - horizonY)
        context.fill(Path(roadRect), with: .color(Color(red: 0.09, green: 0.10, blue: 0.13)))

        // Road shoulder edge lines
        let centerX = size.width * 0.5
        let roadHeight = size.height - horizonY

        var leftShoulder = Path()
        leftShoulder.move(to: CGPoint(x: centerX - size.width * 0.06, y: horizonY))
        leftShoulder.addLine(to: CGPoint(x: size.width * 0.06, y: size.height))
        context.stroke(
            leftShoulder,
            with: .color((channel == .front ? RiderColor.camFront : RiderColor.camRear).opacity(0.65)),
            lineWidth: 2.5
        )

        var rightShoulder = Path()
        rightShoulder.move(to: CGPoint(x: centerX + size.width * 0.06, y: horizonY))
        rightShoulder.addLine(to: CGPoint(x: size.width * 0.94, y: size.height))
        context.stroke(
            rightShoulder,
            with: .color((channel == .front ? RiderColor.camFront : RiderColor.camRear).opacity(0.65)),
            lineWidth: 2.5
        )

        // Moving perspective center dashes
        let cycle = (elapsed * (channel == .front ? 1.4 : -1.4)).truncatingRemainder(dividingBy: 1.0)
        let normalizedOffset = cycle < 0 ? cycle + 1.0 : cycle

        for idx in 0..<5 {
            let tStart = (Double(idx) + normalizedOffset) / 5.0
            let tEnd = min(1.0, tStart + 0.09)
            let y1 = horizonY + roadHeight * pow(tStart, 1.55)
            let y2 = horizonY + roadHeight * pow(tEnd, 1.55)

            var dash = Path()
            dash.move(to: CGPoint(x: centerX, y: y1))
            dash.addLine(to: CGPoint(x: centerX, y: y2))
            context.stroke(
                dash,
                with: .color(Color.white.opacity(0.75)),
                style: StrokeStyle(lineWidth: 2 + CGFloat(tStart) * 5, lineCap: .round)
            )
        }
    }

    private static func overlayStamp(for date: Date, channel: CameraChannel) -> String {
        let timeStr = stampFormatter.string(from: date)
        return "DEMO \(channel.badgeTitle)  \(timeStr)"
    }

    private static let stampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }()
}
