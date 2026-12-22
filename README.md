<p align="center">
  <img src="Resources/AppIcon.png" alt="MACShuffle Icon" width="112" height="112" />
</p>

<h1 align="center">MACShuffle</h1>

<p align="center">
  A minimal, native macOS menu bar utility to view and randomize your Wi-Fi MAC address in one click.
</p>

<p align="center">
  <a href="https://github.com/Senethys/MACShuffle/actions/workflows/ci.yml">
    <img src="https://github.com/Senethys/MACShuffle/actions/workflows/ci.yml/badge.svg" alt="Build & Test" />
  </a>
  <img src="https://img.shields.io/badge/macOS-13%2B-007AFF?logo=apple&logoColor=white" alt="macOS 13+" />
  <img src="https://img.shields.io/badge/Swift-5.9-F05138?logo=swift&logoColor=white" alt="Swift 5.9" />
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/License-MIT-green.svg" alt="MIT License" />
  </a>
</p>

---

## Features

- **Menu bar native (`LSUIElement`)** — Lives quietly in your top menu bar with no Dock icon and no extra windows.
- **Current & Original MAC at a glance** — Shows both your active Wi-Fi MAC address (with a subtle *Randomized* badge when changed) and your factory hardware MAC address. Click either row to copy it to your clipboard.
- **One-click Reshuffle** — Disconnects Wi-Fi, assigns a newly generated locally-administered unicast MAC address (`bit 1 = 1, bit 0 = 0`), and waits for Wi-Fi to reconnect automatically.
- **Start at Login** — Uses Apple's modern `SMAppService.mainApp` API to register automatically on first launch from `/Applications`, with a live **Start at Login** switch synced with System Settings.
- **Zero external dependencies** — Pure Swift, SwiftUI, AppKit, CoreWLAN, Network, and ServiceManagement.

---

## Requirements

- **macOS 13 (Ventura)** or later (Apple Silicon & Intel)
- **Xcode** or **Xcode Command Line Tools** (`xcode-select --install`) to build from source

---

## Quick Install

Clone the repository and run the build script with `--install`:

```bash
git clone https://github.com/Senethys/MACShuffle.git
cd MACShuffle
./Scripts/build.sh --install
```

This will:
1. Compile the release binary with Swift Package Manager.
2. Package `MACShuffle.app` with `Info.plist` and a multi-resolution `AppIcon.icns`.
3. Ad-hoc sign the app bundle.
4. Copy `MACShuffle.app` to `/Applications` and launch it in your top menu bar.

### Build Options

```bash
# Build build/MACShuffle.app without installing
./Scripts/build.sh

# Build a Universal binary (Apple Silicon + Intel)
./Scripts/build.sh --universal

# Run the unit test suite
swift test
```

---

## How It Works

1. **Interface & Hardware Detection** (`WiFiMACService`): Uses `CoreWLAN` (`CWWiFiClient`) and `networksetup` to detect the active Wi-Fi BSD interface (typically `en0`) and its permanent hardware MAC address, while `ifconfig` reports the live MAC address and link state.
2. **Valid Random MAC Generation** (`MACAddressUtilities`): Generates a 48-bit random address with the IEEE 802 locally-administered bit set (`0x02`) and the multicast bit cleared (`0x00`), excluding both the current and original addresses.
3. **Disconnect → Apply → Reconnect**: Because macOS requires root privileges to modify a network interface's link-layer address (`ifconfig <iface> ether <mac>`), clicking **Reshuffle Address** invokes macOS's native administrator authentication prompt. It then power-cycles the Wi-Fi interface, applies the new MAC during the unassociated post-power-on window (required on Apple Silicon and modern macOS), triggers hardware detection, and polls until Wi-Fi regains a routable IP.
4. **Live Updates**: `NWPathMonitor` and `NSWorkspace.didWakeNotification` keep the popover up to date across network switches and sleep/wake cycles.

---

## Project Structure

```text
MACShuffle/
├── Package.swift                                  # SwiftPM manifest (macOS 13+)
├── Resources/
│   ├── AppIcon.png                                # 1024×1024 app icon source
│   └── Info.plist                                 # LSUIElement agent app metadata
├── Scripts/
│   └── build.sh                                   # Build, iconset, sign & install script
├── Sources/
│   ├── MACShuffleCore/
│   │   ├── MACAddressUtilities.swift              # MAC validation, generation & parsing
│   │   ├── WiFiMACService.swift                   # CoreWLAN / ifconfig / auth service
│   │   └── LoginItemManager.swift                 # SMAppService Launch at Login wrapper
│   └── MACShuffle/
│       ├── MACShuffleApp.swift                    # SwiftUI MenuBarExtra entry point
│       ├── MACShuffleViewModel.swift              # MainActor UI state & actions
│       └── MenuBarContentView.swift               # Apple HIG menu bar popover UI
├── Tests/
│   └── MACShuffleTests/
│       └── MACAddressUtilitiesTests.swift         # Unit tests for core utilities
└── .github/workflows/ci.yml                       # macOS GitHub Actions build & test
```

---

## macOS Notes & Troubleshooting

- **macOS Sequoia (15+) Private Wi-Fi Address**: On macOS Sequoia and later, if a Wi-Fi network has **Private Wi-Fi Address** set to *Fixed*, macOS may override your shuffled MAC with that network's private address when reconnecting. MACShuffle detects this and displays a notice in the popover. To keep shuffled addresses on that network, go to **System Settings → Wi-Fi → Details…** next to your network and set **Private Wi-Fi Address** to **Off**.
- **Restoring your Original MAC**: Restarting your Mac automatically restores the factory hardware MAC address.
- **Start at Login approval**: If macOS requires approval for login items, the popover shows a shortcut button that opens **System Settings → General → Login Items** directly.

---

## Uninstall

1. Open the MACShuffle menu bar popover and toggle **Start at Login** off (or click **Quit MACShuffle**).
2. Remove the app bundle:
   ```bash
   rm -rf /Applications/MACShuffle.app
   ```

---

## License

MIT — see [LICENSE](LICENSE).
