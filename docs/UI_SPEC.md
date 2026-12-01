# `not-mivue-dc-rider` — UI & Visual Design System Specification

**Document Status:** v1.1 (Aligned with `UX_SPEC.md`)  
**Target Platforms:** iOS 26.0+ & iPadOS 26.0+ (iPhone & iPad, Portrait & Landscape)  
**Design Language:** SwiftUI Native + iOS 26 Liquid Glass (`TabView` `.sidebarAdaptable`, `.glassEffect`) paired with High-Contrast Moto-Telemetry HUDs  
**Device Context:** Companion app for the **Navman MiVue Rider DC Pro** dual-channel motorcycle dashcam (Front + Rear cameras over direct Wi-Fi HTTP port `80` / stream)

---

## 1. Design Philosophy & Visual Identity

Motorcycle dashcam software is used in two demanding real-world contexts:
1. **Roadside / Pit-Stop Daylight:** High ambient glare, quick one-handed or gloved interactions, immediate verification of camera aim, recording heartbeat, and rapid incident clip retrieval.
2. **Garage / Night Riding:** Low-light environments where blinding white UI chrome compromises night vision, requiring deep, glare-controlled dark surfaces with crisp, legible telemetry.

### Core Principles
- **Uncompromised Framing (Zero Crop):** Live video feeds and clip previews always scale with `.aspectRatio(streamAspectRatio, contentMode: .fit)` (defaulting to `16:9` until stream metadata resolves) on a pure `#000000` viewport canvas. Dashcam evidence relies on wide-angle edges (lane markings, number plates, mirrors); the UI must never `.fill`-crop the stream.
- **Telemetry Precision:** Durations, timestamps, bitrates, file sizes, IP addresses, and Keep-Alive countdowns use **SF Mono** with `monospacedDigit()` so live values never jitter horizontally.
- **Glanceable Status Separation:** Front camera (`camFront`), Rear camera (`camRear`), Live connection (`statusLive`), Incident/Event (`statusWarning`), and Disconnect/Error (`statusError`) occupy distinct, color-blind-safe hue + shape + text label channels.
- **Roadside & Gloved Ergonomics:** Standard interactive controls meet **≥ 44 × 44 pt** minimum touch targets; primary roadside actions (Connect CTA, `Front | Rear | Dual` switcher, Snapshot, Lock Clip, Download, Play/Pause, Share) are **≥ 52 × 52 pt** with **≥ 12 pt** spacing between adjacent actions.
- **Native System Integration:** Canonical 3-tab `TabView` (`.sidebarAdaptable`), persistent global **Connection Status Pill**, Apple **Files** integration (`Documents/Videos/`, `Documents/Events/`, `Documents/Photos/`), `ShareLink` (AirDrop / system share), and inset-grouped `Form` settings.

---

## 2. Color System & Light/Dark Mode Tokens

All application colors live in `Assets.xcassets/Colors/` as semantic Any/Dark Appearance Color Sets and are exposed via `RiderColor`. Video viewports and video-overlay HUDs intentionally use a forced-dark translucent treatment so white telemetry overlays maintain ≥ 7:1 contrast against both bright daylight sky and dark asphalt.

### 2.1 Semantic Color Palette

| Token Name | Role | Light Mode (Hex) | Dark Mode (Hex) | Verified WCAG Contrast |
| :--- | :--- | :--- | :--- | :--- |
| `bgPrimary` | Root screen canvas | `#F4F6F9` | `#0B0E14` | `textPrimary` on `bgPrimary`: **16.49:1** (L) / **18.46:1** (D) |
| `bgGrouped` | Inset-grouped Camera/Settings `Form` canvas | `#ECEFF4` | `#000000` | Matches native iOS grouped contrast hierarchy |
| `bgViewport` | Video & Dual-Cam canvas (Mode-invariant) | `#000000` | `#000000` | Blends cleanly with OLED bezels |
| `dualDivider` | `2 pt` hairline separator between Dual viewports | `#1C1C1E` | `#1C1C1E` | Crisp physical split between Front and Rear feeds |
| `surfaceCard` | Media cards, connection card, grouped rows | `#FFFFFF` | `#151A24` | `textPrimary` on `surfaceCard`: **17.85:1** (L) / **16.65:1** (D) |
| `surfaceElevated` | Popovers, sheets, queue drawer, active chips | `#FFFFFF` | `#1E2533` | 1pt `surfaceStroke` defines edges in Dark Mode |
| `surfaceStroke` | 1pt hairline borders & dividers | `#D8E0EA` | `#2A3344` | Crisp structural separation without heavy drop shadows |
| `textPrimary` | Primary titles, clip timestamps, values | `#0F172A` | `#F8FAFC` | WCAG AAA against `bgPrimary` and `surfaceCard` |
| `textSecondary` | Metadata subtitles, file sizes, hints | `#475569` | `#94A3B8` | `textSecondary` on `surfaceCard`: **7.58:1** (L) / **6.80:1** (D) |
| `accentPrimary` | Primary CTA, active tab/chip, download ring | `#C2410C` | `#FF6B2C` | `onAccent` on `accentPrimary`: **5.18:1** (L) / **6.80:1** (D) |
| `onAccent` | Foreground text/icon on solid semantic fills & icon tiles | `#FFFFFF` | `#0B0E14` | Guarantees ≥ 4.83:1 (L) and ≥ 6.80:1 (D) on all semantic fills |
| `camFront` | Front camera badge & filter tint | `#0369A1` | `#38BDF8` | `onAccent` on `camFront`: **5.93:1** (L) / **9.02:1** (D) |
| `camRear` | Rear camera badge & filter tint | `#6D28D9` | `#A78BFA` | `onAccent` on `camRear`: **7.10:1** (L) / **7.10:1** (D) |
| `statusLive` | Connected, Keep-Alive active, saved badge | `#15803D` | `#34D399` | `onAccent` on `statusLive`: **5.02:1** (L) / **10.05:1** (D)<br>`#34D399` on `surfaceCard`: **9.06:1** (D) |
| `statusWarning` | Idle Timeout Risk, Event/Lock, buffering | `#B45309` | `#FBBF24` | `onAccent` on `statusWarning`: **5.02:1** (L) / **11.57:1** (D)<br>`#FBBF24` on `surfaceCard`: **10.44:1** (D) |
| `statusError` | Local Network Off, probe error, Format SD / Delete | `#DC2626` | `#F87171` | `onAccent` on `statusError`: **4.83:1** (L) / **6.98:1** (D)<br>`#F87171` on `surfaceCard`: **6.30:1** (D) |
| `hudScrim` | Forced dark translucent HUD backing over video | `#11151C` @ 76% | `#11151C` @ 76% | `hudText` (`#F8FAFC`) on `#11151C`: **17.49:1** |
| `hudStroke` | Translucent HUD inner rim highlight | `#FFFFFF` @ 16% | `#FFFFFF` @ 16% | Separates floating pills from night video |

### 2.2 SwiftUI Design Tokens (`RiderTheme.swift`)

```swift
import SwiftUI

enum RiderColor {
    // Surfaces & Backgrounds
    static let bgPrimary       = Color("BgPrimary")
    static let bgGrouped       = Color("BgGrouped")
    static let bgViewport      = Color.black
    static let dualDivider     = Color(red: 0.110, green: 0.110, blue: 0.118) // #1C1C1E
    static let surfaceCard     = Color("SurfaceCard")
    static let surfaceElevated = Color("SurfaceElevated")
    static let surfaceStroke   = Color("SurfaceStroke")

    // Typography
    static let textPrimary     = Color("TextPrimary")
    static let textSecondary   = Color("TextSecondary")

    // Brand & Camera Channels
    static let accentPrimary   = Color("AccentPrimary")
    static let onAccent        = Color("OnAccent") // #FFFFFF (Light) / #0B0E14 (Dark)
    static let camFront        = Color("CamFront")
    static let camRear         = Color("CamRear")

    // Semantic Status
    static let statusLive      = Color("StatusLive")
    static let statusWarning   = Color("StatusWarning")
    static let statusError     = Color("StatusError")

    // Video HUD (Mode-invariant high-contrast overlay)
    static let hudText         = Color(red: 0.973, green: 0.980, blue: 0.988) // #F8FAFC
    static let hudScrim        = Color(red: 0.067, green: 0.082, blue: 0.110).opacity(0.76) // #11151C @ 76%
    static let hudStroke       = Color.white.opacity(0.16)
    static let hudLiveGreen    = Color(red: 0.204, green: 0.827, blue: 0.600) // #34D399
    static let hudRecRed       = Color(red: 0.973, green: 0.443, blue: 0.443) // #F87171
}

enum RiderRadius {
    static let card: CGFloat = 16
    static let chip: CGFloat = 10
    static let badge: CGFloat = 6
    static let iconTile: CGFloat = 7
}

enum RiderSpacing {
    static let dualGap: CGFloat = 2
    static let xxs: CGFloat = 4
    static let xs: CGFloat  = 8
    static let sm: CGFloat  = 12
    static let md: CGFloat  = 16
    static let lg: CGFloat  = 24
    static let xl: CGFloat  = 32
    static let minTap: CGFloat = 44
    static let roadsideTap: CGFloat = 52
}
```

### 2.3 Video HUD Glass Modifier (`InsettableShape`) & Icon Tile Component
Using `S: InsettableShape` ensures `strokeBorder` compiles cleanly, and composing `hudScrim` beneath iOS 26 `.glassEffect` guarantees legibility over bright skies:

```swift
struct VideoHUDGlassModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let interactive: Bool

    func body(content: Content) -> some View {
        content
            .foregroundStyle(RiderColor.hudText)
            .background(RiderColor.hudScrim, in: shape)
            .glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
            .overlay(shape.strokeBorder(RiderColor.hudStroke, lineWidth: 1))
            .environment(\.colorScheme, .dark)
    }
}

extension View {
    func videoHUDGlass<S: InsettableShape>(in shape: S = Capsule(), interactive: Bool = true) -> some View {
        modifier(VideoHUDGlassModifier(shape: shape, interactive: interactive))
    }
}

/// 28x28pt rounded-square Settings icon tile with guaranteed Dark/Light contrast.
struct SettingIconTile: View {
    let systemName: String
    let tint: Color

    var body: some View {
        Image(systemName: systemName)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(RiderColor.onAccent)
            .frame(width: 28, height: 28)
            .background(tint, in: RoundedRectangle(cornerRadius: RiderRadius.iconTile, style: .continuous))
    }
}
```

---

## 3. Typography & Dynamic Type System

The app pairs **SF Pro** (UI hierarchy & labels) with **SF Mono** (telemetry & machine identifiers). All fonts scale with Dynamic Type via native SwiftUI text styles.

### 3.1 Type Scale & Usage Rules

| Role | SwiftUI Font Token | Design & Traits | Dynamic Type Rule | Example Usage |
| :--- | :--- | :--- | :--- | :--- |
| **Screen Title** | `.largeTitle.bold()` / `.title2.bold()` | `.default` | Full scaling | Navigation titles (`Live View`, `Library`, `Camera`) |
| **Section Header** | `.headline` | `.default`, Semibold | Full scaling | Card titles, Connection status headline |
| **Body & Actions** | `.body` | `.default`, Regular/Medium | Full scaling | Camera/Settings rows, CTA button labels |
| **Metadata Label** | `.subheadline` | `.default`, Regular | Full scaling | Wi-Fi guidance copy, empty-state descriptions |
| **Telemetry Value** | `.subheadline.monospaced().monospacedDigit()` | `.monospaced` | Full scaling (Library/Camera); clamped to `.accessibility2` on Video HUD | `192.168.1.254`, `142.8 MB`, `14 ms` |
| **Clip Timestamp** | `.callout.weight(.semibold).monospaced().monospacedDigit()` | `.monospaced` | Full scaling | `2026-12-01  08:42:15` |
| **HUD / Badge Pill** | `.caption.weight(.bold).monospacedDigit()` | `.default` / `.monospaced` | Clamped `.dynamicTypeSize(...DynamicTypeSize.accessibility2)` inside Live HUD | `FRONT`, `REAR`, `● REC`, `01:00` |
| **Probe Log Line** | `.caption.monospaced()` | `.monospaced` | Full scaling with horizontal scroll or line wrap | `[08:42:11.204] GET /cgi-bin/... -> 200 (18ms)` |

### 3.2 SwiftUI Typography Helpers

```swift
enum RiderFont {
    static let clipTimestamp = Font.callout.weight(.semibold).monospaced().monospacedDigit()
    static let telemetry     = Font.subheadline.monospaced().monospacedDigit()
    static let telemetrySM   = Font.caption.weight(.medium).monospaced().monospacedDigit()
    static let badge         = Font.caption2.weight(.bold)
    static let hudPill       = Font.caption.weight(.semibold).monospaced().monospacedDigit()
    static let probeLog      = Font.caption.monospaced()
}
```

> [!TIP]
> **Dynamic Type Layout Adaptation:** In `LibraryView` and `CameraView`, wrap dense metadata pairs (e.g., Timestamp + File Size) in `ViewThatFits(in: .horizontal)` so at `AX1–AX5` sizes the layout shifts cleanly from `HStack` to `VStack(alignment: .leading)` without truncating file dates or sizes.

---

## 4. Iconography & SF Symbols Mapping

All icons use SF Symbols 6+ with explicit rendering modes. Camera and status indicators pair **symbol + color + short text label** so status never relies on color alone.

| Control / Concept | SF Symbol Name | Rendering Mode | Semantic Tint |
| :--- | :--- | :--- | :--- |
| **Tab 1: Live View** | `video.fill` | `.hierarchical` | `accentPrimary` when active |
| **Tab 2: Library** | `film.stack.fill` | `.hierarchical` | `accentPrimary` when active |
| **Tab 3: Camera** | `gearshape.fill` | `.hierarchical` | `accentPrimary` when active |
| **Channel: Front** | `arrow.up.circle.fill` | `.monochrome` | `camFront` |
| **Channel: Rear** | `arrow.down.circle.fill` | `.monochrome` | `camRear` |
| **Dual Mode (Side-by-Side / Landscape)** | `rectangle.split.2x1.fill` | `.monochrome` | `hudText` / `accentPrimary` |
| **Dual Mode (Top-and-Bottom / Portrait)** | `rectangle.split.1x2.fill` | `.monochrome` | `hudText` / `accentPrimary` |
| **Live Recording Status (`● REC`)** | `record.circle.fill` | `.palette` | `hudRecRed` |
| **Snapshot** | `camera.shutter.button.fill` | `.monochrome` | `hudText` |
| **Lock / Event Clip** | `lock.fill` | `.monochrome` | `statusWarning` |
| **Fullscreen Enter / Exit** | `arrow.up.left.and.arrow.down.right` / `arrow.down.right.and.arrow.up.left` | `.monochrome` | `hudText` |
| **Hide HUD** | `eye.slash.fill` | `.monochrome` | `hudText` |
| **Keep-Alive Heartbeat** | `waveform.path.ecg` | `.monochrome` | `statusLive` / `statusWarning` |
| **Wi-Fi Connected** | `wifi` | `.monochrome` | `statusLive` |
| **Wi-Fi Disconnected / Error** | `wifi.exclamationmark` | `.palette` | `statusError` |
| **Open App Settings / Wi-Fi Guidance** | `arrow.up.forward.app.fill` | `.monochrome` | `onAccent` |
| **Download Clip** | `arrow.down.circle.fill` | `.monochrome` | `accentPrimary` |
| **Cancel Active Download** | `stop.fill` (inside circular ring) | `.monochrome` | `textPrimary` |
| **Saved in Files Badge** | `folder.fill.badge.checkmark` | `.palette` | `statusLive` |
| **Open in Files** | `folder.fill` | `.monochrome` | `textPrimary` |
| **Share / AirDrop** | `square.and.arrow.up` | `.monochrome` | `onAccent` on `accentPrimary` |
| **Grid / List View Toggle** | `square.grid.2x2` / `list.bullet` | `.monochrome` | `textPrimary` |
| **Multi-Select** | `checkmark.circle` | `.monochrome` | `accentPrimary` |
| **Endpoint Probe / Log** | `terminal.fill` | `.monochrome` | `onAccent` |
| **Format SD / Delete** | `trash.fill` | `.monochrome` | `statusError` |

---

## 5. Canonical 3-Tab Shell & Global Connection Status Pill

### 5.1 Canonical 3-Tab Architecture
Matching `UX_SPEC.md`, the root shell uses SwiftUI's `TabView` with `Tab` and `.tabViewStyle(.sidebarAdaptable)`:
1. **`Live View`** (`video.fill`) — Aim check, Front/Rear/Dual monitoring, Snapshot, Lock Clip, Fullscreen immersion.
2. **`Library`** (`film.stack.fill`) — `"On Camera"` vs `"Saved in Files"` browser, Download Queue drawer, playback, multi-select, and one-tap AirDrop/Share.
3. **`Camera`** (`gearshape.fill`) — Connection & Keep-Alive management, Endpoint Probe sheet/drawer, Camera Settings (SD Card capacity, Format SD, Sync Clock, Wi-Fi SSID/Password, Recording/Quality/Audio/System), and App Settings (`Live View & HUD`, `Keep-Alive Interval`, `Storage & Files`, `About & Open Source`).

### 5.2 Global Connection Status Pill
Persistent in the navigation bar / top safe-area header across all 3 tabs (hidden only when Live View Fullscreen immersion hides HUD chrome):

| State | Indicator | Label | Tap Action |
| :--- | :--- | :--- | :--- |
| **Connected (Healthy)** | Green dot (`statusLive`) + subtle pulse | `MiVue Connected` (or `MiVue_{UID}` truncated) + heartbeat icon | Opens **Connection & Keep-Alive** popover/sheet |
| **Connecting / Probing** | Amber `ProgressView()` | `Connecting…` | Opens Connection sheet with live handshake steps |
| **Keep-Alive Warning** | Amber exclamation (`statusWarning`) | `Idle Timeout Risk` (heartbeat stalled) | Triggers immediate retry + Diagnostics shortcut |
| **Disconnected** | Secondary dot (`textSecondary`) | `Not Connected` | Opens Guided Connect Sheet (`Settings → Wi-Fi → MiVue_{UID}`) |
| **Permission Blocked** | Error icon (`statusError`) | `Local Network Off` | Opens 1-tap recovery sheet pointing to **Open App Settings** |

### 5.3 Corrected `RootShellView` (No iPhone Portrait Tab-Bar Hiding Bug)
The tab bar remains visible in iPhone Portrait by default and hides **only** when Fullscreen immersion (`isLiveFullscreen`) is active, or in iPhone Landscape Live View when the HUD is hidden (`verticalSizeClass == .compact && isLiveHUDHidden`):

```swift
enum AppTab: Hashable {
    case liveView, library, camera
}

struct RootShellView: View {
    @State private var selectedTab: AppTab = .liveView
    @State private var isLiveFullscreen = false
    @State private var isLiveHUDHidden = false
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var shouldHideTabBar: Bool {
        guard selectedTab == .liveView else { return false }
        if isLiveFullscreen { return true }
        return verticalSizeClass == .compact && isLiveHUDHidden
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("Live View", systemImage: "video.fill", value: .liveView) {
                LiveView(
                    isFullscreen: $isLiveFullscreen,
                    isHUDHidden: $isLiveHUDHidden
                )
                .toolbarVisibility(shouldHideTabBar ? .hidden : .visible, for: .tabBar)
            }

            Tab("Library", systemImage: "film.stack.fill", value: .library) {
                LibraryView()
            }

            Tab("Camera", systemImage: "gearshape.fill", value: .camera) {
                CameraView()
            }
            .badge(cameraTabBadge) // e.g. "!" when Local Network Off or Idle Timeout Risk
        }
        .tabViewStyle(.sidebarAdaptable)
        .tint(RiderColor.accentPrimary)
    }
}
```

### 5.4 Orientation & Size Class Matrix

| Screen | iPhone Portrait (`Compact W × Regular H`) | iPhone Landscape (`Compact/Regular W × Compact H`) | iPad Portrait & Landscape (`Regular W × Regular H`) |
| :--- | :--- | :--- | :--- |
| **Shell** | Bottom Tab Bar (visible unless Fullscreen active) | Bottom Tab Bar hidden in Live View when HUD hidden; visible in Library/Camera | Adaptable collapsible Left Sidebar |
| **Live View (Single)** | Full-width `aspectRatio(streamAspectRatio, contentMode: .fit)` centered on `#000000` | Full-bleed edge-to-edge `.fit` + safe-area inset HUD | Maximized `.fit` canvas inside detail pane |
| **Live View (Dual)** | **Top-and-Bottom** `VStack` (`width <= height`), `2 pt` `#1C1C1E` divider | **Side-by-Side** `HStack` (`width > height`), `2 pt` `#1C1C1E` divider | Geometry-driven (`width > height` → Side-by-Side, Portrait → Top-and-Bottom) |
| **Library** | 2-column thumbnail grid (or list toggle) + docked Download Queue bar | 3–4 column grid + docked Download Queue bar | `NavigationSplitView` / 3–5 column `LazyVGrid` + inspector + Download Queue bar |
| **Camera** | Inset-grouped `Form` (Connection Card + Camera Settings + App Settings); Probe in `.sheet` | Readable inset-grouped `Form` + Probe `.sheet` | Centered `maxWidth: 720` inset-grouped `Form` + Probe drawer/sheet |

---

## 6. Screen-by-Screen & Orientation Specifications

### 6.1 Live View (`LiveView`)

Live View sits on a pure `#000000` (`RiderColor.bgViewport`) canvas. Single tap anywhere on the video stage toggles `isHUDHidden`; tapping the dedicated **Fullscreen** button (`arrow.up.left.and.arrow.down.right`) toggles `isFullscreen` (which also hides the tab bar in Portrait for unobstructed aiming).

#### Layout Geometries

```text
+----------------------------------+     +--------------------------------------------------+
| [● MiVue Connected]     [● REC]  |     | [● MiVue Connected]   [Front|Rear|Dual]  [● REC]|
|                                  |     |                                                  |
|   (Black Letterbox Space)        |     |           FULL-BLEED ASPECT-FIT                  |
| +------------------------------+ |     |        SINGLE CAMERA STREAM (NO CROP)            |
| | [FRONT]                      | |     |                                                  |
| |   NATURAL ASPECT RATIO       | |     |                                                  |
| |   (16:9 Fallback, .fit)      | |     |                                                  |
| +------------------------------+ |     |                                                  |
|   (Black Letterbox Space)        |     |                                                  |
|                                  |     |                                                  |
|     ( Front | Rear | Dual )      |     |                                                  |
|   [📷 52pt]  [🔒 52pt]  [⤢ 52pt]  |     |   [📷 52pt]         [🔒 52pt]        [⤢ 52pt]  |
+----------------------------------+     +--------------------------------------------------+
   iPhone Portrait — Single Cam                iPhone / iPad Landscape — Single Cam
```

```text
+----------------------------------+     +--------------------------------------------------+
| [● MiVue Connected]  [F | R | D] |     | [● MiVue Connected]   [Front|Rear|Dual]  [● REC]|
+----------------------------------+     +------------------------+-------------------------+
| [FRONT]                  1080p60 |     | [FRONT]        1080p60 | [REAR]          1080p60 |
|     NATURAL ASPECT (.fit)        |     |                        |                         |
|                                  |     |  NATURAL ASPECT (.fit) |  NATURAL ASPECT (.fit)  |
+----------- 2pt #1C1C1E ----------+     |                        |                         |
| [REAR]                   1080p60 |     +------------------------+-------------------------+
|     NATURAL ASPECT (.fit)        |                      ^ 2pt #1C1C1E ^
|                                  |
+----------------------------------+
|   [📷 52pt]  [🔒 52pt]  [⤢ 52pt]  |     |   [📷 52pt]         [🔒 52pt]        [⤢ 52pt]  |
+----------------------------------+     +--------------------------------------------------+
   Dual Portrait (width <= height)             Dual Landscape (width > height)
```

#### Floating Translucent HUD Controls
All HUD controls use `.videoHUDGlass(...)`, sit within `safeAreaInsets` + `12 pt` margin, and maintain **52 × 52 pt** tap targets for primary roadside controls with **12 pt** spacing:
1. **Top-Left — Global Connection Status Pill:** Shows live state (`MiVue Connected`, `Idle Timeout Risk`, etc.) and opens Connection & Keep-Alive sheet on tap.
2. **Top-Right — `● REC` Live Status Indicator (`record.circle.fill`):** Shows `● REC` when camera reports active recording; degrades honestly to `Live Preview` if the firmware/endpoint does not report recording state.
3. **Channel Switcher (`Front | Rear | Dual`):**
   - Uses `arrow.up.circle.fill` (`camFront`), `arrow.down.circle.fill` (`camRear`), and orientation-accurate Dual icon (`rectangle.split.2x1.fill` when `width > height`, `rectangle.split.1x2.fill` when `width <= height`).
   - Minimum `52 pt` height capsule.
4. **Bottom Action Bar (`HStack(spacing: 12)` — each button `52 × 52 pt`):**
   - **Snapshot (`camera.shutter.button.fill`):** Triggers frame capture (capability-gated; disabled with explanatory tap message if endpoint unconfirmed).
   - **Lock / Event (`lock.fill`):** Triggers emergency clip lock on camera (capability-gated).
   - **Fullscreen Immersion (`arrow.up.left.and.arrow.down.right` / `arrow.down.right.and.arrow.up.left`):** Toggles fullscreen chrome-free viewing even in Portrait.
   - **Hide HUD (`eye.slash.fill`):** Optional quick-hide button (redundant with single-tap video surface).
5. **Feed Corner Badges:** `FRONT` (`camFront`) / `REAR` (`camRear`) pill in top-left of each pane, visible when HUD is shown.

#### Geometry-Driven Dual Layout (iPhone & iPad Safe)
Never rely on `verticalSizeClass == .compact` for Dual split orientation (on iPad, `verticalSizeClass` is always `.regular`). Drive Dual orientation directly from `GeometryReader` bounds:

```swift
struct LiveView: View {
    @Binding var isFullscreen: Bool
    @Binding var isHUDHidden: Bool

    @State private var cameraMode: CameraMode = .dual
    @State private var frontAspectRatio: CGFloat? = nil
    @State private var rearAspectRatio: CGFloat? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let isWideLayout = geo.size.width > geo.size.height

            ZStack {
                RiderColor.bgViewport.ignoresSafeArea()

                viewportStage(isWideLayout: isWideLayout)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                            isHUDHidden.toggle()
                        }
                    }

                if !isHUDHidden {
                    hudOverlay(isWideLayout: isWideLayout)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98)))
                }
            }
        }
        .statusBarHidden(isFullscreen || isHUDHidden)
    }

    @ViewBuilder
    private func viewportStage(isWideLayout: Bool) -> some View {
        switch cameraMode {
        case .front:
            StreamViewportPane(channel: .front, showBadge: !isHUDHidden)
                .aspectRatio(frontAspectRatio ?? (16.0 / 9.0), contentMode: .fit)

        case .rear:
            StreamViewportPane(channel: .rear, showBadge: !isHUDHidden)
                .aspectRatio(rearAspectRatio ?? (16.0 / 9.0), contentMode: .fit)

        case .dual:
            if isWideLayout {
                HStack(spacing: 0) {
                    StreamViewportPane(channel: .front, showBadge: !isHUDHidden)
                        .aspectRatio(frontAspectRatio ?? (16.0 / 9.0), contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    RiderColor.dualDivider
                        .frame(width: RiderSpacing.dualGap)
                        .ignoresSafeArea(.container, edges: .vertical)

                    StreamViewportPane(channel: .rear, showBadge: !isHUDHidden)
                        .aspectRatio(rearAspectRatio ?? (16.0 / 9.0), contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                VStack(spacing: 0) {
                    StreamViewportPane(channel: .front, showBadge: !isHUDHidden)
                        .aspectRatio(frontAspectRatio ?? (16.0 / 9.0), contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    RiderColor.dualDivider
                        .frame(height: RiderSpacing.dualGap)
                        .ignoresSafeArea(.container, edges: .horizontal)

                    StreamViewportPane(channel: .rear, showBadge: !isHUDHidden)
                        .aspectRatio(rearAspectRatio ?? (16.0 / 9.0), contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }
}
```

#### Disconnected / Buffering Overlay State
When unreachable, displays a clean inline card over `#000000`:
- Icon: `wifi.exclamationmark` (`44pt`, `statusError`)
- Title: `"Not Connected to MiVue"`
- Subtitle: `"Join MiVue_{UID} in Settings → Wi-Fi, or view previously downloaded clips in Saved in Files."`
- Primary CTA (`52 pt` height): **"Connect to Camera"** (opens Guided Connect Sheet)
- Secondary CTA (`44 pt` height): **"View Saved in Files"** (switches to `Library` → `Saved in Files`)

---

### 6.2 Library (`LibraryView`)

Provides deterministic, crash-free access to camera SD footage and local Files-backed downloads.

#### Screen Hierarchy & Controls
1. **Top Navigation Bar:**
   - Leading/Title: `"Library"` + global **Connection Status Pill**
   - Trailing Actions (`≥ 44 × 44 pt`):
     - **Grid / List View Toggle** (`square.grid.2x2` / `list.bullet`) — allows iPhone riders to switch between a 2-column thumbnail grid and a dense scan-friendly list.
     - **Multi-Select Toggle** (`"Select"` / `checkmark.circle`) — activates batch selection mode.
     - **Sort Menu** (`arrow.up.arrow.down`) — `Newest First` (default) / `Oldest First`.
2. **Scope Segmented Picker:**
   - **`On Camera`** (SD card listing over Wi-Fi)
   - **`Saved in Files`** (Always available offline; reads `Documents/Videos/`, `Documents/Events/`, `Documents/Photos/` exposed via `UIFileSharingEnabled` & `LSSupportsOpeningDocumentsInPlace`)
3. **Filter Chip Bar (Horizontal `ScrollView`):**
   - `All` | `Loops` | `Events` (`lock.fill` + `statusWarning`) | `Photos` (`camera.fill`) | `Front` (`camFront`) | `Rear` (`camRear`)
   - Visual chip height `36 pt` wrapped in `44 pt` minimum hit area.
4. **Adaptive Collection:**
   - **iPhone (Compact):** User-toggleable **2-column Thumbnail Grid** (default) or **Compact List Row**.
   - **iPad (Regular):** Responsive **3–5 column `LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 320), spacing: 16)])`** or `NavigationSplitView` source/filter sidebar + grid + QuickLook/AVPlayer detail sheet.
5. **Persistent Download Queue Drawer & Multi-Select Batch Bar:**
   - **Download Queue Bar (Docked above Tab Bar when 1+ transfers are active/queued/failed):**
     - Summary text: `"Downloading 2 of 4 • 64% (14.2 MB/s)"` in `RiderFont.telemetrySM` + linear progress bar.
     - Tapping expands the **Download Queue Sheet** (reorder/cancel individual items, Pause All, Retry Failed, Clear Completed).
     - Mid-download Wi-Fi drop banner: `"Paused — Waiting for Camera Wi-Fi"` (never leaves corrupt `.mp4` files in `Documents/`).
   - **Multi-Select Batch Bar (Replaces bottom dock during selection):**
     - `Download Selected` (`On Camera`), `Share Selected` (`ShareLink` / AirDrop), `Delete from Files` (`.destructive` confirmation on `Saved in Files`).

#### Media Card / Row Component (`MediaItemCard.swift`)
Uses canonical `clip.localFileURL` across rows, grid cards, and `ShareLink`:

```swift
struct MediaRowCard: View {
    let item: DashcamMediaItem
    let downloadState: MediaDownloadState
    let onDownload: () -> Void
    let onCancelDownload: () -> Void
    let onOpenInFiles: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: RiderSpacing.sm) {
            MediaThumbnailView(item: item)
                .frame(width: 128, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: RiderRadius.chip, style: .continuous))

            VStack(alignment: .leading, spacing: RiderSpacing.xxs) {
                HStack(spacing: RiderSpacing.xxs) {
                    CameraChannelBadge(channel: item.channel) // "FRONT" or "REAR"
                    if item.isEventLocked {
                        EventLockedBadge() // lock.fill + "EVENT"
                    }
                    Spacer(minLength: 0)
                }

                Text(item.formattedTimestamp)
                    .font(RiderFont.clipTimestamp)
                    .foregroundStyle(RiderColor.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Text("\(item.formattedSize) • \(item.resolutionLabel)")
                    .font(RiderFont.telemetrySM)
                    .foregroundStyle(RiderColor.textSecondary)

                HStack(spacing: RiderSpacing.sm) {
                    if let localFileURL = item.localFileURL {
                        Button(action: onOpenInFiles) {
                            Label("Saved", systemImage: "folder.fill.badge.checkmark")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(RiderColor.statusLive)
                                .frame(minHeight: RiderSpacing.minTap)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Saved in Files, open folder")

                        Spacer()

                        ShareLink(item: localFileURL) {
                            Label("Share", systemImage: "square.and.arrow.up")
                                .labelStyle(.iconOnly)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(RiderColor.onAccent)
                                .frame(width: RiderSpacing.roadsideTap, height: RiderSpacing.roadsideTap)
                                .background(RiderColor.accentPrimary, in: Circle())
                        }
                        .accessibilityLabel("Share or AirDrop item")
                    } else {
                        Spacer()
                        downloadActionControl
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(RiderSpacing.sm)
        .background(RiderColor.surfaceCard, in: RoundedRectangle(cornerRadius: RiderRadius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: RiderRadius.card, style: .continuous)
                .strokeBorder(RiderColor.surfaceStroke, lineWidth: 1)
        )
    }

    @ViewBuilder
    private var downloadActionControl: some View {
        switch downloadState {
        case .idle, .failed:
            Button(action: onDownload) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.title)
                    .foregroundStyle(RiderColor.accentPrimary)
                    .frame(width: RiderSpacing.roadsideTap, height: RiderSpacing.roadsideTap)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Download to Files")

        case .downloading(let progress):
            Button(action: onCancelDownload) {
                ZStack {
                    Circle().stroke(RiderColor.surfaceStroke, lineWidth: 3)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(RiderColor.accentPrimary, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: "stop.fill")
                        .font(.caption2.bold())
                        .foregroundStyle(RiderColor.textPrimary)
                }
                .frame(width: 32, height: 32)
                .frame(width: RiderSpacing.roadsideTap, height: RiderSpacing.roadsideTap)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cancel download, \(Int(progress * 100)) percent")
        }
    }
}
```

---

### 6.3 Camera Tab (`CameraView`: Connection, Diagnostics, Camera & App Settings)

All connection management, endpoint diagnostics, hardware settings, and app preferences live cleanly under the **Camera** tab in a native `.formStyle(.grouped)` inset-grouped `Form` (centered at `maxWidth: 720` on iPad).

#### Section 1: Connection & Keep-Alive Card
- **Status Banner:** Shows one of the 5 canonical states (`MiVue Connected`, `Connecting…`, `Idle Timeout Risk`, `Not Connected`, `Local Network Off`) with semantic icon & tint.
- **3-Minute Idle Timeout Guard:**
  - Displays `Keep-Alive: Active (15s interval • Last OK 2s ago)` in `SF Mono` + `Camera Wi-Fi Auto-Off Guard: Enabled`.
- **`Local Network Off` Recovery State:**
  - Dedicated high-contrast recovery card: *"Local Network Access is Off"* → primary `52 pt` button **"Open App Settings"** (`UIApplication.openSettingsURLString`) instructing the user to enable **Local Network**.
- **Guided Wi-Fi Join Card (When Disconnected):**
  - Clear step-by-step card: **`Settings → Wi-Fi → MiVue_{UID}`** with the **"Use Without Internet / Keep Trying Wi-Fi"** callout and **"Open App Settings"** / Wi-Fi guidance action (never mislabeling `UIApplication.openSettingsURLString` as "Open Wi-Fi Settings").
- **Endpoint Probe Trigger:** Opens the **Endpoint Probe** `.sheet` (iPhone) or inline side drawer (iPad).

#### Section 2: Endpoint Probe Sheet / Drawer
- **Network Summary:** Local Network permission, active Wi-Fi interface (`en0`), detected Gateway IP (plus optional manual IP override), **Plain HTTP Port `80` Reachable (`Yes (14 ms)` / `Timed Out`)**, Keep-Alive interval & last RTT.
- **Safe Non-Destructive Probe Runner (`GET` / read-only only):**
  - Displays each probed path with status pill (`200 OK` green, `404` / `Document Not found` amber, `Timeout` red) and latency in `ms`.
  - Expandable disclosure group shows sanitized headers & truncated response snippet.
- **Privacy-Sanitized Report Export:** **"Copy Sanitized Report"** & **"Share Diagnostic Log"** (`ShareLink`) with inline privacy notice (`MiVue_[REDACTED]`, serials/GPS/passwords/filenames stripped).

#### Section 3: SD Card & Camera Settings *(Capability-Aware & Synced)*
- **Storage & SD Card:**
  - **SD Card Capacity Bar:** Segmented horizontal bar (`Used` in `accentPrimary`, `Events` in `statusWarning`, `Free` in `surfaceStroke`) + exact `SF Mono` readout (`42.6 GB / 128 GB`).
  - **Format SD Card:** Red destructive row → **2-step `.confirmationDialog`** (`"Format microSD Card?"` → clarifies SD card erasure does not affect clips saved in Apple Files → `Format Card` `.destructive` / `Cancel`).
- **Recording:** Loop Clip Duration (`1 / 3 / 5 min`), G-Sensor Sensitivity (`Off / Low / Medium / High`), Auto-Record / Parking Mode.
- **Video Quality:** Resolution & FPS (`1080p60` / `1080p30` / Dual modes), WDR/HDR, Exposure (EV), Video Stamp (Date/Time/Speed).
- **Audio & Alerts:** Microphone Recording (`Toggle`), Camera Beep / Prompt Volume.
- **Wi-Fi & System:**
  - **Sync Clock to iPhone** (1-tap action with inline confirmation `"Synced to 08:42"`).
  - **Wi-Fi SSID / Password** (displays warning that changing credentials requires reconnecting).
  - **Firmware Version & Model Info** (copyable `SF Mono` read-only rows).
- **Unsupported / Recording-Locked Guardrail:** Unconfirmed endpoints render disabled with a clear `"Not reported by camera"` / `"Read-only"` caption; changes blocked during active recording show `"Pause recording on camera to change"`.

#### Section 4: App Settings
- **Live View & HUD:** Default Camera Mode (`Dual`, `Front`, `Rear`), Auto-Hide HUD in Immersion (`Off / 3s / 5s / 10s`), Keep Screen Awake in Live View (`Toggle`).
- **Keep-Alive Interval:** `Picker` — **`15s` (Default)**, options `10s`, `15s`, `30s` (with explanation of 3-minute camera auto-off guard).
- **Storage & Files:** Local Storage Used (`SF Mono`), **Open App Folder in Files**, Clear Thumbnail Cache, **Delete All Saved Clips** (`.destructive` + `.confirmationDialog`).
- **About & Open Source:** App Version/Build (`SF Mono`), MIT License & Repository link, Reset App Preferences (`.destructive` + `.confirmationDialog`).

---

## 7. Micro-Interactions, Haptics & Motion

| Interaction | Animation / Transition | Haptic (`.sensoryFeedback`) | Reduce Motion Fallback |
| :--- | :--- | :--- | :--- |
| **Switch Front / Rear / Dual** | `.snappy(duration: 0.24)` pill slide (`matchedGeometryEffect`) | `.selection` | Instant swap, no slide |
| **Hide / Show Live HUD** | `.easeInOut(duration: 0.22)` opacity | None | Instant opacity toggle |
| **Keep-Alive Heartbeat** | Smooth `1.8s` repeating opacity/scale halo on green dot | None | Static solid green dot |
| **Snapshot / Lock Clip** | Brief `0.12s` white border highlight + toast | `.impact(weight: .medium)` | Static toast without flash |
| **Connection Established** | Status pill transitions to `statusLive` | `.success` | Immediate state swap |
| **Download Complete** | Circular ring morphs into `statusLive` checkmark | `.success` | Immediate badge transition |
| **Disconnect / Error** | Non-blocking banner slides in | `.error` | Immediate banner appearance |

---

## 8. Accessibility & Roadside Ergonomics

1. **WCAG Contrast Compliance:**
   - Every text and UI icon pair meets or exceeds **4.83:1** in Light Mode and **6.30:1** in Dark Mode (`SettingIconTile` uses `RiderColor.onAccent` so Dark Mode symbols on bright fills achieve **6.80:1–11.57:1**).
   - Video HUD labels sit over `#11151C` @ 76% (`hudScrim`) yielding **>17:1** contrast over daylight video.
2. **Tap Target Minimums & Spacing:**
   - Standard interactive elements: **≥ 44 × 44 pt** (`RiderSpacing.minTap`).
   - Primary roadside controls (Connect CTA, `Front | Rear | Dual` switcher, Snapshot, Lock Clip, Fullscreen, Download, Share/AirDrop): **≥ 52 × 52 pt** (`RiderSpacing.roadsideTap`) with **≥ 12 pt** (`RiderSpacing.sm`) spacing between adjacent actions.
3. **VoiceOver Hierarchy:**
   - **Live View:** Viewports announce lens & state (`"Front camera live feed, playing"`) before HUD controls; Keep-Alive pill announces `"MiVue Connected, Keep-Alive active"` without spamming `.updatesFrequently` every second.
   - **Library Cards:** Thumbnail + metadata group via `.accessibilityElement(children: .combine)`, followed by explicit action targets for `"Download to Files"`, `"Saved in Files, open folder"`, and `"Share or AirDrop item"`.
   - **Active Downloads:** Progress ring adds `.accessibilityAddTraits(.updatesFrequently)` (`"Downloading, 64 percent, double tap to cancel"`).
4. **Color-Blindness Independence:**
   - `FRONT` / `REAR` always pair directional symbols (`arrow.up.circle.fill` / `arrow.down.circle.fill`) + text labels + distinct hue.
   - `EVENT` always pairs `lock.fill` + amber/warning tint.

---

## 9. Privacy & Preview Hygiene

- **Zero Real User Data:** Never commit real dashcam footage, real GPS coordinates, license plates, personal `MiVue_{UID}` SSIDs, or real user screenshots to `Assets.xcassets`, documentation, or `#Preview` providers.
- **Synthetic Previews:** SwiftUI `#Preview` fixtures use synthetic timestamps (`2026-12-01 08:42:15`), redacted SSIDs (`MiVue_Demo`), and procedural geometric/SF Symbol video placeholders in both `.light` and `.dark` color schemes.
