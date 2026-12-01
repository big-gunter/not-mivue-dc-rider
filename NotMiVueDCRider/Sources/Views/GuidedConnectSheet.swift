import SwiftUI

/// Step-by-step guided connection flow for `MiVue_{UID}` direct Wi-Fi and Local Network permission.
struct GuidedConnectSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Group {
                    if store.localNetworkStatus == .denied || store.connectionState == .localNetworkDenied {
                        Section {
                            VStack(alignment: .leading, spacing: RiderSpacing.sm) {
                                Label("Local Network Access is Off", systemImage: "wifi.exclamationmark")
                                    .font(.headline)
                                    .foregroundStyle(RiderColor.statusError)

                                Text(
                                    "iOS blocked direct communication with your dashcam. " +
                                        "Open App Settings and enable the Local Network toggle."
                                )
                                .font(.subheadline)
                                .foregroundStyle(RiderColor.textSecondary)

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
                            .padding(.vertical, RiderSpacing.xs)
                        }
                    }

                    Section("1. Turn On Camera Wi-Fi") {
                        Label(
                            "Power on your MiVue Rider DC Pro and enable Wi-Fi on the camera.",
                            systemImage: "video.badge.waveform"
                        )
                        .font(.subheadline)
                    }

                    Section("2. Join Camera Wi-Fi") {
                        VStack(alignment: .leading, spacing: RiderSpacing.xs) {
                            Text("Settings → Wi-Fi → MiVue_{UID}")
                                .font(RiderFont.telemetry)
                                .foregroundStyle(RiderColor.textPrimary)

                            Text(
                                "When iOS warns that this network has no internet access, " +
                                    "tap Keep Trying Wi-Fi (or Use Without Internet)."
                            )
                            .font(.subheadline)
                            .foregroundStyle(RiderColor.textSecondary)

                            Text(
                                "Seeing timeouts while Cellular Data is active? " +
                                    "Temporarily turn off Cellular Data or Wi-Fi Assist."
                            )
                            .font(.caption)
                            .foregroundStyle(RiderColor.statusWarning)
                        }
                        .padding(.vertical, 4)

                        Button {
                            store.openAppSettings()
                        } label: {
                            Label("Open App Settings", systemImage: "arrow.up.forward.app.fill")
                                .frame(minHeight: RiderSpacing.minTap)
                        }
                    }

                    Section("3. Gateway & Local Network Checklist") {
                        checklistRow(
                            title: "1. Wi-Fi Interface Active",
                            detail: store.wifiInterfaceInfo.map { "\($0.interfaceName) (\($0.localIP))" } ?? "Waiting for Wi-Fi",
                            isComplete: store.wifiInterfaceInfo != nil
                        )
                        checklistRow(
                            title: "2. Gateway IP Detected",
                            detail: store.detectedGatewayDisplay,
                            isComplete: true
                        )
                        checklistRow(
                            title: "3. Camera HTTP (:80) Responding",
                            detail: store.connectionState.isConnectedOrWarning ? "Connected" : "Tap Connect below",
                            isComplete: store.connectionState.isConnectedOrWarning
                        )
                        checklistRow(
                            title: "4. Keep-Alive Heartbeat Active",
                            detail: store.keepAliveManager.isRunning
                                ? store.keepAliveManager.statusSummary
                                : "Starts on connect (15s default)",
                            isComplete: store.keepAliveManager.isRunning
                        )
                    }

                    Section {
                        Button {
                            Task {
                                await store.connectToCamera()
                                if store.connectionState.isConnectedOrWarning {
                                    dismiss()
                                }
                            }
                        } label: {
                            HStack {
                                Spacer()
                                if case .connecting(let step) = store.connectionState {
                                    ProgressView()
                                        .padding(.trailing, 8)
                                    Text(step)
                                        .font(.headline)
                                } else {
                                    Label("Connect to Camera", systemImage: "wifi")
                                        .font(.headline)
                                }
                                Spacer()
                            }
                            .foregroundStyle(RiderColor.onAccent)
                            .frame(minHeight: RiderSpacing.roadsideTap)
                            .background(RiderColor.accentPrimary, in: RoundedRectangle(cornerRadius: RiderRadius.card))
                        }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))

                        Button {
                            Task {
                                await store.connectToCamera(enableDemoMode: true)
                                dismiss()
                            }
                        } label: {
                            Label("Use Demo Mode (Simulated Camera)", systemImage: "sparkles.tv")
                                .frame(minHeight: RiderSpacing.minTap)
                        }

                        Button {
                            dismiss()
                            store.isDiagnosticsPresented = true
                        } label: {
                            Label("Connection Diagnostics & Endpoint Probe", systemImage: "terminal.fill")
                                .frame(minHeight: RiderSpacing.minTap)
                        }
                    }
                }
                .listRowBackground(RiderColor.surfaceCard)
            }
            .scrollContentBackground(.hidden)
            .background(RiderColor.bgGrouped)
            .navigationTitle("Connect to MiVue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .onAppear {
                store.refreshWiFiEnvironment()
            }
        }
    }

    private func checklistRow(title: String, detail: String, isComplete: Bool) -> some View {
        HStack(spacing: RiderSpacing.sm) {
            Image(systemName: isComplete ? "checkmark.circle.fill" : "circle.dashed")
                .foregroundStyle(isComplete ? RiderColor.statusLive : RiderColor.textSecondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Text(detail)
                    .font(RiderFont.telemetrySM)
                    .foregroundStyle(RiderColor.textSecondary)
            }
        }
    }
}
