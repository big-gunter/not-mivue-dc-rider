# UX Specification: `not-mivue-dc-rider`

**Document Status:** Draft v1.0  
**Target Platform:** Universal iPhone & iPad — iOS & iPadOS 26.0+ (earliest compatibility: previous major release)  
**Target Hardware:** Navman MiVue Rider DC Pro (dual-channel Front + Rear motorcycle/rider dashcam over direct Wi-Fi HTTP)  
**Design Baseline:** Apple Human Interface Guidelines (iOS & iPadOS 26+)

---

## 1. Product Vision & Core UX Principles

The official companion app suffers from fragile Wi-Fi handling, crashes during media download or playback, and trapped/inaccessible storage. `not-mivue-dc-rider` exists to give riders and drivers a **calm, roadside-reliable, crash-proof** way to check camera aim, verify recording health, rescue incident footage, and manage camera settings.

### Guiding Principles

1. **Zero-Crop Truthfulness:** Dashcam footage is evidentiary. Road edges, number plates, timestamps, and blind spots must never be cropped to "fill" a screen. Single and dual feeds always scale with `aspectFit` inside their allotted viewport.
2. **Files-First Ownership:** Downloaded clips and photos belong to the user, streamed safely to disk in the app's `Documents/` directory and immediately visible in the Apple **Files** app (`UIFileSharingEnabled`, `LSSupportsOpeningDocumentsInPlace`). Never buffer large video files in memory.
3. **Resilient to Wi-Fi Imperfection:** Direct camera Wi-Fi (`MiVue_{UID}`) has no internet access, competes with cellular data, and powers off after **3 minutes of inactivity** without a keep-alive heartbeat. Every screen surfaces connection state clearly, maintains keep-alive automatically while active, and recovers cleanly if the link drops mid-action.
4. **Honest Capability Discovery:** Camera HTTP endpoints and firmware behaviors may vary or remain partially unconfirmed during development. Unsupported or unconfirmed features are explicitly shown as unavailable or read-only—never faked, never crashing.
5. **Roadside & Gloved Ergonomics:** Riders frequently check Live View or pull an incident clip right after pulling over, often in bright sunlight or wearing gloves. Primary targets are large (≥ 44×44 pt minimum; ≥ 52 pt for primary Live View & download actions), high-contrast, and usable without precision gestures.

---

## 2. Information Architecture & Adaptive Navigation

### 2.1 Top-Level Navigation Model (HIG-Aligned)

The app uses a compact, flat top-level architecture with **3 primary destinations** plus a global persistent **Connection Status Pill** and an on-demand **Connection Diagnostics** sheet.

| Destination | SF Symbol | Purpose | iPhone Presentation | iPad Presentation (iPadOS 26+) |
| :--- | :--- | :--- | :--- | :--- |
| **Live View** | `video.fill` | Aim check, Front/Rear/Dual monitoring, quick snapshot/lock (if supported) | Bottom `TabView` tab 1 | Top floating tab bar / collapsible sidebar (`NavigationSplitView` or HIG tab bar) |
| **Library** | `film.stack.fill` | Browse `On Camera` media, manage persistent Download Queue drawer, view/share `Saved in Files` | Bottom `TabView` tab 2 | Tab 2; regular-width split layout (scope/filter list + adaptive grid) or grid + inspector sheet |
| **Camera** | `gearshape.fill` | Connection & Keep-Alive card (`Connection Diagnostics & Endpoint Probe`, Local Network/Wi-Fi guidance), Camera Settings, Storage/SD management, and App Settings | Bottom `TabView` tab 3 | Tab 3; inset grouped list centered at readable max width (~680 pt) |

> [!NOTE]
> **First-Run vs. Active App Launch:**
> - **Never trap users behind an unskippable onboarding wall.** Users who already downloaded clips can always open **Library → Saved in Files** even when disconnected from the camera.
> - When launched without an active camera connection, **Live View** and **Library (`On Camera`)** show a clean, inline **Connect to Camera** card alongside a quick button to jump straight to **Saved in Files**.

### 2.2 Global Connection Status Pill

Visible in the navigation bar / top safe-area header across all tabs (except hidden during full-screen HUD-off Live View):

| State | Visual Indicator | Label | Tap Action |
| :--- | :--- | :--- | :--- |
| **Connected (Healthy)** | Green dot (`systemGreen`) + subtle pulse | `MiVue Connected` (or `MiVue_{UID}` truncated) + keep-alive active icon | Opens Connection & Keep-Alive quick popover/sheet |
| **Connecting / Probing** | Amber spinner / `ProgressView` | `Connecting…` | Opens Connection sheet with live step progress |
| **Keep-Alive Warning** | Amber exclamation badge | `Idle Timeout Risk` (triggered when keep-alive ACKs fail or `> 120s` since last ACK, before the `180s` / 3-min auto-off) | Triggers immediate retry + opens Connection & Diagnostics sheet |
| **Disconnected** | Gray/Secondary dot | `Not Connected` | Opens Guided Connect Sheet |
| **Permission Blocked** | Red/Orange warning icon | `Local Network Off` | Opens 1-tap fix sheet pointing to iOS Settings |

### 2.3 Canonical UI Symbols, Labels & Layout Constants

| Token / Element | Canonical Value | Usage |
| :--- | :--- | :--- |
| **Tab Icons** | `video.fill` (Live View), `film.stack.fill` (Library), `gearshape.fill` (Camera) | Top-level 3-tab shell |
| **Channel Badges** | `FRONT`, `REAR` | Uppercase pill badges on Live View stream panes and media thumbnails |
| **Locked Event Icon** | `lock.fill` | Indicates emergency/protected event clips |
| **Download Action Icon** | `arrow.down.circle.fill` | Primary download button on `On Camera` media items |
| **Fullscreen Toggle Icon** | `arrow.up.left.and.arrow.down.right` | Live View immersion expand/collapse button |
| **Dual Stream Divider** | `2 pt` hairline (`#1C1C1E`) | Separator between Front and Rear panes in Dual mode |
| **Primary Roadside Controls** | `52×52 pt` minimum, `12 pt` spacing | Connect, Front/Rear/Dual switcher, Snapshot, Event Lock, Download, Play/Pause, Share |
| **Standard Interactive Controls** | `44×44 pt` minimum | All secondary buttons, toolbar controls, and inline actions |

---

## 3. Target Devices, Orientation & Compatibility

- **Supported OS:** iOS 26.0+ and iPadOS 26.0+ primary experience; earliest supported target is the previous major release.
- **iPhone (Compact Width):**
  - Portrait & Landscape supported across all screens (especially **Live View** and **Media Player**).
  - Respects Dynamic Island / notch and Home Indicator safe areas; HUD controls sit clear of hardware cutouts.
- **iPad (Regular Width, Split View, Stage Manager):**
  - Supports full-screen, Split View (1/3, 1/2, 2/3), Slide Over / windowed modes in iPadOS 26+.
  - Size-class driven (`horizontalSizeClass` + geometry bounds), never hardcoding device model checks.
  - Supports external hardware keyboard shortcuts on iPad (`Space` pause/play, `1`/`2`/`3` for Front/Rear/Dual in Live View, `F` toggle HUD/full screen, `Esc` dismiss sheets).

---

## 4. Flow 1: Connection, Permissions & Onboarding UX

### 4.1 Constraints & Realities on iOS/iPadOS

1. Camera broadcasts a direct Wi-Fi hotspot named `MiVue_{UID}` with **no internet access**.
2. Communication is **plain HTTP on port 80** (`NSAppTransportSecurity` exception scoped cleanly for local network HTTP).
3. Unconfirmed or unsupported camera endpoints may return a plain-text body **`"Document Not found"`** (either on **HTTP 200** or **HTTP 404**). The app must treat `"Document Not found"` as an explicit **unsupported/unconfirmed capability signal**—never attempting to parse it as structured data, never crashing, and gating the affected control gracefully (`"Not available on this firmware"`).
4. iOS requires **Local Network access** (`NSLocalNetworkUsageDescription`) before the app can reach local gateway IPs.
5. iOS may prefer Cellular data over a no-internet Wi-Fi network ("Wi-Fi Assist" / cellular fallback) or prompt *"The Wi-Fi network 'MiVue_...' does not appear to be connected to the Internet."*
6. The camera turns off its Wi-Fi after **3 minutes (`180s`) of inactivity** unless keep-alive requests are sent periodically.

### 4.2 Connection State Machine

```mermaid
stateDiagram-v2
    [*] --> IdleDisconnected
    IdleDisconnected --> PrimingLocalNetwork : First run & permission unknown
    IdleDisconnected --> GuidedWifiJoin : Permission granted / already attempted
    PrimingLocalNetwork --> CheckingPermissions : User taps Continue
    CheckingPermissions --> LocalNetworkDenied : System denied
    CheckingPermissions --> GuidedWifiJoin : Local Network allowed
    LocalNetworkDenied --> CheckingPermissions : User returns from Settings
    GuidedWifiJoin --> GatewayDiscovery : Wifi path detected or user taps "I'm Connected"
    GatewayDiscovery --> HandshakeAndKeepAlive : Gateway IP resolved & HTTP :80 responds
    GatewayDiscovery --> ConnectionTroubleshooting : Timeout / Cellular interference / Wrong SSID
    HandshakeAndKeepAlive --> ConnectedActive : Camera info / capabilities loaded
    ConnectedActive --> Reconnecting : Heartbeat miss / Wi-Fi drop
    Reconnecting --> ConnectedActive : Heartbeat restored
    Reconnecting --> IdleDisconnected : Camera powered off / > retry budget
```

### 4.3 Step-by-Step Guided Onboarding Flow

Triggered on first launch (dismissible to view `Saved in Files`) or when tapping **Connect to Camera**:

1. **Step 1 — Power & Camera Wi-Fi Readiness**
   - Clear 2-line rider instruction: *"Turn on your MiVue Rider DC Pro and enable Wi-Fi on the camera."*
   - Visual icon illustration of dashcam Wi-Fi icon.
2. **Step 2 — Pre-Permission Primer for Local Network (Before System Prompt)**
   - Displayed once before triggering the iOS Local Network permission dialog.
   - Plain-language explanation: *"iOS will ask to allow Local Network access. Tap **Allow** so the app can talk directly to your dashcam over Wi-Fi. No data leaves your phone."*
   - Primary CTA: **Continue & Allow Local Network**.
   - **If previously denied:** Never silently fail. Show dedicated recovery card: *"Local Network Access is Off"* → button **Open App Settings** (`UIApplication.openSettingsURLString`) with exact toggle name (`Local Network`).
3. **Step 3 — Join `MiVue_{UID}` Wi-Fi (`Settings → Wi-Fi → MiVue_{UID}`) & Cellular Warning**
   - Step-by-step guidance: **`Settings → Wi-Fi → MiVue_{UID}`**, with primary button **Open Wi-Fi Settings** (and optional assisted join if UID/passphrase were previously saved by user via `NEHotspotConfigurationManager`).
   - Inline callout card (**IMPORTANT**):
     - **If iOS asks about No Internet:** *"Tap **Keep Trying Wi-Fi** (or **Use Without Internet**) when iOS warns this network has no internet."*
     - **If connection hangs while Cellular is on:** *"Seeing timeouts? Temporarily toggle **Cellular Data** off or disable **Wi-Fi Assist** if iOS routes requests away from the camera."*
   - Note on implementation UX: The app binds/prefers the local Wi-Fi path where supported so riders usually don't have to disable Cellular, while still giving the tip if an OS routing edge case occurs.
4. **Step 4 — Automatic Gateway Discovery & Handshake**
   - When the app returns to foreground (or detects active Wi-Fi interface change via `NWPathMonitor`), it automatically inspects the Wi-Fi interface's **gateway IP** (no hardcoded-only assumption; supports automatic gateway detection + manual override in Diagnostics).
   - Shows live checklist:
     - `1. Wi-Fi Interface Active`
     - `2. Gateway IP Detected (e.g., 192.168.x.x)`
     - `3. Camera HTTP (:80) Responding`
     - `4. Keep-Alive Heartbeat Active`
   - On success: automatically transitions to **Live View** (or returns to the screen the user initiated connection from) with subtle haptic (`UINotificationFeedbackGenerator(.success)`).

### 4.4 Keep-Alive & 3-Minute (`180s`) Timeout Protection

- **Keep-Alive Schedule:** Default interval is **`15s`**, configurable in **Camera → App Settings** (`10s` / `15s` / `30s`).
- **Idle Timeout Warning (`Idle Timeout Risk`):** Triggered immediately in the Connection Status Pill and Connection & Keep-Alive card if keep-alive requests fail or if **`> 120s`** have elapsed since the last acknowledged keep-alive (`ACK`)—giving the user a 60-second safety window before the camera's **`180s` (3-minute)** auto-shutdown.
- **Keep-Alive Indicator:** Inside the Connection Status popover and **Camera** tab's top Connection & Keep-Alive card, display:
  - `Keep-Alive: Active (15s interval)` + time since last ACK (`Last ACK: 2s ago`).
  - `Camera Wi-Fi Auto-Off Guard: Enabled` (explaining the camera stays awake while the app is open).
- **Backgrounding Warning:** If the user switches away from the app for close to 3 minutes (`180s`), iOS may suspend background network tasks once downloads finish. On return, if the heartbeat lapsed, the app immediately probes and either resumes seamlessly or informs the user: *"Camera Wi-Fi timed out after 3 minutes of inactivity. Turn Wi-Fi back on at the camera and reconnect."*

---

## 5. Flow 2: Live View UX (Front / Rear / Dual)

### 5.1 Core Layout & Viewport Rules

Live View is designed primarily for **aiming the Front and Rear cameras**, **verifying live recording**, and **checking framing**.

- **Absolute No-Crop Rule:** Every video surface uses **`aspectFit`** (`AVLayerVideoGravity.resizeAspect` / SwiftUI `.aspectRatio(contentMode: .fit)`). Letterboxing/pillarboxing is pure black (`#000000`) to blend cleanly with OLED bezels and maximize contrast.
- **Channel Selector (3 Explicit Modes):**
  - `Front`
  - `Rear`
  - `Dual` (Both cameras simultaneously)
  - Available in **both Portrait and Landscape** on iPhone and iPad. Changing orientation never forces the user out of their chosen mode.

#### Layout Matrix by Mode & Orientation

| Mode | Portrait (iPhone & iPad) | Landscape (iPhone & iPad) |
| :--- | :--- | :--- |
| **Front Only** | Full horizontal width edge-to-edge; vertically centered; black letterbox above & below; preserves 100% horizontal FOV. | Full screen (`aspectFit`), centered with minimal black bars only if device aspect ratio differs from stream aspect ratio. |
| **Rear Only** | Full horizontal width edge-to-edge; vertically centered; black letterbox above & below; preserves 100% horizontal FOV. | Full screen (`aspectFit`), centered with minimal black bars only if aspect ratio differs. |
| **Dual (Both)** | **Top-and-Bottom stack:** Front on top (`50%` height budget), Rear on bottom (`50%` height budget), `2 pt` hairline separator (`#1C1C1E`), each stream independently `aspectFit` (full width preserved). | **Side-by-Side split:** Front on left (`50%` width budget), Rear on right (`50%` width budget), `2 pt` hairline separator, each stream independently `aspectFit`. |

```
PORTRAIT — SINGLE (Front or Rear)        PORTRAIT — DUAL (Front + Rear)
+-------------------------------+        +-------------------------------+
|  [Status Pill]    [HUD Controls]|      |  [Status Pill]  [Front|Rear|Dual] |
|                               |        +-------------------------------+
|       (Black Letterbox)       |        | [FRONT]                       |
+-------------------------------+        |      16:9 Stream (aspectFit)  |
|                               |        +-------------------------------+
|     Full-Width Video Stream   |        | [REAR]                        |
|          (aspectFit)          |        |      16:9 Stream (aspectFit)  |
+-------------------------------+        +-------------------------------+
|       (Black Letterbox)       |        |  [Snapshot] [Lock] [Fullscreen] |
+-------------------------------+        +-------------------------------+
|  [Front | Rear | Dual]        |
|  [Snapshot]  [Lock]  [Rec ●]  |
+-------------------------------+

LANDSCAPE — DUAL (Front + Rear)
+-----------------------------------------------------------------------+
| [Status Pill]            [Front | Rear | Dual]          [Fullscreen ⤢]|
+-----------------------------------+-----------------------------------+
| [FRONT]                           | [REAR]                            |
|                                   |                                   |
|     16:9 Stream (aspectFit)       |     16:9 Stream (aspectFit)       |
|                                   |                                   |
+-----------------------------------+-----------------------------------+
| [● REC]               [Snapshot]  [Lock Clip]            [Mute/Audio] |
+-----------------------------------------------------------------------+
```

### 5.2 HUD Chrome & Tap-to-Toggle Immersion

- **Single Tap Anywhere on Video:** Toggles HUD chrome visibility (Top bar, Channel segmented pill, Bottom action bar, Tab bar when in Landscape/Immersion).
- **Full-Screen Immersion Toggle:** Dedicated expand/collapse button (`arrow.up.left.and.arrow.down.right`) hides navigation chrome & tab bar even in Portrait so riders can inspect framing cleanly.
- **Visual Material:** Following iOS/iPadOS 26 HIG, floating HUD bars use adaptive translucent system materials (e.g., Liquid Glass / `.ultraThinMaterial` dark-tinted pills) positioned in the letterbox margins where available so they minimize overlap with active video pixels.
- **Channel Badges (`FRONT` / `REAR`):** Small, crisp pill badges in the top-left of each stream pane. Visible when HUD is shown; gently fade out when HUD is hidden.
- **Auto-Hide Behavior:** Optional or gentle 5-second idle fade *only* when user has tapped into full-screen immersion; never unexpectedly hide controls while user is interacting with Channel Picker or Settings.

### 5.3 Action Controls & Capability Gating

All camera commands check capability discovery results and handle plain-text `"Document Not found"` responses (on HTTP `200` or `404`) as **unsupported/unconfirmed firmware endpoints**—never crashing or throwing unrecoverable decode errors.

| Control | Behavior When Supported by API | Behavior When Unconfirmed / Unsupported (`"Document Not found"` or HTTP `404`) |
| :--- | :--- | :--- |
| **Snapshot** | Captures still frame via camera command (or local frame grab fallback labeled clearly if camera endpoint absent). Shows brief white flash + toast `"Photo saved"` + haptic. | Disabled with clear tooltip/subtitle on tap: `"Not available on this firmware."` |
| **Lock / Emergency Clip** | Triggers emergency event lock on camera. Shows high-contrast confirmation banner `"Event Clip Protected"` + haptic. | Disabled/hidden behind capability check; tapping info explains `"Not available on this firmware."` |
| **Recording Status Indicator** | Displays live `● REC` badge if camera reports recording state. | Shows `Live Preview` without falsely asserting recording state if API does not report it. |
| **Reconnect / Stream Health** | If stream stalls (> 4s without frames), displays non-blocking translucent badge `"Reconnecting stream…"` over last frame + spinner. After repeated failures, reveals `"Retry Stream"` + `"Check Connection"` buttons. | Never freezes UI thread or crashes on malformed stream packets. |

### 5.4 Orientation & Dual-Stream Edge Cases

- **Slow Rear Stream / Single-Channel Fallback:** If the camera only exposes one RTSP/HTTP stream at a time (e.g., hardware limitation where Dual mode requires alternating or separate ports), the UI clearly communicates this before/during selection (e.g., *"Dual view requires camera dual-stream support. Switching feeds..."* or shows Rear pane state independently without crashing Front).
- **Preventing Sleep While Aiming:** Set `UIApplication.shared.isIdleTimerDisabled = true` **only** while Live View is actively visible and streaming, restoring `false` immediately on view disappear to protect phone battery.

---

## 6. Flow 3: Media Library, Downloads & Files App Integration

This is the highest-impact improvement over the official app. Riders need **100% deterministic, crash-free access** to their footage and effortless sharing for insurance, police reports, or riding clips.

### 6.1 Clear Separation: `On Camera` vs. `Saved in Files`

At the top of **Library** (`film.stack.fill`), a prominent two-segment scope picker (or iPad sidebar sections) cleanly separates sources:

1. **`On Camera`** — Browses footage stored on the dashcam's microSD card (only populated when connected to `MiVue_{UID}`).
2. **`Saved in Files`** — Browses clips & photos already saved locally inside the app's `Documents/` folder (available **always**, even offline at home/office).

#### Filters & Sort (Consistent Across Both Scopes)
- **Filter Chips:** `All` | `Loops` | `Events` | `Photos` | `Front` | `Rear`
- **Sort:** Newest First (default) / Oldest First

### 6.2 Card & List Presentation

- **iPhone:** Adaptive 2-column thumbnail grid (or optional compact list toggle for rapid filename/duration scanning) with generous spacing and ≥ 44×44 pt action targets (52×52 pt with 12 pt spacing for primary download/share/play controls).
- **iPad:** Responsive multi-column grid (3–5 columns depending on window width) with keyboard/pointer hover states and multi-select toolbar.
- **Each Media Item Displays:**
  - Thumbnail (lazy-loaded with bounded memory cache, never crashing if thumbnail fetch fails—falls back to clean video/photo icon placeholder).
  - Channel badge (`FRONT` / `REAR`) and Event lock icon (`lock.fill` in amber/red for protected incident clips).
  - Date & timestamp + duration (`01:00`) + file size (`142 MB`).
  - **Transfer State Badge on `On Camera` items:**
    - Not downloaded: Download button (`arrow.down.circle.fill`, ≥ 52×52 pt primary hit target).
    - Queued / Downloading: Circular progress ring + Cancel (`xmark`) button.
    - Already in Files App: Green checkmark pill (`Saved`) so users never accidentally download the same 200 MB clip twice.

### 6.3 Crash-Proof Download Queue & Files App Architecture

- **Streaming Directly to Disk:**
  - Downloads use background-capable `URLSession` (`URLSessionDownloadTask` or chunked streaming `FileHandle` write) writing to a temporary `.part` file in `Caches/` or `tmp/`, then **atomically moving** (`FileManager.default.moveItem`) into `Documents/` only upon 100% completion and size verification.
  - Zero in-memory accumulation of video buffers—safe for 100 MB–2 GB files on memory-constrained iPhones.
- **Files App Visibility (`Info.plist`):**
  - `UIFileSharingEnabled = YES`
  - `LSSupportsOpeningDocumentsInPlace = YES`
  - Predictable user-readable folder structure inside `Documents/` (visible in Apple **Files → On My iPhone/iPad → not-mivue-dc-rider**):
    - `Documents/Videos/` (loop/normal video clips)
    - `Documents/Events/` (locked incident clips)
    - `Documents/Photos/` (snapshots/stills)
    - Consistent, human-readable filenames such as `2026-12-01_14-22-10_Front_Event.mp4`.
- **Persistent Download Queue Drawer:**
  - Appears docked above the tab bar whenever 1+ downloads are active, queued, or failed:
    - Shows overall summary: `"Downloading 2 of 4 • 64% (14.2 MB/s)"`
    - Tap to expand **Download Queue Drawer / Sheet**: reorder/cancel individual items, Pause All, Retry Failed, Clear Completed.
- **Wi-Fi Drop & Recovery Mid-Download:**
  - If Wi-Fi drops or the 3-minute (`180s`) timeout occurs during a transfer:
    - The app **never crashes** and **never leaves corrupt partial `.mp4` files** in `Documents/`.
    - Failed/interrupted tasks transition to `"Paused — Waiting for Camera Wi-Fi"` with resume data preserved where the camera HTTP server supports `Range` requests, or clean restart otherwise.
    - Keep-alive (`15s` default) + active download activity keep the camera awake while foregrounded; if user opens **Download Queue**, a clear banner reminds: *"Keep app open or Wi-Fi connected until downloads finish."*

### 6.4 Built-In Playback, Multi-Select Batch Actions & One-Tap Share / AirDrop

- **Playback Strategy:**
  - **Local (`Saved in Files`):** Instant native playback with scrub timeline, 10s skip forward/back, playback speed (`1x`, `1.5x`, `2x`), AirPlay, and full-screen landscape rotation.
  - **Remote (`On Camera`):** Tapping an un-downloaded clip offers:
    - **Stream Preview** (if supported smoothly over HTTP) OR clear **Download to Files to Play Smoothly** prompt when bandwidth/codec limits apply—preventing the official app's hang-and-crash behavior on high-bitrate dual files.
  - **Codec Compatibility Note:** If the camera records in an iOS-native container (`MP4`/H.264/HEVC), native `AVPlayer` plays directly. If any firmware variant outputs `TS` or non-standard audio tracks, the player gracefully handles fallback or informs the user before/during playback without crashing.
- **One-Tap Share & AirDrop (Incident Clip Workflow):**
  - Both the Media Detail Player and grid context/multi-select menu feature a prominent **Share / AirDrop** button (`square.and.arrow.up` via SwiftUI `ShareLink` / `UIActivityViewController`).
  - **If user taps Share on an `On Camera` item not yet downloaded:** The app seamlessly runs a quick inline progress sheet (`"Saving clip to Files before sharing…"`), writes it to `Documents/`, and automatically presents the iOS Share Sheet / AirDrop picker once ready.
- **Multi-Select Batch Actions:**
  - Toolbar `Select` button enters multi-select mode in both `On Camera` and `Saved in Files` scopes:
    - `On Camera`: **Download Selected** (enqueues batch into the Download Queue drawer) or **Share Selected** (downloads & shares).
    - `Saved in Files`: **Share Selected** (AirDrop / Files export) or **Delete Selected** (with confirmation).

---

## 7. Flow 4: Camera Tab — Connection, Camera Settings & App Settings

The **Camera** tab (`gearshape.fill`) uses a structured `.insetGrouped` form organized into three clear tiers: **1) Top Connection & Keep-Alive Card**, **2) Camera Settings** (schema-driven, capability-aware), and **3) App Settings**.

### 7.1 Top Connection & Keep-Alive Card

Pinned at the top of the **Camera** tab regardless of connection state:

- **Connection Status & Gateway Summary:** Shows current state (`MiVue Connected` / `Idle Timeout Risk` / `Not Connected` / `Local Network Off`), detected gateway IP, and Keep-Alive timer (`15s` default; triggers `Idle Timeout Risk` warning if ACKs fail or `> 120s` since last ACK before the `180s` camera shutdown).
- **Local Network Recovery CTA:** When Local Network permission is denied or unknown, displays **`Open App Settings`** (`UIApplication.openSettingsURLString`) with explicit toggle guidance.
- **Step-by-Step Wi-Fi Guidance:** Compact expandable steps: **`Settings → Wi-Fi → MiVue_{UID}`** (plus `"Keep Trying Wi-Fi"` / `"Use Without Internet"` cellular tip) and **`Open Wi-Fi Settings`** button.
- **Diagnostics Entry Point:** Prominent **`Connection Diagnostics & Endpoint Probe`** button opening the diagnostics sheet/drawer.

### 7.2 Camera Settings (Logical Groups)

| Group | Example Settings | UX Treatment & Controls |
| :--- | :--- | :--- |
| **1. Recording** | Loop Clip Duration (1 / 3 / 5 min), G-Sensor / Impact Sensitivity, Auto-Record / Parking Mode | Picker / segmented menu; displays current camera value fetched on connect. |
| **2. Video Quality** | Resolution & FPS (e.g., 1080p60 / 1080p30 / Dual modes), WDR/HDR, Exposure (EV), Video Stamp (Date/Time/Speed) | Clear warning note if changing resolution briefly restarts recording on the camera. |
| **3. Audio & Alerts** | Microphone Recording (On/Off), Camera Beep / Prompt Volume | Simple toggle / stepped picker; immediate apply with inline spinner & rollback toast on failure. |
| **4. Wi-Fi & System** | Sync Camera Clock to iPhone Time, Wi-Fi SSID / Password (if supported), Firmware Version, Model Info | **Sync Time** is a 1-tap action with immediate confirmation (`"Synced to 15:28"`). Changing Wi-Fi credentials displays warning: *"You will need to reconnect to the new Wi-Fi network."* |
| **5. Storage & SD Card** | SD Card Capacity Bar (Used / Free / Event Reserved), **Format SD Card** | Destructive section separated clearly at the bottom with red destructive button styling. |

### 7.3 Destructive Action Guardrails (Format SD Card & Delete on Camera)

- **Format SD Card** requires an explicit two-step confirmation dialog (`confirmationDialog` / `alert`):
  - **Title:** `"Format microSD Card?"`
  - **Message:** `"This permanently erases ALL videos and photos on the camera's SD card, including locked Event clips. Clips already saved in the Files app will not be affected."`
  - **Actions:** `Format Card` (`.destructive`) and `Cancel` (`.cancel`, default focus).
  - Shows non-dismissible progress indicator while camera formats, followed by updated storage bar.
- **Delete Clip on Camera** (if supported by API): Explicit confirmation clarifying whether deletion affects SD card only vs. local Files copy.

### 7.4 Read-Only, Locked & `"Document Not found"` Capability States

- **While Recording:** If the camera rejects setting changes while actively recording, the row displays an inline status caption (`"Pause recording on camera to change"`) or offers a safe `"Stop Recording & Apply"` prompt if the API supports toggling recording.
- **Unsupported / Unconfirmed Endpoints (Including `"Document Not found"`):**
  - Settings whose API endpoints are not yet confirmed, return `404`/`501`, or return plain-text **`"Document Not found"`** (even on HTTP `200 OK`) are rendered **disabled / read-only** with a clear badge (`"Not available on this firmware"` or `"Read-only"`), never failing parser logic or crashing.
  - Read-only telemetry (Firmware version, Gateway IP, Model) uses copyable monospaced text rows.

### 7.5 App Settings

Always accessible offline at the bottom of the **Camera** tab:

| Group | Settings | Details |
| :--- | :--- | :--- |
| **Live View & HUD** | Default Channel Mode (`Front` / `Rear` / `Dual`), Auto-Hide HUD in Fullscreen | Preserves rider preference across launches. |
| **Keep-Alive Interval** | `10s` / **`15s` (Default)** / `30s` | Controls heartbeat cadence; `Idle Timeout Risk` triggers if ACKs fail or `> 120s` since last ACK. |
| **Storage & Files** | Open in Apple Files shortcut, Local Storage Usage (`Documents/Videos/`, `Documents/Events/`, `Documents/Photos/`), Clear Thumbnail Cache | Shows exact disk usage without deleting user clips silently. |
| **About & Open Source** | App Version, License / Source Repo link, **`Connection Diagnostics & Endpoint Probe`** | Transparent attribution and direct diagnostics access. |

---

## 8. Flow 5: Connection Diagnostics & Endpoint Probe UX

To support ongoing protocol verification and give power users / contributors actionable bug reports without exposing private data, include a lightweight **Connection Diagnostics & Endpoint Probe** sheet/drawer.

### 8.1 Entry Points
- **Connection Troubleshooting Card** (when handshake fails) → `"Open Diagnostics"`
- **Connection Status Popover** → `"Diagnostics & Probe"`
- **Camera Tab → Top Connection & Keep-Alive Card & App Settings (About & Open Source)** → `"Connection Diagnostics & Endpoint Probe"`

### 8.2 Diagnostics Sheet Layout

1. **Network Environment Summary (Live Read-Only Status):**
   - Local Network Permission: `Granted` / `Denied` / `Unknown` (plus `Open App Settings` shortcut if denied)
   - Active Wi-Fi Interface: `Yes (en0)` / `No`
   - Detected Gateway IP: `192.168.x.x` (with optional **Custom IP Override** field for testing non-standard setups)
   - HTTP Port 80 Reachable: `Yes (14 ms)` / `Timed Out`
   - Keep-Alive Heartbeat: `Active (every 15s) • Last ACK 4s ago` (shows `Idle Timeout Risk` if failed or `> 120s` since last ACK)
2. **Guided Endpoint Probe Runner:**
   - Single primary button: **Run Safe Endpoint Probe** (strictly non-destructive `GET`/read-only probes; **never** executes format, delete, or factory-reset commands).
   - Live list of probed capabilities/paths showing:
     - Probe item name (e.g., *Device Info*, *Settings Read*, *Media Listing*, *Live Stream Path*, *Keep-Alive*)
     - HTTP & Capability Status (`200 OK`, `200 — Document Not found (Unsupported)`, `404`, `Timeout`)
     - Latency (`ms`)
     - Expandable disclosure group showing sanitized headers & truncated response snippet.
3. **Privacy-Sanitized Report Export:**
   - Prominent **Copy Sanitized Report** & **Share Diagnostic Log** buttons.
   - Explicit inline privacy guarantee banner: *"Reports automatically redact Wi-Fi UIDs/passwords, camera serial numbers, GPS coordinates, and media filenames."*
   - Redaction rules applied before display/copy:
     - `MiVue_XXXXXX` → `MiVue_[REDACTED]`
     - Passwords, tokens, serial numbers, MAC addresses, GPS lat/long → `[REDACTED]`
     - User media filenames beyond extension/type → `[MEDIA_FILE].mp4`

---

## 9. Accessibility, Sunlight Legibility & Rider Ergonomics

| Requirement | Specification |
| :--- | :--- |
| **Tap Target Minimums** | All interactive buttons ≥ **44×44 pt** (Apple HIG minimum). Primary roadside controls (Connect, Front/Rear/Dual switcher, Snapshot, Download, Play/Pause, Share) ≥ **52×52 pt** with ≥ 12 pt spacing between destructive/adjacent actions. |
| **Dynamic Type** | Supports all Dynamic Type sizes from `xSmall` through `AX5`. Labels wrap gracefully (`lineLimit(nil)` where needed); horizontal pill bars scroll or stack vertically at Accessibility sizes rather than truncating text. |
| **VoiceOver & Switch Control** | Every control has concise `accessibilityLabel`, contextual `accessibilityValue` (e.g., `"Front camera selected"`, `"Download 45 percent"`), and `accessibilityHint` for non-obvious actions. Live View stream panes announce lens name and stream status (`"Front camera live feed, playing"`). |
| **Sunlight Contrast & Dark Mode** | Live View and Media Player default to dark backgrounds (`#000000` video stage, high-contrast white/accent foregrounds) to prevent glare. App UI adapts cleanly to system Light and Dark Mode while maintaining WCAG AA (≥ 4.5:1 text, ≥ 3:1 UI icons) contrast ratios. |
| **Reduce Motion** | Respects `accessibilityReduceMotion`: replaces slide/spring HUD transitions with simple opacity cross-fades; disables pulsing animations on status dots. |
| **Haptics (Tactile Confirmation)** | Subtle, meaningful haptics for gloved/no-look confidence: connection established (`.success`), download finished (`.success`), snapshot/event lock triggered (`.medium` impact), destructive confirmation or error (`.warning`/`.error`). |
| **Actionable Error Recovery** | Every error banner or empty state follows a strict 3-part formula: **1. What happened** (plain English), **2. Why** (e.g., Wi-Fi switched or Local Network off), **3. One clear action button** (`Retry`, `Open Wi-Fi Settings`, `Open Diagnostics`, or `View Saved Files`). |

---

## 10. Acceptance Checklist for Implementation

Before shipping v1.0, every flow must pass the following UX verification criteria:

- [ ] **First-run & Offline Usability:** Launching with no camera present allows immediate access to `Saved in Files` without modal lockouts.
- [ ] **Local Network & Cellular Guidance:** Denying Local Network permission displays a clear 1-tap `Open App Settings` deep-link recovery screen; connecting to `Settings → Wi-Fi → MiVue_{UID}` surfaces the "Use Without Internet" / cellular guidance cleanly.
- [ ] **Keep-Alive Stability:** Default `15s` keep-alive (configurable `10s / 15s / 30s`) keeps the camera Wi-Fi active past `180s`, and `Idle Timeout Risk` warns if ACKs fail or `> 120s` pass since the last ACK.
- [ ] **Zero-Crop Live View:** Front, Rear, and Dual modes all work in both Portrait and Landscape on iPhone and iPad using `aspectFit` with `2 pt` `#1C1C1E` dividers and zero cropped road edges.
- [ ] **Crash-Free Streaming Downloads:** Downloading 5+ sequential 100MB+ clips writes directly to `Documents/Videos/`, `Documents/Events/`, and `Documents/Photos/`, survives background/Wi-Fi interruption without crashing or leaving corrupt `.mp4` files, and appears immediately in the Apple Files app.
- [ ] **One-Tap Incident Share:** Sharing an on-camera or local clip via AirDrop / iOS Share Sheet completes cleanly with clear progress.
- [ ] **Safe Settings, `"Document Not found"` Gating & Diagnostics:** Format SD Card requires explicit two-step destructive confirmation; plain-text `"Document Not found"` responses (on HTTP `200` or `404`) degrade gracefully to `"Not available on this firmware"` without crashing; Diagnostic reports strip all personal SSID UIDs, serials, GPS, and filenames.
