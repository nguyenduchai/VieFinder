#!/bin/bash
# Finalise a build: clean Release build, tests, install as the only /Applications/VieFinder.app,
# DMG, then the Latest GitHub release with the DMG and its .sha256.
#
#   ./scripts/release.sh [-n highlights.md] [-t "commit trailer"] [-f "PR footer line"]
#
# Start from a clean main that matches origin/main (publish your changes first with publish.sh).
# If the current build number already has a release, CURRENT_PROJECT_VERSION is bumped by one and
# that bump is published through publish.sh before the release is created, so the tag always
# points at the exact source on main. -n adds your own highlights above the generated notes.
source "$(dirname "$0")/environment.sh"
trap 'echo "ERROR: release.sh failed at line $LINENO" >&2' ERR
repo=nguyenduchai/VieFinder
pbxproj=VieFinder.xcodeproj/project.pbxproj
highlights="" trailer="" footer=""
while getopts "n:t:f:" opt; do
  case "$opt" in
    n) highlights="$OPTARG" ;;
    t) trailer="$OPTARG" ;;
    f) footer="$OPTARG" ;;
    *) echo "Usage: scripts/release.sh [-n highlights.md] [-t trailer] [-f footer]" >&2; exit 2 ;;
  esac
done
[[ -z "$highlights" || -f "$highlights" ]] || { echo "ERROR: $highlights not found" >&2; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "ERROR: gh is not signed in (gh auth login)" >&2; exit 1; }

# The release must be built from source that is already on GitHub.
git fetch --quiet --tags origin main
[[ "$(git branch --show-current)" == main ]] || { echo "ERROR: switch to main first" >&2; exit 1; }
[[ -z "$(git status --porcelain)" ]] || { echo "ERROR: uncommitted changes; run scripts/publish.sh first" >&2; exit 1; }
[[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] ||
  { echo "ERROR: main differs from origin/main; pull or publish first" >&2; exit 1; }

setting() { grep -m1 -E "^\s*$1 = " "$pbxproj" | sed -E "s/.*= \"?([^\";]+)\"?;.*/\1/"; }
version="$(setting MARKETING_VERSION)"
build="$(setting CURRENT_PROJECT_VERSION)"
bumped=false
if gh release view "v$version-build.$build" --repo "$repo" >/dev/null 2>&1 ||
   git rev-parse -q --verify "refs/tags/v$version-build.$build" >/dev/null; then
  build=$((build + 1))
  sed -i '' -E "s/(CURRENT_PROJECT_VERSION = )[0-9]+;/\1$build;/" "$pbxproj"
  plutil -lint -s "$pbxproj"
  bumped=true
  echo "Build number bumped to $build"
fi
tag="v$version-build.$build"
title="VieFinder $version (build $build)"

./scripts/build.sh Release
./scripts/check.sh
./scripts/install.sh
dmg="$VIEFINDER_DIST_DIR/VieFinder-$version-$build.dmg"
# A DMG left by an earlier, unreleased attempt for this build is replaced.
for old in "$dmg" "$dmg.sha256"; do [[ ! -e "$old" ]] || /usr/bin/trash "$old"; done
./scripts/make-dmg.sh
[[ -f "$dmg" && -f "$dmg.sha256" ]] || { echo "ERROR: $dmg or its .sha256 is missing" >&2; exit 1; }

if $bumped; then
  msg="Bump build number to $build for $title"
  [[ -n "$trailer" ]] && msg+=$'\n\n'"$trailer"
  extra=(); [[ -n "$footer" ]] && extra=(-f "$footer")
  ./scripts/publish.sh -m "$msg" -b "release/build-$build" ${extra[@]+"${extra[@]}"}
fi

previous="$(git describe --tags --abbrev=0 --match 'v*-build.*' HEAD 2>/dev/null || true)"
if xcrun stapler validate -q "$dmg" 2>/dev/null; then
  first_open="2. Bản này ký Developer ID và đã được Apple notarize, mở được ngay."
else
  echo "WARNING: $(basename "$dmg") is not notarized; the notes explain how to open it the first time" >&2
  first_open="2. Bản này chưa được Apple notarize. Lần đầu mở, macOS sẽ chặn: vào **Cài đặt hệ thống → Quyền riêng tư & Bảo mật** và bấm **Vẫn mở**, hoặc chạy:

   \`\`\`bash
   xattr -dr com.apple.quarantine /Applications/VieFinder.app
   \`\`\`"
fi
notes="$(mktemp "${TMPDIR:-/tmp}/viefinder-notes.XXXXXX")"
trap 'rm -f "$notes"' EXIT
{
  [[ -n "$highlights" ]] && { cat "$highlights"; echo; }
  echo "## Thay đổi"
  echo
  if [[ -n "$previous" ]]; then
    git log --reverse --no-merges --format='- %s' "$previous..HEAD" | grep -v '^- Bump build number' || echo "- Build lại, không đổi mã nguồn"
  else
    echo "- Bản phát hành đầu tiên trên GitHub"
  fi
  cat <<EOF

## Cài đặt

1. Tải \`$(basename "$dmg")\`, mở DMG và kéo **VieFinder** vào **Applications** (thay bản cũ nếu có).
$first_open

SHA-256: \`$(cut -d' ' -f1 "$dmg.sha256")\`

Yêu cầu macOS 14 trở lên.
EOF
} >"$notes"

gh release create "$tag" "$dmg" "$dmg.sha256" --repo "$repo" --target "$(git rev-parse HEAD)" \
  --title "$title" --notes-file "$notes" --latest
git fetch --quiet --tags origin
echo "Released $title: $(gh release view "$tag" --repo "$repo" --json url --jq .url)"
