import Foundation
import SwiftUI
import XCTest

@testable import NotMiVueDCRider

final class ThemePaletteTests: XCTestCase {
    func testAllElevenThemesAndPreferredColorSchemes() {
        XCTAssertEqual(AppTheme.allCases.count, 11)
        XCTAssertEqual(
            AppTheme.allCases,
            [
                .systemDefault,
                .darkGreen,
                .solarizedDark,
                .solarizedLight,
                .red,
                .race,
                .deepHorizon,
                .titanium,
                .twilightTouring,
                .nordicTwilight,
                .cobaltAudit
            ]
        )

        XCTAssertNil(AppTheme.systemDefault.preferredColorScheme)
        XCTAssertEqual(AppTheme.darkGreen.preferredColorScheme, .dark)
        XCTAssertEqual(AppTheme.solarizedDark.preferredColorScheme, .dark)
        XCTAssertEqual(AppTheme.solarizedLight.preferredColorScheme, .light)
        XCTAssertNil(AppTheme.red.preferredColorScheme)
        XCTAssertEqual(AppTheme.race.preferredColorScheme, .dark)
        XCTAssertEqual(AppTheme.deepHorizon.preferredColorScheme, .dark)
        XCTAssertEqual(AppTheme.titanium.preferredColorScheme, .dark)
        XCTAssertEqual(AppTheme.twilightTouring.preferredColorScheme, .dark)
        XCTAssertEqual(AppTheme.nordicTwilight.preferredColorScheme, .dark)
        XCTAssertEqual(AppTheme.cobaltAudit.preferredColorScheme, .light)
    }

    func testAllThirteenPaletteVariantsMeetWCAGAAContrast() {
        let allVariants = AppTheme.allCases.flatMap { theme in
            theme.allPalettes.enumerated().map { index, palette in
                (label: "\(theme.displayName)[\(index)]", palette: palette)
            }
        }
        XCTAssertEqual(allVariants.count, 13)

        let minimumRatio = 4.5
        for variant in allVariants {
            let palette = variant.palette
            let checks = [
                ContrastPair(label: "textPrimary on bgPrimary", fg: palette.textPrimary, bg: palette.bgPrimary),
                ContrastPair(label: "textPrimary on surfaceCard", fg: palette.textPrimary, bg: palette.surfaceCard),
                ContrastPair(label: "textSecondary on bgPrimary", fg: palette.textSecondary, bg: palette.bgPrimary),
                ContrastPair(label: "textSecondary on surfaceCard", fg: palette.textSecondary, bg: palette.surfaceCard),
                ContrastPair(label: "onAccent on accentPrimary", fg: palette.onAccent, bg: palette.accentPrimary),
                ContrastPair(label: "onAccent on camFront", fg: palette.onAccent, bg: palette.camFront),
                ContrastPair(label: "onAccent on camRear", fg: palette.onAccent, bg: palette.camRear),
                ContrastPair(label: "onAccent on statusLive", fg: palette.onAccent, bg: palette.statusLive),
                ContrastPair(label: "onAccent on statusWarning", fg: palette.onAccent, bg: palette.statusWarning),
                ContrastPair(label: "onAccent on statusError", fg: palette.onAccent, bg: palette.statusError)
            ]

            for pair in checks {
                let ratio = pair.fg.contrastRatio(against: pair.bg)
                XCTAssertGreaterThanOrEqual(
                    ratio,
                    minimumRatio,
                    "\(variant.label) failed WCAG AA (\(pair.label): \(String(format: "%.2f", ratio)):1)"
                )
            }
        }
    }

    @MainActor
    func testThemeStorePersistenceRoundTrip() {
        let suiteName = "org.notmivue.dcrider.themeTests.\(UUID().uuidString)"
        guard let isolatedDefaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { isolatedDefaults.removePersistentDomain(forName: suiteName) }

        let store = ThemeStore(userDefaults: isolatedDefaults)
        XCTAssertEqual(store.selectedTheme, .systemDefault)

        for theme in AppTheme.allCases {
            store.selectedTheme = theme
            let reloaded = ThemeStore(userDefaults: isolatedDefaults)
            XCTAssertEqual(reloaded.selectedTheme, theme)
        }
    }
}

private struct ContrastPair {
    let label: String
    let fg: ThemeHexColor
    let bg: ThemeHexColor
}
