import SwiftUI
import UIKit

/// Safe read-only HTTP port 80 probe runner & privacy-sanitized diagnostic exporter.
struct ConnectionDiagnosticsSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var copiedConfirmation = false

    private var displayedResults: [ProbeEndpointResult] {
        store.isProbing ? store.liveProbeResults : (store.lastProbeReport?.results ?? store.liveProbeResults)
    }

    var body: some View {
        @Bindable var bindableStore = store

        NavigationStack {
            List {
                Section("Network Environment") {
                    HStack {
                        Text("Local Network Permission")
                        Spacer()
                        Text(store.localNetworkStatus.rawValue)
                            .font(RiderFont.telemetrySM)
                            .foregroundStyle(
                                store.localNetworkStatus == .denied ? RiderColor.statusError : RiderColor.textSecondary
                            )
                    }

                    if store.localNetworkStatus == .denied {
                        Button {
                            store.openAppSettings()
                        } label: {
                            Label("Open App Settings", systemImage: "arrow.up.forward.app.fill")
                                .foregroundStyle(RiderColor.statusError)
                        }
                    }

                    LabeledContent("Active Wi-Fi Interface") {
                        Text(store.wifiInterfaceInfo.map { "\($0.interfaceName) (\($0.localIP))" } ?? "Not Detected")
                            .font(RiderFont.telemetrySM)
                    }

                    LabeledContent("Target Gateway IP") {
                        Text(store.detectedGatewayDisplay)
                            .font(RiderFont.telemetrySM)
                    }

                    HStack {
                        Text("Custom IP Override")
                        Spacer()
                        TextField("e.g. 192.72.1.1", text: $bindableStore.customGatewayOverride)
                            .font(RiderFont.telemetrySM)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.numbersAndPunctuation)
                            .autocorrectionDisabled()
                            .frame(maxWidth: 160)
                    }

                    LabeledContent("HTTP Port 80") {
                        if store.port80Reachable {
                            Text("Yes (\(store.port80LatencyMs ?? 1) ms)")
                                .font(RiderFont.telemetrySM)
                                .foregroundStyle(RiderColor.statusLive)
                        } else {
                            Text("Not Verified")
                                .font(RiderFont.telemetrySM)
                                .foregroundStyle(RiderColor.textSecondary)
                        }
                    }

                    LabeledContent("Keep-Alive") {
                        Text(store.keepAliveManager.statusSummary)
                            .font(RiderFont.telemetrySM)
                    }
                }

                if !store.keepAliveManager.recentPingLogs.isEmpty {
                    Section("Keep-Alive Activity (\(store.keepAliveManager.recentPingLogs.count))") {
                        ForEach(store.keepAliveManager.recentPingLogs) { entry in
                            KeepAlivePingRow(entry: entry)
                        }
                    }
                }

                Section {
                    Button {
                        Task { await store.runSafeEndpointProbe() }
                    } label: {
                        HStack {
                            Spacer()
                            if store.isProbing {
                                ProgressView()
                                    .tint(RiderColor.onAccent)
                                    .padding(.trailing, 8)
                                Text("Probing HTTP :80 Endpoints…")
                                    .font(.headline)
                            } else {
                                Label("Run Safe Endpoint Probe", systemImage: "terminal.fill")
                                    .font(.headline)
                            }
                            Spacer()
                        }
                        .foregroundStyle(RiderColor.onAccent)
                        .frame(minHeight: RiderSpacing.roadsideTap)
                        .background(RiderColor.accentPrimary, in: RoundedRectangle(cornerRadius: RiderRadius.card))
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isProbing)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                } footer: {
                    Text("Strictly read-only GET requests. Never modifies camera settings, deletes files, or formats SD cards.")
                }

                if !displayedResults.isEmpty {
                    Section("Probed Endpoints (\(displayedResults.count))") {
                        ForEach(displayedResults) { result in
                            DisclosureGroup {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("GET \(result.path)")
                                        .font(RiderFont.probeLog)
                                        .foregroundStyle(RiderColor.textSecondary)

                                    if !result.sanitizedHeaders.isEmpty {
                                        Text("Headers: \(result.sanitizedHeaders.description)")
                                            .font(RiderFont.probeLog)
                                            .foregroundStyle(RiderColor.textSecondary)
                                    }

                                    if !result.sanitizedSnippet.isEmpty {
                                        Text(result.sanitizedSnippet)
                                            .font(RiderFont.probeLog)
                                            .foregroundStyle(RiderColor.textPrimary)
                                            .padding(8)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .background(RiderColor.bgPrimary, in: RoundedRectangle(cornerRadius: 8))
                                    }
                                }
                                .padding(.vertical, 4)
                            } label: {
                                HStack(spacing: RiderSpacing.xs) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(result.name)
                                            .font(.subheadline.weight(.semibold))
                                        Text(result.statusBadgeLabel)
                                            .font(RiderFont.telemetrySM)
                                            .foregroundStyle(badgeColor(for: result))
                                    }
                                    Spacer()
                                    Text("\(result.latencyMs) ms")
                                        .font(RiderFont.telemetrySM)
                                        .foregroundStyle(RiderColor.textSecondary)
                                }
                            }
                        }
                    }
                }

                if let report = store.lastProbeReport {
                    Section("Sanitized Report Export") {
                        HStack(spacing: RiderSpacing.xs) {
                            Image(systemName: "hand.raised.fill")
                                .foregroundStyle(RiderColor.statusLive)
                            Text(
                                "Reports automatically redact Wi-Fi UIDs/passwords, " +
                                    "camera serials, GPS coordinates, and media filenames."
                            )
                            .font(.caption)
                            .foregroundStyle(RiderColor.textSecondary)
                        }

                        Button {
                            UIPasteboard.general.string = report.formattedTextReport
                            copiedConfirmation = true
                            store.showToast("Sanitized report copied")
                        } label: {
                            Label(
                                copiedConfirmation ? "Copied Sanitized Report" : "Copy Sanitized Report",
                                systemImage: copiedConfirmation ? "checkmark.circle.fill" : "doc.on.doc"
                            )
                            .frame(minHeight: RiderSpacing.minTap)
                        }

                        ShareLink(item: report.formattedTextReport) {
                            Label("Share Diagnostic Log", systemImage: "square.and.arrow.up")
                                .frame(minHeight: RiderSpacing.minTap)
                        }
                    }
                }
            }
            .navigationTitle("Diagnostics & Probe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                store.refreshWiFiEnvironment()
            }
        }
    }

    private func badgeColor(for result: ProbeEndpointResult) -> Color {
        if result.isHealthy200 { return RiderColor.statusLive }
        if result.isCapabilityUnsupported { return RiderColor.statusWarning }
        return RiderColor.statusError
    }
}

/// Concise single heartbeat entry row shared by `ConnectionQuickSheet` and `ConnectionDiagnosticsSheet`.
struct KeepAlivePingRow: View {
    let entry: KeepAlivePingLogEntry

    var body: some View {
        HStack(spacing: RiderSpacing.xs) {
            Circle()
                .fill(entry.succeeded ? RiderColor.statusLive : RiderColor.statusError)
                .frame(width: 8, height: 8)
            Text(entry.timestamp.formatted(date: .omitted, time: .standard))
                .font(RiderFont.telemetrySM)
                .foregroundStyle(RiderColor.textSecondary)
            Spacer()
            Text(entry.summary)
                .font(RiderFont.telemetrySM)
                .foregroundStyle(entry.succeeded ? RiderColor.textPrimary : RiderColor.statusError)
                .lineLimit(1)
        }
    }
}

#Preview {
    ConnectionDiagnosticsSheet()
        .environment(AppStore())
}
