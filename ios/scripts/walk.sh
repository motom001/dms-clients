#!/usr/bin/env bash
# Builds the app and walks through its screens in a simulator: scripts/walk.sh <id of the simulator>
#
# Sometimes a simulator does not know the test program yet that was just installed, or is too slow to start it. Only
# then, before any test has run, it tries again, up to three times, in a freshly started simulator. A test that fails stays failed.
set -euo pipefail
simulator="${1:?id of the simulator}"
cd "$(dirname "$0")/.."
xcode() {
  xcodebuild "$@" -quiet -project Ablago.xcodeproj -scheme Ablago -destination "platform=iOS Simulator,id=$simulator"
}
mkdir -p build
xcode build-for-testing -IDEBuildingContinueBuildingAfterErrors=YES
for try in 1 2 3; do
  rm -rf build/test.xcresult
  xcode test-without-building -resultBundlePath build/test.xcresult 2>&1 | tee build/test.log && exit 0
  grep -qE "Failed to install or launch the test runner|The test runner failed to initialize for UI testing" build/test.log || exit 1
  echo "::warning::The simulator did not start the test program (try $try)"
  xcrun simctl shutdown "$simulator" || true
  xcrun simctl bootstatus "$simulator" -b > /dev/null
done
exit 1
