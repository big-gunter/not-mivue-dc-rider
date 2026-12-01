import Darwin
import Foundation
import Network

/// Snapshot of the device's active Wi-Fi IPv4 interface.
struct WiFiInterfaceInfo: Equatable, Sendable {
    let interfaceName: String
    let localIP: String
    let netmask: String?
    let derivedGateways: [String]
}

/// Protocol enabling deterministic unit testing of Wi-Fi gateway discovery.
protocol GatewayDiscoveryProviding: Sendable {
    func inspectActiveWiFiInterface() -> WiFiInterfaceInfo?
    func rankedCandidateGateways(manualOverride: String?) -> [String]
    func checkHTTPPort80Reachability(host: String, timeout: TimeInterval) async -> (reachable: Bool, latencyMs: Int?)
}

/// Inspects active Wi-Fi interface (`en0`) via `getifaddrs` and ranks candidate dashcam gateway IPs.
final class GatewayDiscoveryService: GatewayDiscoveryProviding, @unchecked Sendable {
    /// Known default gateway IPs commonly used by AIT/MiVue/Novatek dashcams (`192.168.0.1` prioritized).
    static let knownDashcamGateways: [String] = [
        "192.168.0.1",
        "192.168.1.254",
        "192.168.1.1",
        "192.168.42.1",
        "192.72.1.1"
    ]

    private let urlSession: URLSession

    init(urlSession: URLSession = .shared) {
        self.urlSession = urlSession
    }

    func inspectActiveWiFiInterface() -> WiFiInterfaceInfo? {
        var ifaddrPointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPointer) == 0, let firstAddr = ifaddrPointer else {
            return nil
        }
        defer { freeifaddrs(ifaddrPointer) }

        var fallbackMatch: WiFiInterfaceInfo?
        var cursor: UnsafeMutablePointer<ifaddrs>? = firstAddr

        while let interface = cursor?.pointee {
            defer { cursor = interface.ifa_next }

            guard let addr = interface.ifa_addr,
                  addr.pointee.sa_family == UInt8(AF_INET) else {
                continue
            }

            let flags = Int32(interface.ifa_flags)
            let isUpAndRunning = (flags & (IFF_UP | IFF_RUNNING)) == (IFF_UP | IFF_RUNNING)
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            guard isUpAndRunning, !isLoopback else { continue }

            let name = String(cString: interface.ifa_name)
            guard name == "en0" || name.hasPrefix("en") else { continue }

            guard let ip = Self.ipv4String(from: addr) else { continue }
            let netmask = interface.ifa_netmask.flatMap { Self.ipv4String(from: $0) }
            let gateways = Self.deriveSubnetGateways(fromIPv4: ip, netmask: netmask)
            let info = WiFiInterfaceInfo(
                interfaceName: name,
                localIP: ip,
                netmask: netmask,
                derivedGateways: gateways
            )

            if name == "en0" {
                return info
            }
            if fallbackMatch == nil {
                fallbackMatch = info
            }
        }

        return fallbackMatch
    }

    func rankedCandidateGateways(manualOverride: String?) -> [String] {
        let interfaceInfo = inspectActiveWiFiInterface()
        return Self.rankCandidates(
            manualOverride: manualOverride,
            derivedFromWiFi: interfaceInfo?.derivedGateways ?? [],
            knownDefaults: Self.knownDashcamGateways
        )
    }

    func checkHTTPPort80Reachability(host: String, timeout: TimeInterval = 2.0) async -> (reachable: Bool, latencyMs: Int?) {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: "http://\(trimmed)/") else {
            return (false, nil)
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = "GET"
        request.setValue(LenientHTTPClient.mimickedUserAgent, forHTTPHeaderField: "User-Agent")

        let start = ContinuousClock.now
        do {
            let (_, response) = try await urlSession.data(for: request)
            let elapsed = ContinuousClock.now - start
            let ms = Int(elapsed.components.seconds * 1_000) + Int(elapsed.components.attoseconds / 1_000_000_000_000_000)
            if let httpResponse = response as? HTTPURLResponse, (100...599).contains(httpResponse.statusCode) {
                return (true, max(1, ms))
            }
            return (false, nil)
        } catch {
            return (false, nil)
        }
    }

    // MARK: - Pure Subnet Helpers

    /// Combines manual override, Wi-Fi subnet-derived gateways, and known defaults without duplicates.
    static func rankCandidates(
        manualOverride: String?,
        derivedFromWiFi: [String],
        knownDefaults: [String] = knownDashcamGateways
    ) -> [String] {
        var ordered: [String] = []

        if let manual = manualOverride?.trimmingCharacters(in: .whitespacesAndNewlines),
           isValidIPv4(manual) {
            ordered.append(manual)
        }

        for ip in derivedFromWiFi where isValidIPv4(ip) && !ordered.contains(ip) {
            ordered.append(ip)
        }

        for ip in knownDefaults where isValidIPv4(ip) && !ordered.contains(ip) {
            ordered.append(ip)
        }

        return ordered
    }

    /// Derives likely gateway IPv4 addresses (`x.y.z.1` and `x.y.z.254`) from a local Wi-Fi IP and optional netmask.
    static func deriveSubnetGateways(fromIPv4 ip: String, netmask: String? = nil) -> [String] {
        guard let ipValue = ipv4ToUInt32(ip) else { return [] }

        let maskValue: UInt32
        if let netmask, let parsedMask = ipv4ToUInt32(netmask), parsedMask != 0 {
            maskValue = parsedMask
        } else {
            // Default /24 subnet mask if omitted.
            maskValue = 0xFFFF_FF00
        }

        let network = ipValue & maskValue
        let broadcast = network | ~maskValue

        var candidates: [String] = []
        let firstHost = network &+ 1
        let lastHost = broadcast &- 1

        if firstHost < broadcast, firstHost != ipValue {
            candidates.append(uint32ToIPv4(firstHost))
        }
        if lastHost > network, lastHost != ipValue {
            let lastHostString = uint32ToIPv4(lastHost)
            if !candidates.contains(lastHostString) {
                candidates.append(lastHostString)
            }
        }

        // Also ensure /24 .1 and .254 fallbacks if subnet mask was broader (e.g. /16).
        let octets = ip.split(separator: ".").map(String.init)
        if octets.count == 4 {
            let dotOne = "\(octets[0]).\(octets[1]).\(octets[2]).1"
            let dot254 = "\(octets[0]).\(octets[1]).\(octets[2]).254"
            if dotOne != ip, !candidates.contains(dotOne) { candidates.append(dotOne) }
            if dot254 != ip, !candidates.contains(dot254) { candidates.append(dot254) }
        }

        return candidates
    }

    static func isValidIPv4(_ address: String) -> Bool {
        ipv4ToUInt32(address) != nil
    }

    private static func ipv4ToUInt32(_ ip: String) -> UInt32? {
        let parts = ip.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var result: UInt32 = 0
        for part in parts {
            guard let byte = UInt8(part) else { return nil }
            result = (result << 8) | UInt32(byte)
        }
        return result
    }

    private static func uint32ToIPv4(_ value: UInt32) -> String {
        let b1 = (value >> 24) & 0xFF
        let b2 = (value >> 16) & 0xFF
        let b3 = (value >> 8) & 0xFF
        let b4 = value & 0xFF
        return "\(b1).\(b2).\(b3).\(b4)"
    }

    private static func ipv4String(from sockaddrPtr: UnsafePointer<sockaddr>) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        var addrIn = sockaddrPtr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
        guard inet_ntop(AF_INET, &addrIn, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil else {
            return nil
        }
        let utf8Bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(bytes: utf8Bytes, encoding: .utf8)
    }
}
