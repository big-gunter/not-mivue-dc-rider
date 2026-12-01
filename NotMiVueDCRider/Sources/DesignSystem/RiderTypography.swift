import SwiftUI

/// Typography scale pairing SF Pro with monospaced SF Mono telemetry styles.
enum RiderFont {
    static let clipTimestamp = Font.callout.weight(.semibold).monospaced().monospacedDigit()
    static let telemetry     = Font.subheadline.monospaced().monospacedDigit()
    static let telemetrySM   = Font.caption.weight(.medium).monospaced().monospacedDigit()
    static let badge         = Font.caption2.weight(.bold)
    static let hudPill       = Font.caption.weight(.semibold).monospaced().monospacedDigit()
    static let probeLog      = Font.caption.monospaced()
}
