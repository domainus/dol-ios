#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

UPSTREAM=""
ZIP_PATH=""
ZIP_URL=""
UPSTREAM_TAG=""
ASSET_PATTERN=""
VARIANT="modloader"
BUNDLE_ID="com.domainus.dol"
DISPLAY_NAME="Degrees of Lewdity"
ICON_PATH=""
MARKETING_VERSION=""
BUILD_NUMBER="$(date -u +%Y%m%d%H)"
OUTPUT_IPA=""
SKIP_PREPARE="false"
EXTRA_MODS=()

usage() {
  cat <<EOF
Usage: $0 [options]
  --upstream <modloader|lyra>   Fetch latest upstream release
  --tag <tag>                   Specific upstream release tag
  --asset-pattern <glob>        Upstream release asset glob filter
  --zip <path>                  Bundle a local DoL/ModLoader/Lyra .zip
  --url <url>                   Download and bundle a .zip from URL
  --extra-mod <path-or-url>     Pre-bundle an extra .mod.zip (repeatable)
  --variant <name>              Variant label (default: modloader)
  --bundle-id <id>              CFBundleIdentifier (default: com.domainus.dol)
  --display-name <name>         CFBundleDisplayName (default: Degrees of Lewdity)
  --icon <png>                  Override 1024x1024 AppIcon PNG for this build
  --version <ver>               Override CFBundleShortVersionString
  --build-number <num>          Override CFBundleVersion (default: YYYYMMDDHH)
  --output <path.ipa>           Output IPA path (default: dist/DoL-iOS-<ver>.ipa)
  --skip-prepare                Skip prepare_bundle.py (use existing ios/GameBundle or shell build)
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --upstream) UPSTREAM="$2"; shift 2 ;;
    --tag) UPSTREAM_TAG="$2"; shift 2 ;;
    --asset-pattern) ASSET_PATTERN="$2"; shift 2 ;;
    --zip) ZIP_PATH="$2"; shift 2 ;;
    --url) ZIP_URL="$2"; shift 2 ;;
    --extra-mod) EXTRA_MODS+=("$2"); shift 2 ;;
    --variant) VARIANT="$2"; shift 2 ;;
    --bundle-id) BUNDLE_ID="$2"; shift 2 ;;
    --display-name) DISPLAY_NAME="$2"; shift 2 ;;
    --icon) ICON_PATH="$2"; shift 2 ;;
    --version) MARKETING_VERSION="$2"; shift 2 ;;
    --build-number) BUILD_NUMBER="$2"; shift 2 ;;
    --output) OUTPUT_IPA="$2"; shift 2 ;;
    --skip-prepare) SKIP_PREPARE="true"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage; exit 1 ;;
  esac
done

META_FILE="$ROOT_DIR/build/bundle-meta.json"
mkdir -p "$ROOT_DIR/build" "$ROOT_DIR/dist"

if [[ "$SKIP_PREPARE" != "true" ]]; then
  PREP_ARGS=(python3 "$ROOT_DIR/scripts/prepare_bundle.py" --output "$ROOT_DIR/ios/GameBundle" --meta-out "$META_FILE" --variant "$VARIANT")
  if [[ -n "$UPSTREAM" ]]; then
    PREP_ARGS+=(--upstream "$UPSTREAM")
  elif [[ -n "$ZIP_PATH" ]]; then
    PREP_ARGS+=(--zip "$ZIP_PATH")
  elif [[ -n "$ZIP_URL" ]]; then
    PREP_ARGS+=(--url "$ZIP_URL")
  else
    echo "Specify one of --upstream, --zip, --url, or --skip-prepare" >&2
    exit 1
  fi
  [[ -n "$UPSTREAM_TAG" ]] && PREP_ARGS+=(--tag "$UPSTREAM_TAG")
  [[ -n "$ASSET_PATTERN" ]] && PREP_ARGS+=(--asset-pattern "$ASSET_PATTERN")
  [[ -n "$MARKETING_VERSION" ]] && PREP_ARGS+=(--game-version "$MARKETING_VERSION")
  if [[ ${#EXTRA_MODS[@]} -gt 0 ]]; then
    for m in "${EXTRA_MODS[@]}"; do
      PREP_ARGS+=(--extra-mod "$m")
    done
  fi
  "${PREP_ARGS[@]}"
fi

if [[ -z "$MARKETING_VERSION" && -f "$META_FILE" ]]; then
  MARKETING_VERSION="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["gameVersion"])' "$META_FILE")"
fi
MARKETING_VERSION="${MARKETING_VERSION:-0.1.0}"

ORIG_ICON_BACKUP=""
TARGET_ICON="$ROOT_DIR/ios/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"
cleanup_icon() {
  if [[ -n "$ORIG_ICON_BACKUP" && -f "$ORIG_ICON_BACKUP" ]]; then
    mv "$ORIG_ICON_BACKUP" "$TARGET_ICON"
  fi
}
trap cleanup_icon EXIT

if [[ -n "$ICON_PATH" && -f "$ICON_PATH" ]]; then
  ORIG_ICON_BACKUP="$ROOT_DIR/build/orig-icon.png"
  cp "$TARGET_ICON" "$ORIG_ICON_BACKUP"
  cp "$ICON_PATH" "$TARGET_ICON"
fi

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "xcodegen is required (brew install xcodegen)" >&2
  exit 1
fi

xcodegen generate --spec "$ROOT_DIR/project.yml"

DERIVED_DATA="$ROOT_DIR/build/DerivedData"
if [[ -d "$DERIVED_DATA" ]]; then
  rm -r -- "$DERIVED_DATA"
fi

xcodebuild \
  -project "$ROOT_DIR/DoLiOS.xcodeproj" \
  -scheme DoLiOS \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath "$DERIVED_DATA" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  DEVELOPMENT_TEAM="" \
  PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" \
  APP_DISPLAY_NAME="$DISPLAY_NAME" \
  MARKETING_VERSION="$MARKETING_VERSION" \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
  build

APP_PATH="$DERIVED_DATA/Build/Products/Release-iphoneos/DoLiOS.app"
if [[ ! -d "$APP_PATH" ]]; then
  echo "Expected app bundle not found at $APP_PATH" >&2
  exit 1
fi

# Verify AltStore / SideStore cleanliness (Info.plist present, no stray extensions)
if [[ ! -f "$APP_PATH/Info.plist" ]]; then
  echo "Missing Info.plist in $APP_PATH" >&2
  exit 1
fi
if [[ -d "$APP_PATH/PlugIns" || -d "$APP_PATH/Watch" ]]; then
  echo "Unexpected PlugIns or Watch directory in $APP_PATH" >&2
  exit 1
fi

STAGE_DIR="$ROOT_DIR/build/ipa-stage"
if [[ -d "$STAGE_DIR" ]]; then
  rm -r -- "$STAGE_DIR"
fi
mkdir -p "$STAGE_DIR/Payload"
cp -R "$APP_PATH" "$STAGE_DIR/Payload/DoLiOS.app"

if [[ -z "$OUTPUT_IPA" ]]; then
  OUTPUT_IPA="$ROOT_DIR/dist/DoL-${VARIANT}-${MARKETING_VERSION}.ipa"
elif [[ "$OUTPUT_IPA" != /* ]]; then
  OUTPUT_IPA="$ROOT_DIR/$OUTPUT_IPA"
fi
mkdir -p "$(dirname "$OUTPUT_IPA")"
if [[ -f "$OUTPUT_IPA" ]]; then
  rm -- "$OUTPUT_IPA"
fi

(
  cd "$STAGE_DIR"
  zip -qry "$OUTPUT_IPA" Payload
)

SIZE_BYTES="$(wc -c < "$OUTPUT_IPA" | tr -d ' ')"
echo "Built IPA: $OUTPUT_IPA ($SIZE_BYTES bytes)"
