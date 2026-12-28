#!/usr/bin/env bash
# Build a sandboxed native macOS app from this checkout and a matching release IPA.
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD"
ipa="${1:?Usage: scripts/build_mac.sh /path/to/DoL.ipa}"
[[ "$ipa" = /* ]] || ipa="$root/$ipa"
mkdir -p build dist
stage=$(mktemp -d "$root/build/native.XXXXXXXX")
trap 'if [[ -d "$stage" ]]; then rm -r -- "$stage"; fi' EXIT
mkdir "$stage/ios" "$stage/catalog"
cp project.yml "$stage/"
cp -R macos "$stage/"
cp -R ios/Sources ios/Assets.xcassets "$stage/ios/"
cp catalog/mods.json "$stage/catalog/"
cd "$stage"
unzip -q "$ipa" 'Payload/DoLiOS.app/GameBundle/*'
mv Payload/DoLiOS.app/GameBundle ios/
meta=ios/GameBundle/bundle-info.json
variant=$(plutil -extract variant raw "$meta")
version=$(plutil -extract gameVersion raw "$meta")
case "$variant" in
  modloader) id=com.domainus.dol; name="Degrees of Lewdity" ;;
  lyra) id=com.domainus.dol.lyra; name="Degrees of Lewdity Lyra" ;;
  *) echo "Unsupported variant: $variant" >&2; exit 1 ;;
esac
[[ -s ios/GameBundle/index.html && "$version" =~ ^[0-9]+(\.[0-9]+)*$ ]]
xcodegen generate
xcodebuild -quiet -project DoLiOS.xcodeproj -scheme DoLMac -configuration Release \
  -destination 'generic/platform=macOS' \
  -derivedDataPath "$root/build/MacDerivedData-$variant" \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
  PRODUCT_BUNDLE_IDENTIFIER="$id" APP_DISPLAY_NAME="$name" \
  MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$(date -u +%Y%m%d%H%M)" build
app="$name.app"
ditto "$root/build/MacDerivedData-$variant/Build/Products/Release/DoLMac.app" "$app"
mkdir AppIcon.iconset
for size in 16 32 128 256 512; do
  icon=ios/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png
  sips -z "$size" "$size" "$icon" --out "AppIcon.iconset/icon_${size}x${size}.png" >/dev/null
  sips -z "$((size*2))" "$((size*2))" "$icon" --out "AppIcon.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
plutil -replace CFBundleIconFile -string AppIcon "$app/Contents/Info.plist"
codesign --force --sign - --entitlements "$root/macos/DoL.entitlements" "$app"
codesign --verify --strict "$app"
archs=$(lipo -archs "$app/Contents/MacOS/DoLMac")
[[ " $archs " == *" arm64 "* && " $archs " == *" x86_64 "* ]] || {
  echo "Expected a universal Mac app, found $archs" >&2
  exit 1
}
[[ $(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist") == "$id" ]]
[[ $(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist") == "$version" ]]
cmp ios/GameBundle/index.html "$app/Contents/Resources/GameBundle/index.html"
out="$root/dist/DoL-$variant-$version-native-macOS.zip"
ditto -c -k --keepParent "$app" "$out"
unzip -tq "$out"
echo "$out"
