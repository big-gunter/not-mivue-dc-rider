import Foundation
import SwiftUI
import UIKit
import XCTest

@testable import NotMiVueDCRider

final class ThemePaletteTests: XCTestCase {
    func testAllSeventeenThemesAndPreferredColorSchemes() {
        XCTAssertEqual(AppTheme.allCases.count, 17)
        XCTAssertEqual(
            AppTheme.allCases,
            [
                .systemDefault,
                .darkGreen,
                .solarizedDark,
                .solarizedLight,
                .red,
                .race,
                .superbikeCorsa,
                .deepHorizon,
                .titanium,
                .twilightTouring,
                .nordicTwilight,
                .cobaltAudit,
                .sakuraNight,
                .pacificMist,
                .canyonTrail,
                .paperbackStudio,
                .alabasterSpec
            ]
        )

        XCTAssertNil(AppTheme.systemDefault.preferredColorScheme)
        XCTAssertEqual(AppTheme.darkGreen.preferredColorScheme, .dark)
        XCTAssertEqual(AppTheme.solarizedDark.preferredColorScheme, .dark)
        XCTAssertEqual(AppTheme.solarizedLight.preferredColorScheme, .light)
        XCTAssertNil(AppTheme.red.preferredColorScheme)
        XCTAssertEqual(AppTheme.race.preferredColorScheme, .dark)
        XCTAssertEqual(AppTheme.superbikeCorsa.preferredColorScheme, .dark)
        XCTAssertEqual(AppTheme.deepHorizon.preferredColorScheme, .dark)
        XCTAssertEqual(AppTheme.titanium.preferredColorScheme, .dark)
        XCTAssertEqual(AppTheme.twilightTouring.preferredColorScheme, .dark)
        XCTAssertEqual(AppTheme.nordicTwilight.preferredColorScheme, .dark)
        XCTAssertEqual(AppTheme.cobaltAudit.preferredColorScheme, .light)
        XCTAssertEqual(AppTheme.sakuraNight.preferredColorScheme, .dark)
        XCTAssertEqual(AppTheme.pacificMist.preferredColorScheme, .light)
        XCTAssertEqual(AppTheme.canyonTrail.preferredColorScheme, .light)
        XCTAssertEqual(AppTheme.paperbackStudio.preferredColorScheme, .light)
        XCTAssertEqual(AppTheme.alabasterSpec.preferredColorScheme, .light)
    }

    func testAllNineteenPaletteVariantsMeetWCAGAAContrast() {
        let allVariants = AppTheme.allCases.flatMap { theme in
            theme.allPalettes.enumerated().map { index, palette in
                (label: "\(theme.displayName)[\(index)]", palette: palette)
            }
        }
        XCTAssertEqual(allVariants.count, 19)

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

    @MainActor
    func testAllRiderColorsResolveOffMainThreadWithoutCrashing() async {
        let originalTheme = ThemeStore.shared.selectedTheme
        defer { ThemeStore.shared.selectedTheme = originalTheme }

        var allTokens: [Color] = []
        for theme in AppTheme.allCases {
            ThemeStore.shared.selectedTheme = theme
            allTokens.append(contentsOf: [
                RiderColor.bgPrimary,
                RiderColor.bgGrouped,
                RiderColor.surfaceCard,
                RiderColor.surfaceElevated,
                RiderColor.surfaceStroke,
                RiderColor.textPrimary,
                RiderColor.textSecondary,
                RiderColor.accentPrimary,
                RiderColor.onAccent,
                RiderColor.camFront,
                RiderColor.camRear,
                RiderColor.statusLive,
                RiderColor.statusWarning,
                RiderColor.statusError
            ])
        }

        let resolvedCount = await Task.detached(priority: .utility) {
            let lightTraits = UITraitCollection(userInterfaceStyle: .light)
            let darkTraits = UITraitCollection(userInterfaceStyle: .dark)
            var count = 0
            for color in allTokens {
                let uiColor = UIColor(color)
                let lightResolved = uiColor.resolvedColor(with: lightTraits)
                let darkResolved = uiColor.resolvedColor(with: darkTraits)
                var red: CGFloat = 0
                var green: CGFloat = 0
                var blue: CGFloat = 0
                var alpha: CGFloat = 0
                if lightResolved.getRed(&red, green: &green, blue: &blue, alpha: &alpha) {
                    count += 1
                }
                if darkResolved.getRed(&red, green: &green, blue: &blue, alpha: &alpha) {
                    count += 1
                }
            }
            return count
        }.value

        XCTAssertEqual(resolvedCount, AppTheme.allCases.count * 14 * 2)
    }
}

private struct ContrastPair {
    let label: String
    let fg: ThemeHexColor
    let bg: ThemeHexColor
}
