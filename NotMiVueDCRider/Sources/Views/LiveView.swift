import SwiftUI
import UIKit

/// Zero-crop Front / Rear / Dual live camera monitoring screen with geometry-driven orientation layout.
struct LiveView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Binding var isFullscreen: Bool
    @Binding var isHUDHidden: Bool

    @State private var cameraMode: CameraViewMode = .dual
    @State private var snapshotFlashOpacity: Double = 0
    @State private var autoHideHUDTask: Task<Void, Never>?
    @State private var frontPlayer = RTSPStreamPlayer()
    @State private var rearPlayer = RTSPStreamPlayer()
    @State private var isViewVisible = false
    @State private var hasAppliedInitialViewMode = false

    var body: some View {
        GeometryReader { geometry in
            let isWideLayout = geometry.size.width > geometry.size.height

            ZStack {
                RiderColor.bgViewport.ignoresSafeArea()

                if let deviceInfo = store.connectionState.activeDeviceInfo {
                    viewportStage(isWideLayout: isWideLayout, deviceInfo: deviceInfo)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            toggleHUDVisibility()
                        }

                    if !isHUDHidden {
                        hudOverlay(isWideLayout: isWideLayout, deviceInfo: deviceInfo)
                            .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98)))
                    }
                } else {
                    LiveViewDisconnectedStage()
                }

                if snapshotFlashOpacity > 0 {
                    Color.white
                        .opacity(snapshotFlashOpacity)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }
            }
        }
        .statusBarHidden(isFullscreen || isHUDHidden)
        .onAppear {
            isViewVisible = true
            if !hasAppliedInitialViewMode {
                cameraMode = store.defaultViewMode
                hasAppliedInitialViewMode = true
            }
            updateIdleTimer()
            scheduleHUDAutoHideIfNeeded()
            syncStreams()
        }
        .onChange(of: store.connectionState) { _, _ in
            updateIdleTimer()
            scheduleHUDAutoHideIfNeeded()
            syncStreams()
        }
        .onChange(of: cameraMode) { _, _ in
            syncStreams()
        }
        .onChange(of: isFullscreen) { _, _ in
            scheduleHUDAutoHideIfNeeded()
        }
        .onChange(of: isHUDHidden) { _, _ in
            scheduleHUDAutoHideIfNeeded()
        }
        .onDisappear {
            isViewVisible = false
            autoHideHUDTask?.cancel()
            frontPlayer.stop()
            rearPlayer.stop()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onKeyPress("1") { cameraMode = .front; return .handled }
        .onKeyPress("2") { cameraMode = .rear; return .handled }
        .onKeyPress("3") { cameraMode = .dual; return .handled }
        .onKeyPress("f") { isFullscreen.toggle(); return .handled }
        .onKeyPress(.escape) {
            if isFullscreen { isFullscreen = false }
            if isHUDHidden { isHUDHidden = false }
            return .handled
        }
    }

    @ViewBuilder
    private func viewportStage(isWideLayout: Bool, deviceInfo: DashcamDeviceInfo) -> some View {
        let frontAspect = frontPlayer.videoAspectRatio ?? (16.0 / 9.0)
        let rearAspect = rearPlayer.videoAspectRatio ?? (16.0 / 9.0)

        switch cameraMode {
        case .front:
            frontPane(deviceInfo: deviceInfo)
                .aspectRatio(frontAspect, contentMode: .fit)

        case .rear:
            rearPane(deviceInfo: deviceInfo)
                .aspectRatio(rearAspect, contentMode: .fit)

        case .dual:
            if isWideLayout {
                HStack(spacing: 0) {
                    frontPane(deviceInfo: deviceInfo)
                        .aspectRatio(frontAspect, contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    RiderColor.dualDivider
                        .frame(width: RiderSpacing.dualGap)
                        .ignoresSafeArea(.container, edges: .vertical)

                    rearPane(deviceInfo: deviceInfo)
                        .aspectRatio(rearAspect, contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                VStack(spacing: 0) {
                    frontPane(deviceInfo: deviceInfo)
                        .aspectRatio(frontAspect, contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    RiderColor.dualDivider
                        .frame(height: RiderSpacing.dualGap)
                        .ignoresSafeArea(.container, edges: .horizontal)

                    rearPane(deviceInfo: deviceInfo)
                        .aspectRatio(rearAspect, contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    private func frontPane(deviceInfo: DashcamDeviceInfo) -> some View {
        StreamViewportPane(
            channel: .front,
            showBadge: !isHUDHidden,
            isDemoMode: deviceInfo.isDemoMode,
            isRecording: deviceInfo.isRecording,
            streamURL: deviceInfo.frontStreamURL,
            player: frontPlayer,
            onOpenDiagnostics: { store.isDiagnosticsPresented = true }
        )
    }

    private func rearPane(deviceInfo: DashcamDeviceInfo) -> some View {
        StreamViewportPane(
            channel: .rear,
            showBadge: !isHUDHidden,
            isDemoMode: deviceInfo.isDemoMode,
            isRecording: deviceInfo.isRecording,
            streamURL: deviceInfo.rearStreamURL,
            player: rearPlayer,
            onSwitchToFront: { cameraMode = .front },
            onOpenDiagnostics: { store.isDiagnosticsPresented = true }
        )
    }

    private func hudOverlay(isWideLayout: Bool, deviceInfo: DashcamDeviceInfo) -> some View {
        VStack {
            // Top HUD bar
            HStack(spacing: RiderSpacing.sm) {
                ConnectionStatusPill(
                    state: store.connectionState,
                    isOnVideoStage: true,
                    onTap: { store.isConnectionPopoverPresented = true }
                )

                if isWideLayout {
                    Spacer(minLength: 0)
                    channelSwitcherPill(isWideLayout: true)
                    Spacer(minLength: 0)
                } else {
                    Spacer(minLength: 0)
                }

                recordingIndicatorPill(deviceInfo: deviceInfo)
            }
            .padding(.horizontal, RiderSpacing.md)
            .padding(.top, RiderSpacing.xs)

            Spacer()

            // Bottom HUD controls
            VStack(spacing: RiderSpacing.sm) {
                if !isWideLayout {
                    channelSwitcherPill(isWideLayout: false)
                }

                HStack(spacing: RiderSpacing.sm) {
                    snapshotButton(capabilities: deviceInfo.capabilities)
                    lockEventButton(capabilities: deviceInfo.capabilities)
                    fullscreenToggleButton
                    hideHUDButton
                }
            }
            .padding(.horizontal, RiderSpacing.md)
            .padding(.bottom, RiderSpacing.md)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private func channelSwitcherPill(isWideLayout: Bool) -> some View {
        HStack(spacing: 4) {
            ForEach(CameraViewMode.allCases) { mode in
                let selected = cameraMode == mode
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.24)) {
                        cameraMode = mode
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: mode.symbolName(isWideLayout: isWideLayout))
                            .font(.subheadline.weight(.semibold))
                        Text(mode.title)
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(selected ? RiderColor.onAccent : RiderColor.hudText)
                    .padding(.horizontal, 12)
                    .frame(minHeight: RiderSpacing.roadsideTap - 8)
                    .background(
                        selected ? RiderColor.accentPrimary : Color.clear,
                        in: Capsule()
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .sensoryFeedback(.selection, trigger: cameraMode)
                .accessibilityLabel("\(mode.title) view")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .frame(minHeight: RiderSpacing.roadsideTap)
        .videoHUDGlass(in: Capsule(), interactive: true)
    }

    private func recordingIndicatorPill(deviceInfo: DashcamDeviceInfo) -> some View {
        HStack(spacing: 6) {
            if deviceInfo.isRecording == true {
                Image(systemName: "record.circle.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(RiderColor.hudRecRed)
                Text("REC")
                    .font(RiderFont.hudPill)
            } else {
                Circle()
                    .fill(RiderColor.hudLiveGreen)
                    .frame(width: 8, height: 8)
                Text("Live Preview")
                    .font(RiderFont.hudPill)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: RiderSpacing.minTap)
        .videoHUDGlass(in: Capsule(), interactive: false)
        .accessibilityLabel(deviceInfo.isRecording == true ? "Recording active" : "Live preview active")
    }

    private func snapshotButton(capabilities: DashcamCapabilities) -> some View {
        Button {
            if capabilities.supportsSnapshot {
                triggerFlash()
                Task { await store.captureSnapshot() }
            } else {
                store.showToast("Not available on this firmware.")
            }
        } label: {
            Image(systemName: "camera.shutter.button.fill")
                .font(.title3.weight(.semibold))
                .frame(width: RiderSpacing.roadsideTap, height: RiderSpacing.roadsideTap)
                .opacity(capabilities.supportsSnapshot ? 1.0 : 0.45)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .videoHUDGlass(in: Circle(), interactive: true)
        .accessibilityLabel("Take Snapshot")
        .accessibilityHint(capabilities.supportsSnapshot ? "Saves a photo on the camera" : "Not available on this firmware")
    }

    private func lockEventButton(capabilities: DashcamCapabilities) -> some View {
        Button {
            if capabilities.supportsEventLock {
                Task { await store.lockCurrentEvent() }
            } else {
                store.showToast("Not available on this firmware.")
            }
        } label: {
            Image(systemName: "lock.fill")
                .font(.title3.weight(.semibold))
                .foregroundStyle(capabilities.supportsEventLock ? RiderColor.statusWarning : RiderColor.hudText)
                .frame(width: RiderSpacing.roadsideTap, height: RiderSpacing.roadsideTap)
                .opacity(capabilities.supportsEventLock ? 1.0 : 0.45)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .videoHUDGlass(in: Circle(), interactive: true)
        .accessibilityLabel("Lock Event Clip")
        .accessibilityHint(
            capabilities.supportsEventLock
                ? "Protects current recording as an Event clip"
                : "Not available on this firmware"
        )
    }

    private var fullscreenToggleButton: some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                isFullscreen.toggle()
            }
        } label: {
            Image(systemName: isFullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                .font(.title3.weight(.semibold))
                .frame(width: RiderSpacing.roadsideTap, height: RiderSpacing.roadsideTap)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .videoHUDGlass(in: Circle(), interactive: true)
        .accessibilityLabel(isFullscreen ? "Exit Fullscreen" : "Enter Fullscreen")
    }

    private var hideHUDButton: some View {
        Button {
            toggleHUDVisibility()
        } label: {
            Image(systemName: "eye.slash.fill")
                .font(.title3.weight(.semibold))
                .frame(width: RiderSpacing.roadsideTap, height: RiderSpacing.roadsideTap)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .videoHUDGlass(in: Circle(), interactive: true)
        .accessibilityLabel("Hide HUD Controls")
    }

    private func toggleHUDVisibility() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
            isHUDHidden.toggle()
        }
    }

    private func scheduleHUDAutoHideIfNeeded() {
        autoHideHUDTask?.cancel()
        autoHideHUDTask = nil

        let delay = store.autoHideHUDSeconds
        guard isFullscreen,
              !isHUDHidden,
              delay > 0,
              store.connectionState.isConnectedOrWarning else {
            return
        }

        autoHideHUDTask = Task {
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                isHUDHidden = true
            }
        }
    }

    private func triggerFlash() {
        guard !reduceMotion else { return }
        snapshotFlashOpacity = 0.45
        withAnimation(.easeOut(duration: 0.16)) {
            snapshotFlashOpacity = 0
        }
    }

    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled =
            store.keepScreenAwakeInLiveView && store.connectionState.isConnectedOrWarning
    }

    private func syncStreams() {
        guard isViewVisible,
              let deviceInfo = store.connectionState.activeDeviceInfo,
              !deviceInfo.isDemoMode else {
            frontPlayer.stop()
            rearPlayer.stop()
            return
        }

        let wantsFront = cameraMode == .front || cameraMode == .dual
        let wantsRear = cameraMode == .rear || cameraMode == .dual

        if wantsFront, let frontURL = deviceInfo.frontStreamURL {
            frontPlayer.start(url: frontURL)
        } else {
            frontPlayer.stop()
        }

        if wantsRear, let rearURL = deviceInfo.rearStreamURL {
            rearPlayer.start(url: rearURL)
        } else {
            rearPlayer.stop()
        }
    }
}

#Preview("Disconnected") {
    LiveView(isFullscreen: .constant(false), isHUDHidden: .constant(false))
        .environment(AppStore())
}

private struct LiveViewDisconnectedStage: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(spacing: RiderSpacing.md) {
            HStack {
                ConnectionStatusPill(
                    state: store.connectionState,
                    isOnVideoStage: true,
                    onTap: { store.isConnectionPopoverPresented = true }
                )
                Spacer()
            }
            .padding(.horizontal, RiderSpacing.md)
            .padding(.top, RiderSpacing.xs)

            Spacer()

            VStack(spacing: RiderSpacing.md) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(RiderColor.statusError)

                Text("Not Connected to MiVue")
                    .font(.title2.bold())
                    .foregroundStyle(RiderColor.hudText)

                Text("Join MiVue_{UID} in Settings → Wi-Fi, or browse previously downloaded clips offline in Saved in Files.")
                    .font(.subheadline)
                    .foregroundStyle(RiderColor.hudText.opacity(0.78))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 380)

                VStack(spacing: RiderSpacing.sm) {
                    Button {
                        store.isGuidedConnectPresented = true
                    } label: {
                        Label("Connect to Camera", systemImage: "wifi")
                            .font(.headline)
                            .foregroundStyle(RiderColor.onAccent)
                            .frame(maxWidth: 300, minHeight: RiderSpacing.roadsideTap)
                            .background(
                                RiderColor.accentPrimary,
                                in: RoundedRectangle(cornerRadius: RiderRadius.card, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)

                    Button {
                        store.jumpToSavedInFiles()
                    } label: {
                        Label("View Saved in Files", systemImage: "folder.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(RiderColor.hudText)
                            .frame(maxWidth: 300, minHeight: RiderSpacing.minTap)
                            .background(
                                RiderColor.hudScrim,
                                in: RoundedRectangle(cornerRadius: RiderRadius.chip, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: RiderRadius.chip, style: .continuous)
                                    .strokeBorder(RiderColor.hudStroke, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)

                    Button {
                        Task { await store.connectToCamera(enableDemoMode: true) }
                    } label: {
                        Text("Preview in Demo Mode")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(RiderColor.accentPrimary)
                            .frame(minHeight: RiderSpacing.minTap)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(RiderSpacing.lg)

            Spacer()
        }
    }
}
