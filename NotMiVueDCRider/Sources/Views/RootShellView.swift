import SwiftUI

/// Adaptive 3-tab root shell (`Live View`, `Library`, `Camera`) supporting iPhone bottom tabs and iPad sidebar.
struct RootShellView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @State private var isLiveFullscreen = false
    @State private var isLiveHUDHidden = false

    private var shouldHideTabBar: Bool {
        guard store.selectedTab == .liveView else { return false }
        if isLiveFullscreen { return true }
        return verticalSizeClass == .compact && isLiveHUDHidden
    }

    var body: some View {
        @Bindable var bindableStore = store

        TabView(selection: $bindableStore.selectedTab) {
            Tab("Live View", systemImage: "video.fill", value: AppTab.liveView) {
                LiveView(
                    isFullscreen: $isLiveFullscreen,
                    isHUDHidden: $isLiveHUDHidden
                )
                .toolbarVisibility(shouldHideTabBar ? .hidden : .visible, for: .tabBar)
            }

            Tab("Library", systemImage: "film.stack.fill", value: AppTab.library) {
                LibraryView()
            }

            Tab("Camera", systemImage: "gearshape.fill", value: AppTab.camera) {
                CameraView()
            }
            .badge(store.shouldShowCameraAlertBadge ? Text("!") : nil)
        }
        .tabViewStyle(.sidebarAdaptable)
        .applyRiderTheme(store.selectedTheme)
        .overlay(alignment: .top) {
            if let message = store.toastMessage {
                Text(message)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(RiderColor.hudText)
                    .padding(.horizontal, RiderSpacing.md)
                    .padding(.vertical, 10)
                    .videoHUDGlass(in: Capsule(), interactive: false)
                    .padding(.top, 60)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .sheet(isPresented: $bindableStore.isGuidedConnectPresented) {
            GuidedConnectSheet()
                .applyRiderTheme(store.selectedTheme)
        }
        .sheet(isPresented: $bindableStore.isDiagnosticsPresented) {
            ConnectionDiagnosticsSheet()
                .applyRiderTheme(store.selectedTheme)
        }
        .sheet(isPresented: $bindableStore.isConnectionPopoverPresented) {
            ConnectionQuickSheet()
                .presentationDetents([.medium, .large])
                .applyRiderTheme(store.selectedTheme)
        }
    }
}

/// Quick connection & keep-alive summary sheet presented when tapping the global Connection Status Pill.
struct ConnectionQuickSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Group {
                    Section("Status") {
                        LabeledContent("State", value: store.connectionState.pillTitle)
                        if let info = store.connectionState.activeDeviceInfo {
                            LabeledContent("Model", value: info.model)
                            LabeledContent("Gateway IP", value: info.gatewayIP)
                                .font(RiderFont.telemetry)
                            LabeledContent("Keep-Alive", value: store.keepAliveManager.statusSummary)
                                .font(RiderFont.telemetrySM)
                        } else {
                            LabeledContent("Detected Gateway", value: store.detectedGatewayDisplay)
                                .font(RiderFont.telemetry)
                        }
                    }

                    if !store.keepAliveManager.recentPingLogs.isEmpty {
                        Section("Recent Heartbeats") {
                            ForEach(store.keepAliveManager.recentPingLogs.prefix(5)) { entry in
                                KeepAlivePingRow(entry: entry)
                            }
                        }
                    }

                    Section {
                        if store.connectionState.isConnectedOrWarning {
                            Button {
                                Task { await store.retryKeepAliveNow() }
                            } label: {
                                Label("Send Keep-Alive Now", systemImage: "waveform.path.ecg")
                                    .frame(minHeight: RiderSpacing.minTap)
                            }

                            Button(role: .destructive) {
                                Task {
                                    await store.disconnectCamera()
                                    dismiss()
                                }
                            } label: {
                                Label("Disconnect", systemImage: "wifi.slash")
                                    .frame(minHeight: RiderSpacing.minTap)
                            }
                        } else {
                            Button {
                                dismiss()
                                store.isGuidedConnectPresented = true
                            } label: {
                                Label("Connect to Camera", systemImage: "wifi")
                                    .frame(minHeight: RiderSpacing.minTap)
                            }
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
            .navigationTitle("Connection & Keep-Alive")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

#Preview {
    RootShellView()
        .environment(AppStore())
}
