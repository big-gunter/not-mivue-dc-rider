import SwiftUI

/// 28×28 pt rounded-square Settings icon tile with guaranteed Dark/Light contrast via `RiderColor.onAccent`.
struct SettingIconTile: View {
    let systemName: String
    let tint: Color

    var body: some View {
        Image(systemName: systemName)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(RiderColor.onAccent)
            .frame(width: 28, height: 28)
            .background(
                tint,
                in: RoundedRectangle(cornerRadius: RiderRadius.iconTile, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: RiderRadius.iconTile, style: .continuous)
                    .strokeBorder(RiderColor.surfaceStroke, lineWidth: 0.5)
            )
            .accessibilityHidden(true)
    }
}

#Preview("Light & Dark") {
    HStack(spacing: 12) {
        SettingIconTile(systemName: "wifi", tint: RiderColor.statusLive)
        SettingIconTile(systemName: "waveform.path.ecg", tint: RiderColor.accentPrimary)
        SettingIconTile(systemName: "terminal.fill", tint: RiderColor.camFront)
        SettingIconTile(systemName: "trash.fill", tint: RiderColor.statusError)
    }
    .padding()
}
