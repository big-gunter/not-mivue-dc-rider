import SwiftUI

/// Global persistent pill communicating dashcam connection & keep-alive state.
struct ConnectionStatusPill: View {
    let state: ConnectionState
    var isOnVideoStage: Bool = false
    let onTap: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulseExpanded = false

    var body: some View {
        Button(action: onTap) {
            pillContent
                .padding(.horizontal, 12)
                .frame(minHeight: RiderSpacing.minTap)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .modifier(PillBackgroundModifier(isOnVideoStage: isOnVideoStage))
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(state.accessibilityLabel)
        .accessibilityHint("Opens connection details and keep-alive status")
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) {
                pulseExpanded = true
            }
        }
    }

    private var pillContent: some View {
        HStack(spacing: 7) {
            statusIndicator

            Text(state.pillTitle)
                .font(RiderFont.hudPill)
                .lineLimit(1)
                .foregroundStyle(isOnVideoStage ? RiderColor.hudText : RiderColor.textPrimary)

            if case .connected = state {
                Image(systemName: "waveform.path.ecg")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(isOnVideoStage ? RiderColor.hudLiveGreen : RiderColor.statusLive)
            }
        }
    }

    @ViewBuilder
    private var statusIndicator: some View {
        switch state {
        case .connected:
            ZStack {
                if !reduceMotion {
                    Circle()
                        .fill((isOnVideoStage ? RiderColor.hudLiveGreen : RiderColor.statusLive).opacity(0.32))
                        .frame(width: 14, height: 14)
                        .scaleEffect(pulseExpanded ? 1.25 : 0.75)
                }
                Circle()
                    .fill(isOnVideoStage ? RiderColor.hudLiveGreen : RiderColor.statusLive)
                    .frame(width: 8, height: 8)
            }
            .frame(width: 14, height: 14)

        case .connecting:
            ProgressView()
                .controlSize(.mini)
                .tint(RiderColor.statusWarning)

        case .keepAliveWarning:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.caption.weight(.bold))
                .foregroundStyle(RiderColor.statusWarning)

        case .disconnected:
            Circle()
                .fill(isOnVideoStage ? RiderColor.hudText.opacity(0.55) : RiderColor.textSecondary)
                .frame(width: 8, height: 8)

        case .localNetworkDenied:
            Image(systemName: "wifi.exclamationmark")
                .font(.caption.weight(.bold))
                .foregroundStyle(RiderColor.statusError)
        }
    }
}

private struct PillBackgroundModifier: ViewModifier {
    let isOnVideoStage: Bool

    func body(content: Content) -> some View {
        if isOnVideoStage {
            content.videoHUDGlass(in: Capsule(), interactive: true)
        } else {
            content
                .background(RiderColor.surfaceElevated, in: Capsule())
                .overlay(Capsule().strokeBorder(RiderColor.surfaceStroke, lineWidth: 1))
        }
    }
}

#Preview("All States") {
    VStack(spacing: 12) {
        ConnectionStatusPill(state: .connected(deviceInfo: .demoPreview), onTap: {})
        ConnectionStatusPill(state: .connecting(step: "Probing gateway…"), onTap: {})
        ConnectionStatusPill(
            state: .keepAliveWarning(deviceInfo: .demoPreview, secondsSinceAck: 128),
            onTap: {}
        )
        ConnectionStatusPill(state: .disconnected, onTap: {})
        ConnectionStatusPill(state: .localNetworkDenied, onTap: {})
    }
    .padding()
}
