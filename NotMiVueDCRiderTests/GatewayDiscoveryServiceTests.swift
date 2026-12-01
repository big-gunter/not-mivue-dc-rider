import Foundation
import XCTest

@testable import NotMiVueDCRider

final class GatewayDiscoveryServiceTests: XCTestCase {
    func testDeriveSubnetGatewaysForNonRFC1918DashcamSubnet() {
        let candidates = GatewayDiscoveryService.deriveSubnetGateways(
            fromIPv4: "192.72.1.50",
            netmask: "255.255.255.0"
        )

        XCTAssertEqual(candidates, ["192.72.1.1", "192.72.1.254"])
    }

    func testDeriveSubnetGatewaysForStandardDashcamSubnet() {
        let candidates = GatewayDiscoveryService.deriveSubnetGateways(
            fromIPv4: "192.168.1.42",
            netmask: "255.255.255.0"
        )

        XCTAssertEqual(candidates, ["192.168.1.1", "192.168.1.254"])
    }

    func testRankCandidatesPrioritizesManualOverrideAndDeduplicates() {
        let derived = GatewayDiscoveryService.deriveSubnetGateways(
            fromIPv4: "192.72.1.50",
            netmask: "255.255.255.0"
        )

        let ranked = GatewayDiscoveryService.rankCandidates(
            manualOverride: "192.168.42.1",
            derivedFromWiFi: derived
        )

        XCTAssertEqual(ranked.first, "192.168.42.1")
        XCTAssertTrue(ranked.contains("192.72.1.1"))
        XCTAssertTrue(ranked.contains("192.72.1.254"))
        XCTAssertEqual(Set(ranked).count, ranked.count)
    }

    func testDefaultKnownGatewaysPrioritize19216801() {
        XCTAssertEqual(GatewayDiscoveryService.knownDashcamGateways.first, "192.168.0.1")
    }
}
