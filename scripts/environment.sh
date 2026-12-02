#!/bin/bash
# Source from the other scripts. Never changes the global xcode-select setting.
set -euo pipefail
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Build products stay outside the repo and outside iCloud/File Provider folders:
# Finder metadata injected there makes code signing reject the app bundle.
tmp_root="${TMPDIR:-/tmp}"
export VIEFINDER_BUILD_ROOT="${VIEFINDER_BUILD_ROOT:-${tmp_root%/}/VieFinderBuild}"
export VIEFINDER_DERIVED_DATA="$VIEFINDER_BUILD_ROOT/DerivedData"
export VIEFINDER_DIST_DIR="${VIEFINDER_DIST_DIR:-$HOME/Library/Developer/VieFinderReleases}"
if [[ -z "${DEVELOPER_DIR:-}" ]]; then
  selected="$(xcode-select -p)"
  if [[ "$selected" == */CommandLineTools && -d /Applications/Xcode.app/Contents/Developer ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
  fi
fi
# Release signing: a "Developer ID Application" certificate in the keychain makes Release builds
# distributable (timestamped, notarizable); without one they stay ad-hoc. The notary profile is
# created once with: xcrun notarytool store-credentials VieFinder --apple-id <id> --team-id <team>
export VIEFINDER_NOTARY_PROFILE="${VIEFINDER_NOTARY_PROFILE:-VieFinder}"
developer_id_line="$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 '"Developer ID Application: ' || true)"
if [[ -n "$developer_id_line" ]]; then
  export VIEFINDER_SIGN_IDENTITY="$(awk '{print $2}' <<<"$developer_id_line")"
  export VIEFINDER_TEAM_ID="$(sed -E 's/.*\(([A-Z0-9]{10})\)".*/\1/' <<<"$developer_id_line")"
else
  export VIEFINDER_SIGN_IDENTITY="-" VIEFINDER_TEAM_ID=""
fi
cd "$PROJECT_ROOT"
