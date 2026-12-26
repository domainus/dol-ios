# Degrees of Lewdity iOS (`dol-ios`)

Self-contained unsigned iOS `.ipa` builder and auto-synced AltStore / SideStore source for **Degrees of Lewdity** (`sugarcube-2-ModLoader` and `DoL-Lyra`) with full mod support.

> No game files or assets are committed to this repository. Game releases are fetched from upstream at build time by GitHub Actions or locally via `scripts/build_ipa.sh`.

## Features

- **AltStore & SideStore ready:** Zero app extensions (uses only 1 App ID and 1 app slot), with an auto-updated AltStore/SideStore source JSON for one-tap updates.
- **Auto-sync with upstream:** Checks [Lyoko-Jeremie/DoLModLoaderBuild](https://github.com/Lyoko-Jeremie/DoLModLoaderBuild) and [DoL-Lyra/Lyra](https://github.com/DoL-Lyra/Lyra) every 6 hours, builds fresh `.ipa` packages on macOS, publishes a GitHub Release, and updates `altstore/source.json`.
- **Full `sugarcube-2-ModLoader` support:**
  - Runs a loopback-only HTTP server (`127.0.0.1`) inside the app so `fetch()`, `IndexedDB`, `localStorage`, and `/img/` work identically to desktop.
  - Dynamically serves `/modList.json` from your enabled mods in `Files → On My iPhone → Degrees of Lewdity → mods/` in your chosen load order.
  - Built-in in-game `ModLoaderGui` also works normally.
- **Native Mod & Save Manager:**
  - Floating pill button opens a SwiftUI sheet to import `.mod.zip` files, toggle/reorder mods, export saves, inspect JS console errors, and reload the game.
  - SugarCube's **Save to Disk** writes directly into `Files → On My iPhone → Degrees of Lewdity → saves/` and opens the iOS Share sheet.
- **No re-signing required for game overrides or mods:** Drop an extracted DoL release into `Files → On My iPhone → Degrees of Lewdity → game/` to override the bundled version at any time.

## Install via AltStore / SideStore

Add this source URL in **SideStore** or **AltStore** → **Sources** → **+**:

```text
https://raw.githubusercontent.com/domainus/dol-ios/main/altstore/source.json
```

Two side-by-side tracks are published (distinct Bundle IDs and loopback ports so both can be installed together):

| Track | App Name | Bundle ID | Upstream Source |
|---|---|---|---|
| `modloader` | **Degrees of Lewdity** | `com.domainus.dol` | `Lyoko-Jeremie/DoLModLoaderBuild` |
| `lyra` | **DoL Lyra** | `com.domainus.dol.lyra` | `DoL-Lyra/Lyra` |

Or download an `.ipa` manually from [Releases](https://github.com/domainus/dol-ios/releases) and open it in SideStore / AltStore.

## Adding Mods on iOS

You can install `.mod.zip` / `.zip` mods in any of three ways:

1. **In-app manager:** Tap the floating pill in the top-right corner → **Mods** → **Import .mod.zip / .zip** → toggle/reorder → **Reload**.
2. **iOS Files app:** Copy `.mod.zip` files into **On My iPhone → Degrees of Lewdity → mods/**, then tap **Reload** in the in-app manager.
3. **Share Sheet:** Tap any `.mod.zip` in Safari or Files → **Share** → **Degrees of Lewdity**.

> **Note for DoL Lyra:** Lyra already integrates sprite packs. Do not add `GameOriginalImagePack.mod.zip` on top of Lyra builds.

## Disk-Backed Image Overrides (Low-RAM Option)

Large `ImageLoaderHook` packs held in JS memory can hit iOS WebKit's memory limit on older devices. To serve replacement images directly from disk instead of JS memory, copy replacement files under:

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

The iOS wrapper and build scripts in this repository are MIT-licensed. *Degrees of Lewdity*, *sugarcube-2-ModLoader*, and *DoL-Lyra* belong to their respective authors and are fetched dynamically at build time.
