import Foundation
import Observation
import SwiftUI
import UIKit

/// Exact sRGB color token with WCAG 2.1 luminance and contrast calculation helpers.
struct ThemeHexColor: Equatable, Sendable {
    let red: Double
    let green: Double
    let blue: Double

    init(hex: UInt32) {
        self.red = Double((hex >> 16) & 0xFF) / 255.0
        self.green = Double((hex >> 8) & 0xFF) / 255.0
        self.blue = Double(hex & 0xFF) / 255.0
    }

    var uiColor: UIColor {
        UIColor(red: red, green: green, blue: blue, alpha: 1.0)
    }

    var color: Color {
        Color(red: red, green: green, blue: blue)
    }

    var relativeLuminance: Double {
        let linearR = linearize(red)
        let linearG = linearize(green)
        let linearB = linearize(blue)
        return 0.2126 * linearR + 0.7152 * linearG + 0.0722 * linearB
    }

    func contrastRatio(against background: ThemeHexColor) -> Double {
        let lum1 = relativeLuminance
        let lum2 = background.relativeLuminance
        return (max(lum1, lum2) + 0.05) / (min(lum1, lum2) + 0.05)
    }

    private func linearize(_ channel: Double) -> Double {
        channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }
}

/// Complete semantic color palette for a single theme appearance variant.
struct ThemePalette: Equatable, Sendable {
    let bgPrimary: ThemeHexColor
    let bgGrouped: ThemeHexColor
    let surfaceCard: ThemeHexColor
    let surfaceElevated: ThemeHexColor
    let surfaceStroke: ThemeHexColor
    let textPrimary: ThemeHexColor
    let textSecondary: ThemeHexColor
    let accentPrimary: ThemeHexColor
    let onAccent: ThemeHexColor
    let camFront: ThemeHexColor
    let camRear: ThemeHexColor
    let statusLive: ThemeHexColor
    let statusWarning: ThemeHexColor
    let statusError: ThemeHexColor
}

/// Six custom color themes selectable live without interrupting streams, downloads, or keep-alive.
enum AppTheme: String, CaseIterable, Identifiable, Sendable {
    case systemDefault
    case darkGreen
    case solarizedDark
    case solarizedLight
    case red
    case race

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .systemDefault: return "Default"
        case .darkGreen: return "Dark Green"
        case .solarizedDark: return "Solarized Dark"
        case .solarizedLight: return "Solarized Light"
        case .red: return "Red"
        case .race: return "Race"
        }
    }

    var subtitle: String {
        switch self {
        case .systemDefault: return "Adaptive Orange • Light & Dark"
        case .darkGreen: return "Night Forest • High-Vis Green"
        case .solarizedDark: return "Deep Teal • Precision Cyan"
        case .solarizedLight: return "Warm Parchment • Cobalt Blue"
        case .red: return "Adaptive Crimson • Light & Dark"
        case .race: return "Carbon • Deep Red • Silver"
        }
    }

    var preferredColorScheme: ColorScheme? {
        switch self {
        case .systemDefault, .red:
            return nil
        case .darkGreen, .solarizedDark, .race:
            return .dark
        case .solarizedLight:
            return .light
        }
    }

    func palette(for style: UIUserInterfaceStyle) -> ThemePalette {
        switch self {
        case .systemDefault:
            return style == .dark ? Self.defaultDark : Self.defaultLight
        case .darkGreen:
            return Self.darkGreenPalette
        case .solarizedDark:
            return Self.solarizedDarkPalette
        case .solarizedLight:
            return Self.solarizedLightPalette
        case .red:
            return style == .dark ? Self.redDark : Self.redLight
        case .race:
            return Self.racePalette
        }
    }

    /// All distinct appearance palettes belonging to this theme (both Light & Dark for adaptive themes).
    var allPalettes: [ThemePalette] {
        switch self {
        case .systemDefault:
            return [Self.defaultLight, Self.defaultDark]
        case .red:
            return [Self.redLight, Self.redDark]
        case .darkGreen, .solarizedDark, .solarizedLight, .race:
            return [palette(for: preferredColorScheme == .light ? .light : .dark)]
        }
    }

    // MARK: - Palettes

    private static let defaultLight = ThemePalette(
        bgPrimary: ThemeHexColor(hex: 0xF4F6F9),
        bgGrouped: ThemeHexColor(hex: 0xECEFF4),
        surfaceCard: ThemeHexColor(hex: 0xFFFFFF),
        surfaceElevated: ThemeHexColor(hex: 0xFFFFFF),
        surfaceStroke: ThemeHexColor(hex: 0xD8E0EA),
        textPrimary: ThemeHexColor(hex: 0x0F172A),
        textSecondary: ThemeHexColor(hex: 0x475569),
        accentPrimary: ThemeHexColor(hex: 0xC2410C),
        onAccent: ThemeHexColor(hex: 0xFFFFFF),
        camFront: ThemeHexColor(hex: 0x0369A1),
        camRear: ThemeHexColor(hex: 0x6D28D9),
        statusLive: ThemeHexColor(hex: 0x15803D),
        statusWarning: ThemeHexColor(hex: 0xB45309),
        statusError: ThemeHexColor(hex: 0xDC2626)
    )

    private static let defaultDark = ThemePalette(
        bgPrimary: ThemeHexColor(hex: 0x0B0E14),
        bgGrouped: ThemeHexColor(hex: 0x000000),
        surfaceCard: ThemeHexColor(hex: 0x151A24),
        surfaceElevated: ThemeHexColor(hex: 0x1E2533),
        surfaceStroke: ThemeHexColor(hex: 0x2A3344),
        textPrimary: ThemeHexColor(hex: 0xF8FAFC),
        textSecondary: ThemeHexColor(hex: 0x94A3B8),
        accentPrimary: ThemeHexColor(hex: 0xFF6B2C),
        onAccent: ThemeHexColor(hex: 0x0B0E14),
        camFront: ThemeHexColor(hex: 0x38BDF8),
        camRear: ThemeHexColor(hex: 0xA78BFA),
        statusLive: ThemeHexColor(hex: 0x34D399),
        statusWarning: ThemeHexColor(hex: 0xFBBF24),
        statusError: ThemeHexColor(hex: 0xF87171)
    )

    private static let darkGreenPalette = ThemePalette(
        bgPrimary: ThemeHexColor(hex: 0x07110B),
        bgGrouped: ThemeHexColor(hex: 0x030805),
        surfaceCard: ThemeHexColor(hex: 0x0E1B13),
        surfaceElevated: ThemeHexColor(hex: 0x15281C),
        surfaceStroke: ThemeHexColor(hex: 0x213D2B),
        textPrimary: ThemeHexColor(hex: 0xECFDF5),
        textSecondary: ThemeHexColor(hex: 0x8BB09B),
        accentPrimary: ThemeHexColor(hex: 0x22C55E),
        onAccent: ThemeHexColor(hex: 0x04120A),
        camFront: ThemeHexColor(hex: 0x38BDF8),
        camRear: ThemeHexColor(hex: 0xA78BFA),
        statusLive: ThemeHexColor(hex: 0x34D399),
        statusWarning: ThemeHexColor(hex: 0xFBBF24),
        statusError: ThemeHexColor(hex: 0xF87171)
    )

    private static let solarizedDarkPalette = ThemePalette(
        bgPrimary: ThemeHexColor(hex: 0x002B36),
        bgGrouped: ThemeHexColor(hex: 0x00212B),
        surfaceCard: ThemeHexColor(hex: 0x073642),
        surfaceElevated: ThemeHexColor(hex: 0x0D4352),
        surfaceStroke: ThemeHexColor(hex: 0x175261),
        textPrimary: ThemeHexColor(hex: 0xEEE8D5),
        textSecondary: ThemeHexColor(hex: 0x9FB1B2),
        accentPrimary: ThemeHexColor(hex: 0x35B8AE),
        onAccent: ThemeHexColor(hex: 0x002B36),
        camFront: ThemeHexColor(hex: 0x52A8E8),
        camRear: ThemeHexColor(hex: 0x9C9FE8),
        statusLive: ThemeHexColor(hex: 0x9AB000),
        statusWarning: ThemeHexColor(hex: 0xD69E00),
        statusError: ThemeHexColor(hex: 0xF5766E)
    )

    private static let solarizedLightPalette = ThemePalette(
        bgPrimary: ThemeHexColor(hex: 0xFDF6E3),
        bgGrouped: ThemeHexColor(hex: 0xEEE8D5),
        surfaceCard: ThemeHexColor(hex: 0xFFFDF7),
        surfaceElevated: ThemeHexColor(hex: 0xFFFFFF),
        surfaceStroke: ThemeHexColor(hex: 0xDDD6C1),
        textPrimary: ThemeHexColor(hex: 0x073642),
        textSecondary: ThemeHexColor(hex: 0x586E75),
        accentPrimary: ThemeHexColor(hex: 0x1A6EA8),
        onAccent: ThemeHexColor(hex: 0xFDF6E3),
        camFront: ThemeHexColor(hex: 0x167A73),
        camRear: ThemeHexColor(hex: 0x5C60B8),
        statusLive: ThemeHexColor(hex: 0x556600),
        statusWarning: ThemeHexColor(hex: 0x8C5D00),
        statusError: ThemeHexColor(hex: 0xC22926)
    )

    private static let redLight = ThemePalette(
        bgPrimary: ThemeHexColor(hex: 0xFBF5F5),
        bgGrouped: ThemeHexColor(hex: 0xF3E8E8),
        surfaceCard: ThemeHexColor(hex: 0xFFFFFF),
        surfaceElevated: ThemeHexColor(hex: 0xFFFFFF),
        surfaceStroke: ThemeHexColor(hex: 0xE5D3D3),
        textPrimary: ThemeHexColor(hex: 0x1A0B0E),
        textSecondary: ThemeHexColor(hex: 0x6B474C),
        accentPrimary: ThemeHexColor(hex: 0xB91C1C),
        onAccent: ThemeHexColor(hex: 0xFFFFFF),
        camFront: ThemeHexColor(hex: 0x0369A1),
        camRear: ThemeHexColor(hex: 0x6D28D9),
        statusLive: ThemeHexColor(hex: 0x15803D),
        statusWarning: ThemeHexColor(hex: 0xB45309),
        statusError: ThemeHexColor(hex: 0xDC2626)
    )

    private static let redDark = ThemePalette(
        bgPrimary: ThemeHexColor(hex: 0x12090B),
        bgGrouped: ThemeHexColor(hex: 0x080405),
        surfaceCard: ThemeHexColor(hex: 0x1C1013),
        surfaceElevated: ThemeHexColor(hex: 0x27161A),
        surfaceStroke: ThemeHexColor(hex: 0x3D2228),
        textPrimary: ThemeHexColor(hex: 0xFDF2F4),
        textSecondary: ThemeHexColor(hex: 0xC49AA0),
        accentPrimary: ThemeHexColor(hex: 0xFB7185),
        onAccent: ThemeHexColor(hex: 0x12090B),
        camFront: ThemeHexColor(hex: 0x38BDF8),
        camRear: ThemeHexColor(hex: 0xA78BFA),
        statusLive: ThemeHexColor(hex: 0x34D399),
        statusWarning: ThemeHexColor(hex: 0xFBBF24),
        statusError: ThemeHexColor(hex: 0xF87171)
    )

    private static let racePalette = ThemePalette(
        bgPrimary: ThemeHexColor(hex: 0x0E1013),
        bgGrouped: ThemeHexColor(hex: 0x08090B),
        surfaceCard: ThemeHexColor(hex: 0x171A20),
        surfaceElevated: ThemeHexColor(hex: 0x21252E),
        surfaceStroke: ThemeHexColor(hex: 0x323844),
        textPrimary: ThemeHexColor(hex: 0xE5E7EB),
        textSecondary: ThemeHexColor(hex: 0xD1D5DB),
        accentPrimary: ThemeHexColor(hex: 0xF04848),
        onAccent: ThemeHexColor(hex: 0x0E1013),
        camFront: ThemeHexColor(hex: 0x38BDF8),
        camRear: ThemeHexColor(hex: 0xA78BFA),
        statusLive: ThemeHexColor(hex: 0x34D399),
        statusWarning: ThemeHexColor(hex: 0xFBBF24),
        statusError: ThemeHexColor(hex: 0xFB7185)
    )
}

/// Persisted observable theme store driving live palette updates across all views and sheets.
@MainActor
@Observable
final class ThemeStore {
    static let storageKey = "ridercam.selectedTheme"
    static let shared = ThemeStore()

    private let userDefaults: UserDefaults

    var selectedTheme: AppTheme {
        didSet {
            userDefaults.set(selectedTheme.rawValue, forKey: Self.storageKey)
        }
    }

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        if let rawValue = userDefaults.string(forKey: Self.storageKey),
           let stored = AppTheme(rawValue: rawValue) {
            self.selectedTheme = stored
        } else {
            self.selectedTheme = .systemDefault
        }
    }
}

extension View {
    /// Applies the active theme's color scheme and accent tint without recreating view identity.
    @MainActor
    func applyRiderTheme(_ theme: AppTheme) -> some View {
        self
            .preferredColorScheme(theme.preferredColorScheme)
            .tint(RiderColor.accentPrimary)
    }
}
