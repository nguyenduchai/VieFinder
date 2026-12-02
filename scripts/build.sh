#!/bin/bash
# Clean build of VieFinder.app, ad-hoc signed.
#
#   ./scripts/build.sh [Debug|Release]      (default: Release)
#
# Every build starts from an empty DerivedData so no stale products are tested or installed.
source "$(dirname "$0")/environment.sh"
configuration="${1:-Release}"
if [[ "$configuration" != Debug && "$configuration" != Release ]]; then
  echo "Usage: scripts/build.sh [Debug|Release]" >&2
  exit 2
fi
rm -rf "$VIEFINDER_DERIVED_DATA"
mkdir -p "$VIEFINDER_BUILD_ROOT"
log="$VIEFINDER_BUILD_ROOT/build-$configuration.log"
echo "Building $configuration (log: $log)…"
if ! xcodebuild -project VieFinder.xcodeproj -scheme VieFinder -configuration "$configuration" \
  -destination 'platform=macOS' -derivedDataPath "$VIEFINDER_DERIVED_DATA" \
  CODE_SIGN_IDENTITY=- build >"$log" 2>&1; then
  grep -E " error:|BUILD FAILED" "$log" | tail -20 >&2
  exit 1
fi
app="$VIEFINDER_DERIVED_DATA/Build/Products/$configuration/VieFinder.app"
codesign --verify --deep --strict "$app"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$app/Contents/Info.plist")"
echo "BUILD SUCCEEDED"
echo "App: $app"
echo "Version: $version ($build) · $(lipo -archs "$app/Contents/MacOS/VieFinder")"
