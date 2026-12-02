#!/bin/bash
# Package VieFinder into a versioned DMG with a .sha256 file and verify it.
#
#   ./scripts/make-dmg.sh [path/to/VieFinder.app]     (default: /Applications/VieFinder.app)
#
# The DMG is made from the official installed copy, so build, check and install first.
# Output: $VIEFINDER_DIST_DIR (default ~/Library/Developer/VieFinderReleases). Older DMGs there
# are moved to the Trash. When the app is signed with Developer ID, the DMG is signed too and, if
# the notary profile exists (environment.sh), notarized by Apple and stapled. An ad-hoc app gives
# an un-notarized DMG, so Gatekeeper asks the user to confirm on first open.
source "$(dirname "$0")/environment.sh"
trap 'echo "ERROR: make-dmg.sh failed at line $LINENO" >&2' ERR

app="${1:-/Applications/VieFinder.app}"
[[ -d "$app" ]] || { echo "ERROR: $app not found; run build.sh and install.sh first" >&2; exit 1; }
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$app/Contents/Info.plist")"
out="$VIEFINDER_DIST_DIR"
dmg="$out/VieFinder-$version-$build.dmg"
mkdir -p "$out"
[[ ! -e "$dmg" ]] || { echo "ERROR: $dmg already exists; bump CURRENT_PROJECT_VERSION or remove it" >&2; exit 1; }
codesign --verify --deep --strict "$app"

staging="$(mktemp -d "${TMPDIR:-/tmp}/viefinder-dmg.XXXXXX")"
mount=""
cleanup() { [[ -n "$mount" ]] && hdiutil detach -quiet "$mount" 2>/dev/null || true; rm -rf "${staging:?}"; }
trap cleanup EXIT

ditto "$app" "$staging/VieFinder.app"
ln -s /Applications "$staging/Applications"
hdiutil create -quiet -volname "VieFinder $version" -srcfolder "$staging" -format UDZO -fs HFS+ "$dmg"

# Verify the image and the app inside it, byte for byte against the source.
hdiutil verify -quiet "$dmg"
mount="$(mktemp -d "${TMPDIR:-/tmp}/viefinder-mount.XXXXXX")"
hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$mount" "$dmg"
codesign --verify --deep --strict "$mount/VieFinder.app"
diff -rq "$app" "$mount/VieFinder.app"
[[ -L "$mount/Applications" ]]
hdiutil detach -quiet "$mount"; mount=""

# Notarize before hashing: stapling changes the DMG.
notarized=false
if codesign -dvv "$app" 2>&1 | grep -q '^Authority=Developer ID Application: '; then
  [[ "$VIEFINDER_SIGN_IDENTITY" != - ]] || { echo "ERROR: the app is Developer ID signed but that certificate is missing" >&2; exit 1; }
  codesign --force --sign "$VIEFINDER_SIGN_IDENTITY" --timestamp "$dmg"
  if xcrun notarytool history --keychain-profile "$VIEFINDER_NOTARY_PROFILE" >/dev/null 2>&1; then
    echo "Notarizing $(basename "$dmg") (usually 1–5 minutes)…"
    xcrun notarytool submit "$dmg" --keychain-profile "$VIEFINDER_NOTARY_PROFILE" --wait
    xcrun stapler staple -q "$dmg"
    xcrun stapler validate -q "$dmg"
    spctl --assess --type open --context context:primary-signature "$dmg"
    notarized=true
  else
    echo "WARNING: notary profile '$VIEFINDER_NOTARY_PROFILE' not found; the DMG is signed but not notarized" >&2
  fi
fi

(cd "$out" && shasum -a 256 "$(basename "$dmg")" > "$(basename "$dmg").sha256")
# Keep only the newest DMG.
find "$out" -maxdepth 1 -name 'VieFinder-*.dmg*' ! -name "$(basename "$dmg")" ! -name "$(basename "$dmg").sha256" \
  -exec /usr/bin/trash {} +
echo "DMG: $dmg"
echo "SHA-256: $(cut -d' ' -f1 "$dmg.sha256")"
echo "Notarized: $notarized"
