#!/bin/bash
# Install the Release build as the only copy of VieFinder.
#
#   ./scripts/build.sh Release && ./scripts/install.sh [path/to/VieFinder.app]
#
# Quits VieFinder normally (never force-quits), moves the old /Applications/VieFinder.app to the
# Trash (recoverable with Put Back; no install backups are kept), copies the new build, verifies it,
# refreshes LaunchServices so only /Applications/VieFinder.app stays registered, then deletes the
# temporary DerivedData. The Trash is never emptied.
source "$(dirname "$0")/environment.sh"
src="${1:-$VIEFINDER_DERIVED_DATA/Build/Products/Release/VieFinder.app}"
official=/Applications/VieFinder.app
# VIEFINDER_INSTALL_PATH is only for trying the script without touching the official copy.
dest="${VIEFINDER_INSTALL_PATH:-$official}"
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
[[ -d "$src" ]] || { echo "ERROR: $src not found; run ./scripts/build.sh Release first" >&2; exit 1; }
codesign --verify --deep --strict "$src"

if [[ "$dest" == "$official" ]] && pgrep -xq VieFinder; then
  echo "Quitting VieFinder…"
  osascript -e 'tell application "VieFinder" to quit' >/dev/null 2>&1 || true
  for _ in {1..30}; do pgrep -xq VieFinder || break; sleep 1; done
  if pgrep -xq VieFinder; then
    echo "ERROR: VieFinder is still running (pending operation or dialog?). Quit it, then retry." >&2
    exit 1
  fi
fi

if [[ -e "$dest" ]]; then
  echo "Moving the old $dest to the Trash"
  /usr/bin/trash "$dest"
fi
ditto "$src" "$dest"
codesign --verify --deep --strict "$dest"
diff -rq "$src" "$dest"

# Keep only the official copy registered with LaunchServices.
if [[ "$dest" == "$official" ]]; then
  sleep 2  # LaunchServices records the Trash move asynchronously.
  "$lsregister" -dump 2>/dev/null | sed -nE 's/^path: +(.*\/(VieFinder|CaseFinder)\.app) \(0x[0-9a-f]+\)$/\1/p' | sort -u |
    while IFS= read -r stale; do
      [[ "$stale" == "$dest" ]] || "$lsregister" -u "$stale" 2>/dev/null || true
    done
  "$lsregister" -f "$dest"
fi

rm -rf "$VIEFINDER_DERIVED_DATA"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$dest/Contents/Info.plist")"
build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$dest/Contents/Info.plist")"
echo "Installed VieFinder $version ($build) at $dest"
