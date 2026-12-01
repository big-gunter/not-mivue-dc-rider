import SwiftUI
import UIKit

/// Reactive semantic color tokens backed by `ThemeStore.shared` and adaptive `UIColor` trait providers.
@MainActor
enum RiderColor {
    // MARK: - Surfaces & Backgrounds
    static var bgPrimary: Color { themed(\.bgPrimary) }
    static var bgGrouped: Color { themed(\.bgGrouped) }
    static let bgViewport      = Color.black
    static let dualDivider     = Color(red: 0.110, green: 0.110, blue: 0.118) // #1C1C1E
    static var surfaceCard: Color { themed(\.surfaceCard) }
    static var surfaceElevated: Color { themed(\.surfaceElevated) }
    static var surfaceStroke: Color { themed(\.surfaceStroke) }

    // MARK: - Typography
    static var textPrimary: Color { themed(\.textPrimary) }
    static var textSecondary: Color { themed(\.textSecondary) }

    // MARK: - Brand & Camera Channels
    static var accentPrimary: Color { themed(\.accentPrimary) }
    static var onAccent: Color { themed(\.onAccent) }
    static var camFront: Color { themed(\.camFront) }
    static var camRear: Color { themed(\.camRear) }

    // MARK: - Semantic Status
    static var statusLive: Color { themed(\.statusLive) }
    static var statusWarning: Color { themed(\.statusWarning) }
    static var statusError: Color { themed(\.statusError) }

    // MARK: - Video HUD (Mode-invariant high-contrast overlay)
    static let hudText         = Color(red: 0.973, green: 0.980, blue: 0.988) // #F8FAFC
    static let hudScrim        = Color(red: 0.067, green: 0.082, blue: 0.110).opacity(0.76) // #11151C @ 76%
    static let hudStroke       = Color.white.opacity(0.16)
    static let hudLiveGreen    = Color(red: 0.204, green: 0.827, blue: 0.600) // #34D399
    static let hudRecRed       = Color(red: 0.973, green: 0.443, blue: 0.443) // #F87171

    private static func themed(_ keyPath: KeyPath<ThemePalette, ThemeHexColor>) -> Color {
        let activeTheme = ThemeStore.shared.selectedTheme
        let light = activeTheme.palette(for: .light)[keyPath: keyPath]
        let dark = activeTheme.palette(for: .dark)[keyPath: keyPath]
        return makeDynamicSwiftUIColor(light: light, dark: dark)
    }
}

private func makeDynamicSwiftUIColor(light: ThemeHexColor, dark: ThemeHexColor) -> Color {
    if light == dark {
        return light.color
    }
    return Color(uiColor: UIColor { traitCollection in
        (traitCollection.userInterfaceStyle == .dark ? dark : light).uiColor
    })
}

/// Canonical corner radii for RiderCam surfaces and badges.
enum RiderRadius {
    static let card: CGFloat = 16
    static let chip: CGFloat = 10
    static let badge: CGFloat = 6
    static let iconTile: CGFloat = 7
}

/// Canonical spacing and roadside ergonomic tap target constants.
enum RiderSpacing {
    static let dualGap: CGFloat = 2
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let sm: CGFloat = 12
    static let md: CGFloat = 16
    static let lg: CGFloat = 24
    static let xl: CGFloat = 32
    static let minTap: CGFloat = 44
    static let roadsideTap: CGFloat = 52
}
