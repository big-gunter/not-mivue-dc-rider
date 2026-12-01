import SwiftUI
import UIKit

/// Camera tab hosting Connection & Keep-Alive card, capability-gated Camera Settings, and App Settings.
struct CameraView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var showFormatSDConfirm = false
    @State private var showDeleteAllSavedConfirm = false
    @State private var showWifiGuidanceExpanded = false

    var body: some View {
        NavigationStack {
            ZStack {
                RiderColor.bgGrouped.ignoresSafeArea()

                Form {
                    Group {
                        connectionAndKeepAliveSection
                        CameraSettingsSectionsView(showFormatSDConfirm: $showFormatSDConfirm)
                        AppSettingsSectionsView(showDeleteAllSavedConfirm: $showDeleteAllSavedConfirm)
                    }
                    .listRowBackground(RiderColor.surfaceCard)
                }
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
                .frame(maxWidth: horizontalSizeClass == .regular ? 720 : .infinity)
            }
            .navigationTitle("Camera")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    ConnectionStatusPill(
                        state: store.connectionState,
                        onTap: { store.isConnectionPopoverPresented = true }
                    )
                }
            }
            .confirmationDialog(
                "Format microSD Card?",
                isPresented: $showFormatSDConfirm,
                titleVisibility: .visible
            ) {
                Button("Format Card", role: .destructive) {
                    Task { await store.formatSDCard() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(
                    "This permanently erases ALL videos and photos on the SD card, including Events. Files app clips stay safe."
                )
            }
            .confirmationDialog(
                "Delete All Saved Clips?",
                isPresented: $showDeleteAllSavedConfirm,
                titleVisibility: .visible
            ) {
                Button("Delete All Saved Clips", role: .destructive) {
                    store.deleteAllSavedMedia()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This deletes all clips and photos stored inside RiderCam's Files app folders.")
            }
        }
    }

    // MARK: - Section 1: Connection & Keep-Alive Card

    private var connectionAndKeepAliveSection: some View {
        Section {
            VStack(alignment: .leading, spacing: RiderSpacing.sm) {
                HStack(spacing: RiderSpacing.sm) {
                    SettingIconTile(systemName: connectionIconName, tint: connectionTint)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.connectionState.pillTitle)
                            .font(.headline)
                            .foregroundStyle(RiderColor.textPrimary)
                        Text("Gateway: \(store.detectedGatewayDisplay)")
                            .font(RiderFont.telemetrySM)
                            .foregroundStyle(RiderColor.textSecondary)
                    }
                    Spacer()
                }

                if store.connectionState.isConnectedOrWarning {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Keep-Alive: \(store.keepAliveManager.statusSummary)")
                            .font(RiderFont.telemetrySM)
                            .foregroundStyle(
                                store.keepAliveManager.isIdleTimeoutRisk ? RiderColor.statusWarning : RiderColor.statusLive
                            )
                        Text("Camera Wi-Fi Auto-Off Guard: Enabled (prevents 180s idle power-off)")
                            .font(.caption)
                            .foregroundStyle(RiderColor.textSecondary)
                    }
                }

                if store.connectionState == .localNetworkDenied || store.localNetworkStatus == .denied {
                    VStack(alignment: .leading, spacing: RiderSpacing.xs) {
                        Text("Local Network Access is Off. Enable Local Network for RiderCam in iOS Settings.")
                            .font(.subheadline)
                            .foregroundStyle(RiderColor.statusError)
                        Button {
                            store.openAppSettings()
                        } label: {
                            Label("Open App Settings", systemImage: "arrow.up.forward.app.fill")
                                .font(.headline)
                                .foregroundStyle(RiderColor.onAccent)
                                .frame(maxWidth: .infinity, minHeight: RiderSpacing.roadsideTap)
                                .background(RiderColor.statusError, in: RoundedRectangle(cornerRadius: RiderRadius.card))
                        }
                        .buttonStyle(.plain)
                    }
                } else if !store.connectionState.isConnectedOrWarning {
                    DisclosureGroup("Settings → Wi-Fi → MiVue_{UID}", isExpanded: $showWifiGuidanceExpanded) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("1. Power on camera and turn on camera Wi-Fi.")
                            Text("2. Join MiVue_{UID} in iOS Settings → Wi-Fi.")
                            Text("3. Tap Keep Trying Wi-Fi / Use Without Internet when iOS prompts.")
                        }
                        .font(.caption)
                        .foregroundStyle(RiderColor.textSecondary)
                        .padding(.top, 4)
                    }
                    .font(.subheadline.weight(.medium))

                    HStack(spacing: RiderSpacing.sm) {
                        Button {
                            Task { await store.connectToCamera() }
                        } label: {
                            Label("Connect", systemImage: "wifi")
                                .font(.headline)
                                .foregroundStyle(RiderColor.onAccent)
                                .frame(maxWidth: .infinity, minHeight: RiderSpacing.roadsideTap)
                                .background(RiderColor.accentPrimary, in: RoundedRectangle(cornerRadius: RiderRadius.card))
                        }
                        .buttonStyle(.plain)

                        Button {
                            store.openAppSettings()
                        } label: {
                            Label("App Settings", systemImage: "arrow.up.forward.app.fill")
                                .font(.subheadline.weight(.semibold))
                                .frame(minHeight: RiderSpacing.roadsideTap)
                        }
                        .buttonStyle(.bordered)
                    }
                } else {
                    HStack(spacing: RiderSpacing.sm) {
                        Button {
                            Task { await store.retryKeepAliveNow() }
                        } label: {
                            Label("Ping Now", systemImage: "waveform.path.ecg")
                                .frame(maxWidth: .infinity, minHeight: RiderSpacing.minTap)
                        }
                        .buttonStyle(.bordered)

                        Button(role: .destructive) {
                            Task { await store.disconnectCamera() }
                        } label: {
                            Label("Disconnect", systemImage: "wifi.slash")
                                .frame(maxWidth: .infinity, minHeight: RiderSpacing.minTap)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            .padding(.vertical, 4)

            Button {
                store.isDiagnosticsPresented = true
            } label: {
                HStack(spacing: RiderSpacing.sm) {
                    SettingIconTile(systemName: "terminal.fill", tint: RiderColor.camFront)
                    Text("Connection Diagnostics & Endpoint Probe")
                        .foregroundStyle(RiderColor.textPrimary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(RiderColor.textSecondary)
                }
                .frame(minHeight: RiderSpacing.minTap)
            }
        } header: {
            Text("Connection & Keep-Alive")
        }
    }

    private var connectionIconName: String {
        switch store.connectionState {
        case .connected: return "wifi"
        case .connecting: return "wifi"
        case .keepAliveWarning: return "exclamationmark.triangle.fill"
        case .disconnected, .localNetworkDenied: return "wifi.exclamationmark"
        }
    }

    private var connectionTint: Color {
        switch store.connectionState {
        case .connected: return RiderColor.statusLive
        case .connecting, .keepAliveWarning: return RiderColor.statusWarning
        case .disconnected: return RiderColor.textSecondary
        case .localNetworkDenied: return RiderColor.statusError
        }
    }
}

#Preview {
    CameraView()
        .environment(AppStore())
}
