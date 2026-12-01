import SwiftUI

/// Capability-aware Camera Settings and App Settings sections rendered inside `CameraView`.
struct CameraSettingsSectionsView: View {
    @Environment(AppStore.self) private var store
    @Binding var showFormatSDConfirm: Bool

    var body: some View {
        if let info = store.connectionState.activeDeviceInfo {
            Section("Storage & microSD Card") {
                if let sd = info.sdCardStorage {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("SD Card Usage")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(sd.formattedSummary)
                                .font(RiderFont.telemetrySM)
                                .foregroundStyle(RiderColor.textSecondary)
                        }

                        SDCapacityBar(storage: sd)

                        HStack(spacing: RiderSpacing.md) {
                            legendDot(color: RiderColor.accentPrimary, label: "Loops")
                            legendDot(color: RiderColor.statusWarning, label: "Events")
                            legendDot(color: RiderColor.surfaceStroke, label: "Free")
                        }
                        .font(.caption2)
                        .foregroundStyle(RiderColor.textSecondary)
                    }
                    .padding(.vertical, 4)
                }

                Button(role: .destructive) {
                    showFormatSDConfirm = true
                } label: {
                    HStack {
                        SettingIconTile(systemName: "trash.fill", tint: RiderColor.statusError)
                        if store.isFormattingSD {
                            ProgressView()
                            Text("Formatting microSD Card…")
                        } else {
                            Text("Format SD Card")
                        }
                    }
                    .frame(minHeight: RiderSpacing.minTap)
                }
                .disabled(!info.capabilities.supportsFormatSD || store.isFormattingSD)

                if !info.capabilities.supportsFormatSD {
                    Text("Not available on this firmware")
                        .font(.caption)
                        .foregroundStyle(RiderColor.textSecondary)
                }
            }

            ForEach(CameraSettingGroup.allCases) { group in
                let rows = store.cameraSettings.filter { $0.group == group }
                if !rows.isEmpty || group == .wifiSystem {
                    Section(group.rawValue) {
                        ForEach(rows) { setting in
                            cameraSettingRow(setting)
                        }

                        if group == .wifiSystem {
                            wifiSystemRows(info: info)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func wifiSystemRows(info: DashcamDeviceInfo) -> some View {
        Button {
            Task { await store.syncCameraClock() }
        } label: {
            HStack {
                SettingIconTile(systemName: "clock.arrow.circlepath", tint: RiderColor.camFront)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sync Camera Clock to iPhone")
                        .foregroundStyle(RiderColor.textPrimary)
                    if let lastSync = store.lastClockSyncLabel {
                        Text(lastSync)
                            .font(RiderFont.telemetrySM)
                            .foregroundStyle(RiderColor.statusLive)
                    } else if !info.capabilities.supportsClockSync {
                        Text("Not available on this firmware")
                            .font(.caption)
                            .foregroundStyle(RiderColor.textSecondary)
                    }
                }
            }
            .frame(minHeight: RiderSpacing.minTap)
        }
        .disabled(!info.capabilities.supportsClockSync)

        LabeledContent("Model") {
            Text(info.model)
                .font(RiderFont.telemetrySM)
                .textSelection(.enabled)
        }

        LabeledContent("Firmware") {
            Text(info.firmwareVersion)
                .font(RiderFont.telemetrySM)
                .textSelection(.enabled)
        }

        if let platform = info.platform {
            LabeledContent("Platform") {
                Text(platform)
                    .font(RiderFont.telemetrySM)
            }
        }

        if let batteryStage = info.batteryStage {
            LabeledContent("Power / Battery") {
                let ext = info.externalPower == true ? "External + " : ""
                Text("\(ext)\(batteryStage)")
                    .font(RiderFont.telemetrySM)
            }
        }

        if let isRecording = info.isRecording {
            Button {
                Task { await store.toggleCameraRecording() }
            } label: {
                HStack {
                    SettingIconTile(
                        systemName: isRecording ? "stop.circle.fill" : "record.circle.fill",
                        tint: isRecording ? RiderColor.statusError : RiderColor.statusLive
                    )
                    Text(isRecording ? "Pause Recording (Standby)" : "Start Recording")
                        .foregroundStyle(RiderColor.textPrimary)
                }
                .frame(minHeight: RiderSpacing.minTap)
            }
        }
    }

    @ViewBuilder
    private func cameraSettingRow(_ setting: CameraSetting) -> some View {
        let isDisabled: Bool = {
            if case .supported = setting.availability { return false }
            return true
        }()

        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: RiderSpacing.sm) {
                SettingIconTile(
                    systemName: setting.systemImage,
                    tint: isDisabled ? RiderColor.textSecondary : RiderColor.accentPrimary
                )

                switch setting.kind {
                case .toggle(let isOn):
                    Toggle(setting.title, isOn: Binding(
                        get: { isOn },
                        set: { newValue in
                            Task {
                                await store.updateCameraSetting(setting.id, value: newValue ? "true" : "false")
                            }
                        }
                    ))
                    .disabled(isDisabled || store.isUpdatingSettingID == setting.id)

                case .picker(let options, let selected):
                    Picker(setting.title, selection: Binding(
                        get: { selected },
                        set: { newValue in
                            Task {
                                await store.updateCameraSetting(setting.id, value: newValue)
                            }
                        }
                    )) {
                        ForEach(options, id: \.self) { option in
                            Text(option).tag(option)
                        }
                    }
                    .disabled(isDisabled || store.isUpdatingSettingID == setting.id)

                case .info(let value):
                    LabeledContent(setting.title, value: value)
                }
            }

            switch setting.availability {
            case .supported:
                if let note = setting.warningNote {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(RiderColor.textSecondary)
                }
            case .unsupported(let reason), .readOnly(let reason):
                Text(reason)
                    .font(.caption)
                    .foregroundStyle(RiderColor.statusWarning)
            case .lockedWhileRecording:
                Text("Pause recording on camera to change")
                    .font(.caption)
                    .foregroundStyle(RiderColor.statusWarning)
            }
        }
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label)
        }
    }
}

/// Offline-always-available App Settings sections (`Demo Mode`, `Keep-Alive Interval`, `Storage & Files`, `About`).
struct AppSettingsSectionsView: View {
    @Environment(AppStore.self) private var store
    @Binding var showDeleteAllSavedConfirm: Bool

    var body: some View {
        @Bindable var bindableStore = store

        ThemePickerSection()

        Section {
            Toggle(isOn: $bindableStore.isDemoMode) {
                HStack(spacing: RiderSpacing.sm) {
                    SettingIconTile(systemName: "sparkles.tv", tint: RiderColor.camRear)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Demo Mode (Simulated Camera)")
                        Text("Preview Live View, downloads, and settings without hardware")
                            .font(.caption)
                            .foregroundStyle(RiderColor.textSecondary)
                    }
                }
            }
            .onChange(of: store.isDemoMode) { _, newValue in
                Task {
                    if store.connectionState.isConnectedOrWarning {
                        await store.disconnectCamera()
                    }
                    if newValue {
                        await store.connectToCamera(enableDemoMode: true)
                    }
                }
            }

            Picker("Default Live View Mode", selection: $bindableStore.defaultViewMode) {
                ForEach(CameraViewMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }

            Picker("Auto-Hide HUD in Fullscreen", selection: $bindableStore.autoHideHUDSeconds) {
                Text("Off").tag(0)
                Text("3s").tag(3)
                Text("5s").tag(5)
                Text("10s").tag(10)
            }

            Toggle("Keep Screen Awake in Live View", isOn: $bindableStore.keepScreenAwakeInLiveView)

            Picker("Keep-Alive Interval", selection: Binding(
                get: { store.keepAliveManager.interval },
                set: { store.updateKeepAliveInterval($0) }
            )) {
                ForEach(KeepAliveInterval.allCases) { interval in
                    Text(interval.displayTitle).tag(interval)
                }
            }
        } header: {
            Text("App Settings")
        } footer: {
            Text(
                "Keep-Alive pings prevent the camera's 180-second idle auto-off. Idle Timeout Risk warns at > 120 seconds."
            )
        }

        Section("Storage & Files") {
            LabeledContent("Saved Clips Size") {
                Text(store.localStorageUsedFormatted)
                    .font(RiderFont.telemetrySM)
            }

            Button {
                store.openDocumentsInFilesApp()
            } label: {
                HStack(spacing: RiderSpacing.sm) {
                    SettingIconTile(systemName: "folder.fill", tint: RiderColor.statusLive)
                    Text("Open App Folder in Files")
                        .foregroundStyle(RiderColor.textPrimary)
                }
                .frame(minHeight: RiderSpacing.minTap)
            }

            Button(role: .destructive) {
                showDeleteAllSavedConfirm = true
            } label: {
                HStack(spacing: RiderSpacing.sm) {
                    SettingIconTile(systemName: "trash.fill", tint: RiderColor.statusError)
                    Text("Delete All Saved Clips")
                }
                .frame(minHeight: RiderSpacing.minTap)
            }
            .disabled(store.savedInFilesMedia.isEmpty)
        }

        Section {
            LabeledContent("Version") {
                Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0")
                    .font(RiderFont.telemetrySM)
            }
            LabeledContent("License", value: "MIT Open Source")
            Button {
                store.isDiagnosticsPresented = true
            } label: {
                Label("Connection Diagnostics & Endpoint Probe", systemImage: "terminal.fill")
            }
        } header: {
            Text("About & Open Source")
        } footer: {
            Text(
                "Independent open-source companion app—not affiliated with, endorsed by, or sponsored by Navman or MiTAC. " +
                    "Product and Wi-Fi names are referenced solely to identify compatible dashcam hardware."
            )
        }
    }
}

private struct SDCapacityBar: View {
    let storage: SDCardStorageInfo

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            HStack(spacing: 2) {
                Rectangle()
                    .fill(RiderColor.accentPrimary)
                    .frame(width: max(0, width * storage.usedFraction))
                Rectangle()
                    .fill(RiderColor.statusWarning)
                    .frame(width: max(0, width * storage.eventsFraction))
                Rectangle()
                    .fill(RiderColor.surfaceStroke)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 10)
        .clipShape(Capsule())
    }
}

/// 2-column theme swatch selector inside the Camera tab's Appearance section.
private struct ThemePickerSection: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme

    private let columns = [
        GridItem(.flexible(), spacing: RiderSpacing.sm),
        GridItem(.flexible(), spacing: RiderSpacing.sm)
    ]

    var body: some View {
        Section {
            LazyVGrid(columns: columns, spacing: RiderSpacing.sm) {
                ForEach(AppTheme.allCases) { theme in
                    themeSwatchCard(for: theme)
                }
            }
            .padding(.vertical, RiderSpacing.xxs)
        } header: {
            Text("Appearance")
        } footer: {
            Text("Updates all tabs and sheets immediately without interrupting active streams or downloads.")
        }
    }

    private func themeSwatchCard(for theme: AppTheme) -> some View {
        let isSelected = store.selectedTheme == theme
        let palette = theme.palette(for: colorScheme == .dark ? .dark : .light)

        return Button {
            store.selectedTheme = theme
        } label: {
            VStack(alignment: .leading, spacing: RiderSpacing.xs) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(palette.bgPrimary.color)
                        .frame(width: 12, height: 12)
                        .overlay(Circle().strokeBorder(palette.surfaceStroke.color, lineWidth: 0.75))

                    Circle()
                        .fill(palette.surfaceCard.color)
                        .frame(width: 12, height: 12)
                        .overlay(Circle().strokeBorder(palette.surfaceStroke.color, lineWidth: 0.75))

                    Circle()
                        .fill(palette.accentPrimary.color)
                        .frame(width: 12, height: 12)

                    if theme == .superbikeCorsa {
                        Circle()
                            .fill(palette.statusError.color)
                            .frame(width: 12, height: 12)
                    }

                    Text("Aa")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(palette.textPrimary.color)

                    Spacer(minLength: 0)

                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(palette.accentPrimary.color)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(theme.displayName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.textPrimary.color)
                        .lineLimit(1)

                    Text(theme.subtitle)
                        .font(.caption2)
                        .foregroundStyle(palette.textSecondary.color)
                        .lineLimit(1)
                }
            }
            .padding(RiderSpacing.sm)
            .frame(maxWidth: .infinity, minHeight: 74, alignment: .leading)
            .background(
                palette.surfaceCard.color,
                in: RoundedRectangle(cornerRadius: RiderRadius.chip, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: RiderRadius.chip, style: .continuous)
                    .strokeBorder(
                        isSelected ? palette.accentPrimary.color : palette.surfaceStroke.color,
                        lineWidth: isSelected ? 2 : 1
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: RiderRadius.chip, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(theme.displayName) theme, \(theme.subtitle)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
