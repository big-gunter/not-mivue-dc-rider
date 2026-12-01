import SwiftUI

/// Forced-dark translucent glass treatment for Live View HUD elements over video.
struct VideoHUDGlassModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let interactive: Bool

    func body(content: Content) -> some View {
        content
            .foregroundStyle(RiderColor.hudText)
            .background(RiderColor.hudScrim, in: shape)
            .glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
            .overlay(shape.strokeBorder(RiderColor.hudStroke, lineWidth: 1))
            .environment(\.colorScheme, .dark)
    }
}

extension View {
    /// Applies high-contrast translucent HUD styling constrained to an `InsettableShape`.
    func videoHUDGlass<S: InsettableShape>(
        in shape: S = Capsule(),
        interactive: Bool = true
    ) -> some View {
        modifier(VideoHUDGlassModifier(shape: shape, interactive: interactive))
    }
}

/// Color-blind-safe channel badge pairing directional SF Symbol + label (`FRONT` / `REAR`).
struct CameraChannelBadge: View {
    let channel: CameraChannel

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: channel.symbolName)
                .font(.caption2.weight(.bold))
            Text(channel.badgeTitle)
                .font(RiderFont.badge)
        }
        .foregroundStyle(RiderColor.onAccent)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(
            channel == .front ? RiderColor.camFront : RiderColor.camRear,
            in: RoundedRectangle(cornerRadius: RiderRadius.badge, style: .continuous)
        )
        .accessibilityLabel("\(channel.displayName) camera")
    }
}

/// Protected incident event badge (`lock.fill` + `EVENT`).
struct EventLockedBadge: View {
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "lock.fill")
                .font(.caption2.weight(.bold))
            Text("EVENT")
                .font(RiderFont.badge)
        }
        .foregroundStyle(RiderColor.onAccent)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(
            RiderColor.statusWarning,
            in: RoundedRectangle(cornerRadius: RiderRadius.badge, style: .continuous)
        )
        .accessibilityLabel("Protected event clip")
    }
}
