# not-mivue-dc-rider (RiderCam)

An open-source, Swift 6 / SwiftUI universal iPhone and iPad companion app for the **Navman MiVue Rider DC Pro** dual-channel motorcycle dashcam—built for crash-free media transfers, Apple Files app ownership, zero-crop Live View aiming, and transparent protocol diagnostics.

---

## Features & Architecture

- **Universal iPhone & iPad (iOS / iPadOS 26.0+):** Adaptive 3-tab shell (`Live View`, `Library`, `Camera`) using SwiftUI `.sidebarAdaptable` tabs, Dynamic Type support, and geometry-driven Portrait/Landscape layouts.
- **17 WCAG-Verified Color Themes:** Switch live under **Camera → App Settings → Appearance** across **Default** (System Light/Dark), **Dark Green**, **Solarized Dark**, **Solarized Light**, **Red** (System Light/Dark), **Race** (Deep Red, Carbon, Silver), **Superbike Corsa** (Forged Carbon, Anodized Gold, Rosso Corsa), and 10 agent-authored themes (**Deep Horizon**, **Titanium**, **Twilight Touring**, **Nordic Twilight**, **Cobalt Audit**, **Sakura Night**, **Pacific Mist**, **Canyon Trail**, **Paperback Studio**, **Alabaster Spec**)—with `#000000` video viewports and dark translucent HUD legibility preserved across every theme.
- **Zero-Crop Live View (`Front | Rear | Dual`) & Pure-Swift RTSP Player:** Streams live camera video over RTSP-over-TCP (`rtsp://192.168.0.1/liveRTSP/av4`) using a zero-dependency RFC 6184 H.264 RTP depacketizer (`H264RTPDepacketizer`) and hardware-accelerated `AVSampleBufferDisplayLayer`. Always scales with `.aspectRatio(contentMode: .fit)` over `#000000` with `2 pt` `#1C1C1E` dual dividers—Top-and-Bottom in Portrait (`width <= height`) and Side-by-Side in Landscape (`width > height`). Includes `52×52 pt` roadside HUD buttons, tap-to-hide HUD, fullscreen immersion, and an animated synthetic **Demo Mode** stream for simulator/offline testing.
- **Files-First Media Library (`On Camera` vs. `Saved in Files`):** Streams downloads via temporary `.part` staging files and moves them atomically into `Documents/Videos/`, `Documents/Events/`, and `Documents/Photos/` (`UIFileSharingEnabled` + `LSSupportsOpeningDocumentsInPlace`), making clips immediately visible in the Apple **Files** app and shareable via **AirDrop / Share Sheet**.
- **Resilient Direct Wi-Fi & Keep-Alive Guard:** Inspects active Wi-Fi (`en0` via `getifaddrs`) to derive subnet gateways (`x.y.z.1`, `x.y.z.254`) alongside verified AIT camera IP `192.168.0.1` and fallback candidates (`192.72.1.1`, `192.168.1.254`, `192.168.1.1`, `192.168.42.1`), schedules `15s` keep-alive heartbeats (`/cgi-bin/Config.cgi?action=get&property=status`, configurable `10s / 15s / 30s`), and raises an `Idle Timeout Risk` alert if pings fail or `> 120s` pass before the camera's `180s` Wi-Fi auto-off.
- **AIT Protocol Client & Tolerant HTTP Transport:** Implements the verified MiVue Rider DC AIT CGI protocol (`Vendor.DeviceInfo.*`, `Camera.Menu.*` + dynamic `Camera.Menu.List.*`, paginated `dir`/`reardir` XML listing, `/mnt/mmc/...` streaming downloads, `TimeSettings`, `Video=record`, `AppExit`), using `LenientHTTPClient` (`NWConnection`) to tolerate firmware response quirks such as bare `writing settings to Flash` header lines and HTML/plain-text `"Document Not Found"` responses (`"Not available on this firmware"`). Includes non-destructive HTTP + RTSP port `554` **Endpoint Probes** with automatic `PrivacySanitizer` redaction.

### Directory Layout

```text
├── Config/
│   ├── Base.xcconfig                  # Shared build settings; includes optional Local.xcconfig
│   └── Local.xcconfig.example         # Template for your local Apple Team ID (never commit Local.xcconfig)
├── NotMiVueDCRider/
│   ├── Resources/
│   │   ├── Assets.xcassets/           # Semantic Light/Dark color sets
│   │   └── Info.plist                 # File sharing, Local Network prompt, ATS local networking + 192.72.1.1 exception
│   └── Sources/
│       ├── App/                       # NotMiVueDCRiderApp, AppStore (@Observable)
│       ├── DesignSystem/              # RiderThemes, RiderColor, RiderFont, VideoHUDGlassModifier, ConnectionStatusPill, SettingIconTile
│       ├── Models/                    # DashcamModels
│       ├── Services/                  # GatewayDiscoveryService, LenientHTTPClient, AITProtocolParser,
│       │                              # LiveHTTPDashcamClient, ProtocolProbeService, RTSPProbeClient,
│       │                              # H264RTPDepacketizer, RTSPConnectionDriver, RTSPStreamPlayer,
│       │                              # FilesStorageService, KeepAliveManager, MockDashcamClient
│       └── Views/                     # RootShellView, LiveView, RTSPVideoPlayerView, LibraryView, CameraView & sheets
├── NotMiVueDCRiderTests/              # Unit tests for playback, themes/WCAG, RTSP/H.264, AIT parser, sockets, live client, probe, storage, keep-alive
├── docs/                              # UX_SPEC.md and UI_SPEC.md
└── project.yml                        # XcodeGen specification
```

---

## Privacy & Repository Hygiene

- **No Secrets or Personal Identifiers in Git:** Apple Developer `DEVELOPMENT_TEAM` IDs, bundle identifier overrides, `.env`, captured footage (`*.mp4`, `*.mov`, `*.jpg`, etc.), and packet logs (`*.pcap`, `*.pcapng`, `*.har`) are excluded via `.gitignore`.
- **Sanitized Diagnostic Exports:** `PrivacySanitizer` automatically strips `MiVue_XXXXXX` SSIDs (`MiVue_[REDACTED]`), Wi-Fi passwords/tokens, serial numbers, MAC addresses, GPS coordinates/NMEA strings, and personal media filenames before displaying, copying, or sharing probe reports.

## App Store & Trademark Independence

- **Clean-Room Implementation:** RiderCam is written independently from scratch in Swift 6 / SwiftUI with original UI assets, iconography, and a custom `RiderCam/1.0` HTTP/RTSP `User-Agent` (zero vendor binaries, SDKs, or spoofed headers).
- **Nominative Fair Use & Non-Affiliation:** RiderCam is not affiliated with, endorsed by, or sponsored by Navman or MiTAC. Product and Wi-Fi names (`MiVue Rider DC Pro`, `MiVue_{UID}`) are referenced solely for nominative hardware compatibility identification.

---

## Installing on Your iPhone or iPad (iOS Developer Mode + Xcode)

Follow these steps to build and sideload **RiderCam** onto your own iPhone or iPad without committing any signing credentials to git.

### 1. Prerequisites
- A Mac running **Xcode 26.0+** (or newer) with iOS 26.0+ platform support installed.
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`) if you modify `project.yml`.
- An Apple ID (free Personal Team or paid Apple Developer Program account) signed into **Xcode → Settings → Accounts**.
- An iPhone or iPad running **iOS 26.0 / iPadOS 26.0+** connected via USB (or paired for wireless debugging).

### 2. Configure Local Signing (Gitignored)
Create your private local signing configuration from the example template:

```bash
cp Config/Local.xcconfig.example Config/Local.xcconfig
```

Open `Config/Local.xcconfig` and fill in your Team ID and a unique Bundle Identifier:

```xcconfig
DEVELOPMENT_TEAM = YOUR_APPLE_TEAM_ID
PRODUCT_BUNDLE_IDENTIFIER = com.yourname.ridercam
```

> **Tip:** To find your 10-character Team ID, run `security find-identity -v -p codesigning` or check **Xcode → Settings → Accounts → Manage Certificates**. Never commit `Config/Local.xcconfig`—it is ignored by `.gitignore`.

### 3. Generate the Xcode Project & Build
```bash
xcodegen generate
open NotMiVueDCRider.xcodeproj
```

1. Select the **`NotMiVueDCRider`** scheme at the top of Xcode.
2. Select your connected **iPhone** or **iPad** as the run destination.
3. Press **Run (`⌘R`)** to build and install onto your device.

### 4. Enable iOS Developer Mode & Trust the App (On Your iPhone / iPad)
1. **Enable Developer Mode (iOS 26+):**
   - Open **Settings → Privacy & Security → Developer Mode**.
   - Toggle **Developer Mode** ON, tap **Restart**, and confirm **Turn On** after your device reboots.
   - *(Note: The Developer Mode toggle appears automatically once Xcode detects the connected device.)*
2. **Trust Your Developer Certificate (if using a free Personal Team):**
   - Open **Settings → General → VPN & Device Management**.
   - Under *Developer App*, tap your Apple ID and choose **Trust**.

### 5. Connect to Your Dashcam & Run the Endpoint Probe
1. Power on your **MiVue Rider DC Pro** and enable Wi-Fi on the camera.
2. On your iPhone/iPad, open **Settings → Wi-Fi** and join **`MiVue_{UID}`**.
   - If iOS warns *"The Wi-Fi network does not appear to be connected to the Internet"*, tap **Keep Trying Wi-Fi** (or **Use Without Internet**).
   - If requests time out while Cellular Data is active, temporarily toggle **Cellular Data** off or disable **Wi-Fi Assist**.
3. Open **RiderCam** and tap **Allow** when iOS asks for **Local Network** permission (if previously denied, use **Open App Settings** inside the app and toggle **Local Network** ON).
4. Go to **Camera → Connection Diagnostics & Endpoint Probe** and tap **Run Safe Endpoint Probe**.
5. Tap **Copy Sanitized Report** or **Share Diagnostic Log** to share anonymized HTTP port 80 probe findings—all private UIDs, serials, GPS strings, and filenames are stripped automatically.

### Testing Without Camera Hardware (Demo Mode)
You can explore the entire UI immediately in Simulator or on device without connecting to a dashcam:
- Tap **Preview in Demo Mode** on the Live View disconnected screen, **or**
- Enable **Camera → App Settings → Demo Mode (Simulated Camera)** to test Dual/Front/Rear animated road streams, atomic downloads into Apple **Files**, `AVPlayer` playback, AirDrop sharing, and `"Document Not found"` firmware-gated settings.
