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

/// Seventeen custom color themes selectable live without interrupting streams, downloads, or keep-alive.
enum AppTheme: String, CaseIterable, Identifiable, Sendable {
    case systemDefault
    case darkGreen
    case solarizedDark
    case solarizedLight
    case red
    case race
    case superbikeCorsa
    case deepHorizon
    case titanium
    case twilightTouring
    case nordicTwilight
    case cobaltAudit
    case sakuraNight
    case pacificMist
    case canyonTrail
    case paperbackStudio
    case alabasterSpec

    var id: String { rawValue }

    var displayName: String { Self.descriptors[self]?.displayName ?? "Default" }
    var subtitle: String { Self.descriptors[self]?.subtitle ?? "" }
    var preferredColorScheme: ColorScheme? { Self.descriptors[self]?.preferredColorScheme }

    func palette(for style: UIUserInterfaceStyle) -> ThemePalette {
        if let fixed = Self.fixedPalettes[self] {
            return fixed
        }
        switch self {
        case .red:
            return style == .dark ? Self.redDark : Self.redLight
        default:
            return style == .dark ? Self.defaultDark : Self.defaultLight
        }
    }

    /// All distinct appearance palettes belonging to this theme (both Light & Dark for adaptive themes).
    var allPalettes: [ThemePalette] {
        if let fixed = Self.fixedPalettes[self] {
            return [fixed]
        }
        return [palette(for: .light), palette(for: .dark)]
    }

    private struct ThemeDescriptor {
        let displayName: String
        let subtitle: String
        let preferredColorScheme: ColorScheme?
    }

    private static let descriptors: [AppTheme: ThemeDescriptor] = [
        .systemDefault: ThemeDescriptor(
            displayName: "Default",
            subtitle: "Adaptive Orange • Light & Dark",
            preferredColorScheme: nil
        ),
        .darkGreen: ThemeDescriptor(
            displayName: "Dark Green",
            subtitle: "Night Forest • High-Vis Green",
            preferredColorScheme: .dark
        ),
        .solarizedDark: ThemeDescriptor(
            displayName: "Solarized Dark",
            subtitle: "Deep Teal • Precision Cyan",
            preferredColorScheme: .dark
        ),
        .solarizedLight: ThemeDescriptor(
            displayName: "Solarized Light",
            subtitle: "Warm Parchment • Cobalt Blue",
            preferredColorScheme: .light
        ),
        .red: ThemeDescriptor(
            displayName: "Red",
            subtitle: "Adaptive Crimson • Light & Dark",
            preferredColorScheme: nil
        ),
        .race: ThemeDescriptor(
            displayName: "Race",
            subtitle: "Carbon • Deep Red • Silver",
            preferredColorScheme: .dark
        ),
        .superbikeCorsa: ThemeDescriptor(
            displayName: "Superbike Corsa",
            subtitle: "Superbike TFT • Forged Carbon & Anodized Gold",
            preferredColorScheme: .dark
        ),
        .deepHorizon: ThemeDescriptor(
            displayName: "Deep Horizon",
            subtitle: "Lead Orchestrator • Midnight & Hydrogen Cyan",
            preferredColorScheme: .dark
        ),
        .titanium: ThemeDescriptor(
            displayName: "Titanium",
            subtitle: "Apple Engineer • Grade 5 Titanium & Blue",
            preferredColorScheme: .dark
        ),
        .twilightTouring: ThemeDescriptor(
            displayName: "Twilight Touring",
            subtitle: "UX Engineer • Dusk Slate & High-Vis Amber",
            preferredColorScheme: .dark
        ),
        .nordicTwilight: ThemeDescriptor(
            displayName: "Nordic Twilight",
            subtitle: "UI Engineer • Matte Indigo & Glacier Teal",
            preferredColorScheme: .dark
        ),
        .cobaltAudit: ThemeDescriptor(
            displayName: "Cobalt Audit",
            subtitle: "QA Agent • Lab Slate & Precision Cobalt",
            preferredColorScheme: .light
        ),
        .sakuraNight: ThemeDescriptor(
            displayName: "Sakura Night",
            subtitle: "Lead Orchestrator • Obsidian & Neon Sakura",
            preferredColorScheme: .dark
        ),
        .pacificMist: ThemeDescriptor(
            displayName: "Pacific Mist",
            subtitle: "Apple Engineer • Coastal Fog & Seafoam",
            preferredColorScheme: .light
        ),
        .canyonTrail: ThemeDescriptor(
            displayName: "Canyon Trail",
            subtitle: "UX Engineer • Sunlit Sandstone & Terracotta",
            preferredColorScheme: .light
        ),
        .paperbackStudio: ThemeDescriptor(
            displayName: "Paperback Studio",
            subtitle: "UI Engineer • Warm Paper & Verdigris",
            preferredColorScheme: .light
        ),
        .alabasterSpec: ThemeDescriptor(
            displayName: "Alabaster Spec",
            subtitle: "QA Agent • Warm Stone & Deep Jade",
            preferredColorScheme: .light
        )
    ]

    private static let fixedPalettes: [AppTheme: ThemePalette] = [
        .darkGreen: darkGreenPalette,
        .solarizedDark: solarizedDarkPalette,
        .solarizedLight: solarizedLightPalette,
        .race: racePalette,
        .superbikeCorsa: superbikeCorsaPalette,
        .deepHorizon: deepHorizonPalette,
        .titanium: titaniumPalette,
        .twilightTouring: twilightTouringPalette,
        .nordicTwilight: nordicTwilightPalette,
        .cobaltAudit: cobaltAuditPalette,
        .sakuraNight: sakuraNightPalette,
        .pacificMist: pacificMistPalette,
        .canyonTrail: canyonTrailPalette,
        .paperbackStudio: paperbackStudioPalette,
        .alabasterSpec: alabasterSpecPalette
    ]
}

extension AppTheme {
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

    private static let deepHorizonPalette = ThemePalette(
        bgPrimary: ThemeHexColor(hex: 0x060A12),
        bgGrouped: ThemeHexColor(hex: 0x030509),
        surfaceCard: ThemeHexColor(hex: 0x0E1524),
        surfaceElevated: ThemeHexColor(hex: 0x152036),
        surfaceStroke: ThemeHexColor(hex: 0x233454),
        textPrimary: ThemeHexColor(hex: 0xE8F1FF),
        textSecondary: ThemeHexColor(hex: 0x94A9C9),
        accentPrimary: ThemeHexColor(hex: 0x22D3EE),
        onAccent: ThemeHexColor(hex: 0x041018),
        camFront: ThemeHexColor(hex: 0x38BDF8),
        camRear: ThemeHexColor(hex: 0xC084FC),
        statusLive: ThemeHexColor(hex: 0x34D399),
        statusWarning: ThemeHexColor(hex: 0xFBBF24),
        statusError: ThemeHexColor(hex: 0xFB7185)
    )

    private static let titaniumPalette = ThemePalette(
        bgPrimary: ThemeHexColor(hex: 0x111317),
        bgGrouped: ThemeHexColor(hex: 0x090B0E),
        surfaceCard: ThemeHexColor(hex: 0x1A1D24),
        surfaceElevated: ThemeHexColor(hex: 0x242832),
        surfaceStroke: ThemeHexColor(hex: 0x363C4A),
        textPrimary: ThemeHexColor(hex: 0xF2F4F8),
        textSecondary: ThemeHexColor(hex: 0xB2BAC9),
        accentPrimary: ThemeHexColor(hex: 0x409CFF),
        onAccent: ThemeHexColor(hex: 0x090B0E),
        camFront: ThemeHexColor(hex: 0x5AC8FA),
        camRear: ThemeHexColor(hex: 0xBF94FF),
        statusLive: ThemeHexColor(hex: 0x32D74B),
        statusWarning: ThemeHexColor(hex: 0xFFD60A),
        statusError: ThemeHexColor(hex: 0xFF6961)
    )

    private static let twilightTouringPalette = ThemePalette(
        bgPrimary: ThemeHexColor(hex: 0x0C111B),
        bgGrouped: ThemeHexColor(hex: 0x06090F),
        surfaceCard: ThemeHexColor(hex: 0x141C2B),
        surfaceElevated: ThemeHexColor(hex: 0x1C273B),
        surfaceStroke: ThemeHexColor(hex: 0x2B3B57),
        textPrimary: ThemeHexColor(hex: 0xF1F5F9),
        textSecondary: ThemeHexColor(hex: 0x9FB0C7),
        accentPrimary: ThemeHexColor(hex: 0xF59E0B),
        onAccent: ThemeHexColor(hex: 0x090D16),
        camFront: ThemeHexColor(hex: 0x38BDF8),
        camRear: ThemeHexColor(hex: 0xC084FC),
        statusLive: ThemeHexColor(hex: 0x34D399),
        statusWarning: ThemeHexColor(hex: 0xFBBF24),
        statusError: ThemeHexColor(hex: 0xFB7185)
    )

    private static let nordicTwilightPalette = ThemePalette(
        bgPrimary: ThemeHexColor(hex: 0x10131F),
        bgGrouped: ThemeHexColor(hex: 0x0A0C14),
        surfaceCard: ThemeHexColor(hex: 0x171B2C),
        surfaceElevated: ThemeHexColor(hex: 0x20263D),
        surfaceStroke: ThemeHexColor(hex: 0x2F3857),
        textPrimary: ThemeHexColor(hex: 0xEFF3FC),
        textSecondary: ThemeHexColor(hex: 0xA3ADD0),
        accentPrimary: ThemeHexColor(hex: 0x36D6C4),
        onAccent: ThemeHexColor(hex: 0x0A0E17),
        camFront: ThemeHexColor(hex: 0x5AB8FF),
        camRear: ThemeHexColor(hex: 0xC084FC),
        statusLive: ThemeHexColor(hex: 0x4ADE80),
        statusWarning: ThemeHexColor(hex: 0xFBBF24),
        statusError: ThemeHexColor(hex: 0xFB7185)
    )

    private static let cobaltAuditPalette = ThemePalette(
        bgPrimary: ThemeHexColor(hex: 0xF1F5F9),
        bgGrouped: ThemeHexColor(hex: 0xE6ECF2),
        surfaceCard: ThemeHexColor(hex: 0xFFFFFF),
        surfaceElevated: ThemeHexColor(hex: 0xFFFFFF),
        surfaceStroke: ThemeHexColor(hex: 0xCBD5E1),
        textPrimary: ThemeHexColor(hex: 0x0B1324),
        textSecondary: ThemeHexColor(hex: 0x3E4C63),
        accentPrimary: ThemeHexColor(hex: 0x1D4ED8),
        onAccent: ThemeHexColor(hex: 0xFFFFFF),
        camFront: ThemeHexColor(hex: 0x0369A1),
        camRear: ThemeHexColor(hex: 0x5B21B6),
        statusLive: ThemeHexColor(hex: 0x047857),
        statusWarning: ThemeHexColor(hex: 0xA14B00),
        statusError: ThemeHexColor(hex: 0xB91C1C)
    )

    private static let superbikeCorsaPalette = ThemePalette(
        bgPrimary: ThemeHexColor(hex: 0x090A0D),
        bgGrouped: ThemeHexColor(hex: 0x050507),
        surfaceCard: ThemeHexColor(hex: 0x12141A),
        surfaceElevated: ThemeHexColor(hex: 0x1B1E27),
        surfaceStroke: ThemeHexColor(hex: 0x2F3443),
        textPrimary: ThemeHexColor(hex: 0xF5F6F8),
        textSecondary: ThemeHexColor(hex: 0xA1A8B8),
        accentPrimary: ThemeHexColor(hex: 0xF5B82E),
        onAccent: ThemeHexColor(hex: 0x090A0D),
        camFront: ThemeHexColor(hex: 0x38BDF8),
        camRear: ThemeHexColor(hex: 0xA78BFA),
        statusLive: ThemeHexColor(hex: 0x34D399),
        statusWarning: ThemeHexColor(hex: 0xFBBF24),
        statusError: ThemeHexColor(hex: 0xFF5A52)
    )

    private static let sakuraNightPalette = ThemePalette(
        bgPrimary: ThemeHexColor(hex: 0x0B0810),
        bgGrouped: ThemeHexColor(hex: 0x050408),
        surfaceCard: ThemeHexColor(hex: 0x15101D),
        surfaceElevated: ThemeHexColor(hex: 0x1F182B),
        surfaceStroke: ThemeHexColor(hex: 0x352947),
        textPrimary: ThemeHexColor(hex: 0xFDF4FF),
        textSecondary: ThemeHexColor(hex: 0xC4B0D4),
        accentPrimary: ThemeHexColor(hex: 0xF472B6),
        onAccent: ThemeHexColor(hex: 0x0B0810),
        camFront: ThemeHexColor(hex: 0x38BDF8),
        camRear: ThemeHexColor(hex: 0xC084FC),
        statusLive: ThemeHexColor(hex: 0x34D399),
        statusWarning: ThemeHexColor(hex: 0xFBBF24),
        statusError: ThemeHexColor(hex: 0xFB7185)
    )

    private static let pacificMistPalette = ThemePalette(
        bgPrimary: ThemeHexColor(hex: 0xF2F6F7),
        bgGrouped: ThemeHexColor(hex: 0xE6ECEE),
        surfaceCard: ThemeHexColor(hex: 0xFFFFFF),
        surfaceElevated: ThemeHexColor(hex: 0xFFFFFF),
        surfaceStroke: ThemeHexColor(hex: 0xC7D6DC),
        textPrimary: ThemeHexColor(hex: 0x0E1B24),
        textSecondary: ThemeHexColor(hex: 0x3E5663),
        accentPrimary: ThemeHexColor(hex: 0x006B7D),
        onAccent: ThemeHexColor(hex: 0xFFFFFF),
        camFront: ThemeHexColor(hex: 0x0369A1),
        camRear: ThemeHexColor(hex: 0x6D28D9),
        statusLive: ThemeHexColor(hex: 0x157A42),
        statusWarning: ThemeHexColor(hex: 0x9A4D00),
        statusError: ThemeHexColor(hex: 0xC41E3A)
    )

    private static let canyonTrailPalette = ThemePalette(
        bgPrimary: ThemeHexColor(hex: 0xFAF7F2),
        bgGrouped: ThemeHexColor(hex: 0xF1ECE3),
        surfaceCard: ThemeHexColor(hex: 0xFFFFFF),
        surfaceElevated: ThemeHexColor(hex: 0xFFFDF9),
        surfaceStroke: ThemeHexColor(hex: 0xDDD3C3),
        textPrimary: ThemeHexColor(hex: 0x1E1A16),
        textSecondary: ThemeHexColor(hex: 0x5C5349),
        accentPrimary: ThemeHexColor(hex: 0xB4460A),
        onAccent: ThemeHexColor(hex: 0xFFFFFF),
        camFront: ThemeHexColor(hex: 0x0369A1),
        camRear: ThemeHexColor(hex: 0x6D28D9),
        statusLive: ThemeHexColor(hex: 0x15803D),
        statusWarning: ThemeHexColor(hex: 0x9A5804),
        statusError: ThemeHexColor(hex: 0xB91C1C)
    )

    private static let paperbackStudioPalette = ThemePalette(
        bgPrimary: ThemeHexColor(hex: 0xF7F4EE),
        bgGrouped: ThemeHexColor(hex: 0xEDE9E0),
        surfaceCard: ThemeHexColor(hex: 0xFFFFFF),
        surfaceElevated: ThemeHexColor(hex: 0xFFFFFF),
        surfaceStroke: ThemeHexColor(hex: 0xDDD6C8),
        textPrimary: ThemeHexColor(hex: 0x1C1917),
        textSecondary: ThemeHexColor(hex: 0x57534E),
        accentPrimary: ThemeHexColor(hex: 0x0F766E),
        onAccent: ThemeHexColor(hex: 0xFFFFFF),
        camFront: ThemeHexColor(hex: 0x0369A1),
        camRear: ThemeHexColor(hex: 0x6D28D9),
        statusLive: ThemeHexColor(hex: 0x15803D),
        statusWarning: ThemeHexColor(hex: 0xB45309),
        statusError: ThemeHexColor(hex: 0xC81E1E)
    )

    private static let alabasterSpecPalette = ThemePalette(
        bgPrimary: ThemeHexColor(hex: 0xF7F6F2),
        bgGrouped: ThemeHexColor(hex: 0xECEAE2),
        surfaceCard: ThemeHexColor(hex: 0xFFFFFF),
        surfaceElevated: ThemeHexColor(hex: 0xFFFFFF),
        surfaceStroke: ThemeHexColor(hex: 0xD6D3C9),
        textPrimary: ThemeHexColor(hex: 0x161817),
        textSecondary: ThemeHexColor(hex: 0x4A4E4C),
        accentPrimary: ThemeHexColor(hex: 0x0F6E66),
        onAccent: ThemeHexColor(hex: 0xFFFFFF),
        camFront: ThemeHexColor(hex: 0x0369A1),
        camRear: ThemeHexColor(hex: 0x6D28D9),
        statusLive: ThemeHexColor(hex: 0x15803D),
        statusWarning: ThemeHexColor(hex: 0xA14B00),
        statusError: ThemeHexColor(hex: 0xB91C1C)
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
