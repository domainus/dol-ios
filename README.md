# Degrees of Lewdity for iOS and macOS

Self-contained unsigned iOS `.ipa` builder and auto-synced AltStore / SideStore source for **Degrees of Lewdity** (`sugarcube-2-ModLoader` and `DoL-Lyra`) with a built-in **Mod Browser**, **iCloud Drive Save Sync**, and **responsive iPhone / iPad scaling**.

> No game files or assets are committed to this repository. Game releases are fetched from upstream at build time by GitHub Actions or locally via `scripts/build_ipa.sh`.

## Automatic releases

Every six hours, the release workflow checks ModLoader and Lyra. Each updated edition gets an iOS IPA and a universal native Mac ZIP on the same GitHub release. The Mac build uses the game resources from that exact IPA. If the ZIP is missing, the next check uses the published IPA to rebuild it. AltStore and SideStore continue to receive only IPAs.

## Native macOS app

The `DoLMac` target uses SwiftUI, AppKit and WebKit on macOS 14 or later. It shares the iPhone app’s game server, mod library, HUD data and save format. The game window supports full screen and a resizable sidebar. Click the portrait for a separate character inspector. Collapse Vitals to make room for navigation. Use the Aa toolbar button to adjust the reading width, font and theme while playing. Settings (⌘,) also controls character animation and ambient effects. The Mac respects Reduce Motion.

Build with Xcode 26 or newer and XcodeGen. From the repository root, run `scripts/build_mac.sh /path/to/DoL.ipa` with a matching ModLoader or Lyra release IPA from this project. The script extracts only the game resources, compiles the native application for Apple silicon and Intel and writes a ZIP to `dist/`. The app uses an ad hoc signature and is not notarized. Unzip and move the app to Applications. Quit any earlier Catalyst preview of the same edition before opening the native app.

| Action | Shortcut |
| --- | --- |
| Increase or decrease text size | ⌘+ or ⌘− |
| Reset text size | ⌘0 |
| Toggle sidebar | ⌘B |
| Character inspector | ⌥⌘I |
| Mod manager | ⇧⌘M |
| Saves and Sync | ⇧⌘S |
| Quick Save | ⌘S |
| Quick Load | ⇧⌘L |
| Reload game | ⌘R |

Drop mod ZIP files into Mod Manager, choose Import (⌘I), or use Browse to filter by category and search by name, description or author. Reload the game to apply changes. Save your progress before reloading.

### Continue an iPhone game

1. Use the same edition and compatible mods on both devices. Keep a separate save export. Save in-game on the phone, then sync from **Manager → Saves**.
2. Choose **Game → Saves and Sync → Link Existing File** on Mac. Select the same JSON file in iCloud Drive. For folder sync, use **Link Folder** and select the same directory. Folder snapshots use the bundle ID in the filename. If sideloading changed the phone’s bundle ID, link its snapshot JSON directly to sync saves.
3. Choose **Restore** before uploading anything from the Mac. Restore backs up the local browser state and reloads the game. Load the desired slot in-game.
4. Save in-game and use **Upload Saves** before switching devices. Wait for iCloud Drive to transfer the file, then restore on the other device. Quick Save alone saves locally. Enable **Include mods and profiles** in folder mode to sync mods.

## Features

- **AltStore & SideStore ready:** Zero app extensions and zero paid Apple Developer entitlements (uses only 1 App ID and 1 app slot on free Apple IDs), with an auto-updated AltStore/SideStore source JSON for one-tap updates.
- **Built-in 1-Tap Mod Browser & Profiles:**
  - Browse a curated, weekly health-checked catalog ([catalog/mods.json](catalog/mods.json)) with search, category chips, and an English-only filter.
  - Install or update any `.mod.zip` directly from GitHub Releases, check all installed mods for updates in one tap (with changelog previews + **Update All**), or paste any `owner/repo` / direct `.mod.zip` URL.
  - Save, switch, export, and import named **Mod Profiles** (load-order presets).
  - Automatic ZIP `boot.json` validation, dependency / load-order warnings, and 1-tap **Extract to Disk Overlay (Low RAM)** for large image packs.
  - Still supports manual `.mod.zip` import via Files.app, Share Sheet, or in-game `ModLoaderGui`.
- **iCloud Drive Save & Mod Sync (iPhone ↔ iPad, zero paid entitlements):**
  - Link any folder in **iCloud Drive** (e.g., `iCloud Drive → DoL Saves`) from the **Saves** tab.
  - Automatically syncs SugarCube `localStorage` + `IndexedDB` save slots, `.mod.zip` files, and mod profiles on background/launch, mirrors Save-to-Disk exports to `<iCloudFolder>/exports/`, and writes a local safety backup (`saves/backups/`) before every restore.
  - Built-in **In-Game Save Slot Inspector** to back up, delete, or restore individual save slots without overwriting other slots.
- **Apple-Native UI & HIG Theme (100% Mod-Compatible):**
  - **Layer 1 (Apple HIG Theme):** Native SF Pro / New York Serif / SF Rounded typography, iOS Dark / OLED Black / Warm Book / iOS Light palettes, crisp iOS controls, and subtle tap haptics—all toggleable back to vanilla CSS anytime.
  - **Layer 2 (Native SwiftUI Chrome & HUD):** On **iPad**, a collapsible 276pt frosted split sidebar with your live character portrait, animated stat gauges, weather/time/money, core overlay grid, and **auto-discovered Mod Buttons**. On **iPhone**, a compact frosted top status bar (tap to expand portrait + live stat gauges) and native SF Symbols bottom toolbar with every mod-injected button surfaced in **More → Mods**. Toggle off anytime for Classic Web UI.
- **Responsive iPhone & iPad Scaling + Controls:**
  - Auto-scales typography and layout across iPhone SE, standard/Pro Max iPhones, iPad portrait/landscape, Split View, and Stage Manager.
  - Comfortable reading measure on iPad (`iPad Comfortable Reading Width`), manual 85%–140% scale override, safe-area inset handling, Keep Screen Awake toggle, **two-finger swipe** to toggle the sidebar, and **iPad hardware keyboard shortcuts** (`⌘R` Reload, `⌘M` Manager, `⌘B` Sidebar, `⌘S` iCloud Sync, `1–9` pick choices).
- **Streaming Local Server:**
  - Loopback-only (`127.0.0.1`) HTTP server (`Network.framework`) with 256 KB chunked file streaming (avoids iOS RAM spikes on large `.mod.zip` archives), HTTP `Range` support, dynamic `/modList.json`, and optional disk-backed `/img/` overrides (`img-overrides/`).
- **Auto-sync with upstream:** Checks [Lyoko-Jeremie/DoLModLoaderBuild](https://github.com/Lyoko-Jeremie/DoLModLoaderBuild) and [DoL-Lyra/Lyra](https://github.com/DoL-Lyra/Lyra) every 6 hours, builds matching iOS and native macOS packages, publishes GitHub Releases, and updates `altstore/source.json`.

## Install via AltStore / SideStore

Add this source URL in **SideStore** or **AltStore** → **Sources** → **+**:

```text
https://raw.githubusercontent.com/domainus/dol-ios/main/altstore/source.json
```

Two side-by-side tracks are published (distinct Bundle IDs and loopback ports so both can be installed together):

| Track | App Name | Language | Bundle ID | Upstream Source |
|---|---|---|---|---|
| `modloader` | **Degrees of Lewdity** | **English** (vanilla + ModLoader) | `com.domainus.dol` | `Lyoko-Jeremie/DoLModLoaderBuild` |
| `lyra` | **DoL Lyra (CN Pack)** | Chinese (`ModI18N` bundled; disable `ModI18N` in Mod Manager for English) | `com.domainus.dol.lyra` | `DoL-Lyra/Lyra` |

Or download an `.ipa` manually from [Releases](https://github.com/domainus/dol-ios/releases) and open it in SideStore / AltStore.

## Installing Mods on iOS

1. **Mod Browser (Easiest):** Tap the floating pill → **Browse** → search/filter → tap **Install** (or tap **URL / GitHub** to paste any GitHub repo or `.mod.zip` link) → tap **Reload**.
2. **Files App:** Copy `.mod.zip` files into **On My iPhone → Degrees of Lewdity → mods/**, then tap **Reload**.
3. **Share Sheet:** Tap any `.mod.zip` in Safari or Files → **Share** → **Degrees of Lewdity**.

> **Note for DoL Lyra:** Lyra already integrates sprite packs. Do not enable `GameOriginalImagePack.mod.zip` on top of Lyra builds.

## Setting Up iCloud Drive Save Sync

1. Open the floating pill → **Saves** → **Link iCloud Drive Folder**.
2. Pick (or create) a folder in **iCloud Drive** (e.g., `iCloud Drive → DoL Saves`).
3. Repeat on your other device (e.g., iPad) pointing to the **same** iCloud Drive folder.
4. Saves automatically sync when you background the app, and you'll get a one-tap **Restore** banner when another device uploads a newer save.

## Disk-Backed Image Overrides (Low-RAM Option)

Large `ImageLoaderHook` packs held in JS memory can hit iOS WebKit's memory cap on older devices. To serve replacement images directly from disk instead of JS memory, place files under:

```text
Files → On My iPhone → Degrees of Lewdity → img-overrides/
```

Files placed there override matching `/img/...` paths served by the local HTTP server.

## Building Locally (macOS)

Requirements: macOS with Xcode 16+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
# Build latest English DoL + ModLoader IPA
./scripts/build_ipa.sh --upstream modloader

# Build latest DoL-Lyra IPA (or pass --asset-pattern "*besc*.zip" for a specific Lyra variant)
./scripts/build_ipa.sh --upstream lyra --bundle-id com.domainus.dol.lyra --display-name "DoL Lyra" --icon altstore/icon-lyra.png

# Build from a local zip + pre-bundled extra mod
./scripts/build_ipa.sh --zip ~/Downloads/DoL-ModLoader.zip --extra-mod ~/Downloads/MyMod.mod.zip
```

## Custom Builds via GitHub Actions

Use the **Build Custom IPA** workflow (`Actions → Build Custom IPA → Run workflow`) to bundle any custom DoL / ModLoader / Lyra `.zip` URL and optional comma-separated `.mod.zip` URLs without needing a Mac.

## License

The iOS wrapper and build scripts in this repository are MIT-licensed. *Degrees of Lewdity*, *sugarcube-2-ModLoader*, *DoL-Lyra*, and cataloged community mods belong to their respective authors and are fetched dynamically at build/install time.
