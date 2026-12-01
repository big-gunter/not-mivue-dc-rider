import SwiftUI

/// Semantic color tokens backed by Assets.xcassets Any/Dark Color Sets.
enum RiderColor {
    // MARK: - Surfaces & Backgrounds
    static let bgPrimary       = Color("BgPrimary")
    static let bgGrouped       = Color("BgGrouped")
    static let bgViewport      = Color.black
    static let dualDivider     = Color(red: 0.110, green: 0.110, blue: 0.118) // #1C1C1E
    static let surfaceCard     = Color("SurfaceCard")
    static let surfaceElevated = Color("SurfaceElevated")
    static let surfaceStroke   = Color("SurfaceStroke")

    // MARK: - Typography
    static let textPrimary     = Color("TextPrimary")
    static let textSecondary   = Color("TextSecondary")

    // MARK: - Brand & Camera Channels
    static let accentPrimary   = Color("AccentPrimary")
    static let onAccent        = Color("OnAccent")
    static let camFront        = Color("CamFront")
    static let camRear         = Color("CamRear")

    // MARK: - Semantic Status
    static let statusLive      = Color("StatusLive")
    static let statusWarning   = Color("StatusWarning")
    static let statusError     = Color("StatusError")

    // MARK: - Video HUD (Mode-invariant high-contrast overlay)
    static let hudText         = Color(red: 0.973, green: 0.980, blue: 0.988) // #F8FAFC
    static let hudScrim        = Color(red: 0.067, green: 0.082, blue: 0.110).opacity(0.76) // #11151C @ 76%
    static let hudStroke       = Color.white.opacity(0.16)
    static let hudLiveGreen    = Color(red: 0.204, green: 0.827, blue: 0.600) // #34D399
    static let hudRecRed       = Color(red: 0.973, green: 0.443, blue: 0.443) // #F87171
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
