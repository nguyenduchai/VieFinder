#!/bin/bash
# Localization check + clean unit test run. Add --ui to include the native UI tests
# (they need a logged-in graphical session with permission for Xcode UI automation).
#
#   ./scripts/check.sh [--ui]
source "$(dirname "$0")/environment.sh"
only=(-only-testing:VieFinderTests)
[[ "${1:-}" == "--ui" ]] && only=()

python3 scripts/check-localization.py

test_root="$VIEFINDER_BUILD_ROOT/test"
rm -rf "$test_root"
mkdir -p "$test_root"
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
cleanup() {
  # Drop the test build and its LaunchServices record so only the installed app stays registered.
  "$lsregister" -u "$test_root/DerivedData/Build/Products/Debug/VieFinder.app" 2>/dev/null || true
  rm -rf "$test_root"
}
trap cleanup EXIT
log="$VIEFINDER_BUILD_ROOT/test.log"
echo "Running tests (log: $log)…"
status=0
xcodebuild -project VieFinder.xcodeproj -scheme VieFinder -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath "$test_root/DerivedData" \
  -resultBundlePath "$test_root/result.xcresult" ${only[@]+"${only[@]}"} \
  CODE_SIGN_IDENTITY=- test >"$log" 2>&1 || status=$?
grep -E "Test run with|✘|TEST (SUCCEEDED|FAILED)" "$log" | tail -15
exit $status
