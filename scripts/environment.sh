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
cd "$PROJECT_ROOT"
