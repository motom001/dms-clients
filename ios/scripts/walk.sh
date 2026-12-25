#!/usr/bin/env bash
# Builds the app and walks through its screens in a simulator: scripts/walk.sh <id of the simulator>
#
# Sometimes a simulator does not know the test program yet that was just installed, or is too slow to start it. Only
# then, before any test has run, it tries again, up to three times, in a freshly started simulator. The same if xcodebuild
# itself crashes (signal 11, seen with Xcode 27.2) while no test has failed. A test that fails stays failed.
set -euo pipefail
simulator="${1:?id of the simulator}"
cd "$(dirname "$0")/.."
xcode() {
  xcodebuild "$@" -project Ablago.xcodeproj -scheme Ablago -destination "platform=iOS Simulator,id=$simulator"
}
mkdir -p build
# For the test of a bad line (UITests/ConnectionTests.swift); the simulator reaches the Mac under localhost.
scripts/pretend-ablago.py 18099 > build/pretend-ablago.log 2>&1 &
trap 'kill %1' EXIT
# Optimised like the real app: without it, checking a photographed page takes half a minute and more.
xcode build-for-testing -quiet -IDEBuildingContinueBuildingAfterErrors=YES SWIFT_OPTIMIZATION_LEVEL=-O
for try in 1 2 3; do
  rm -rf build/test.xcresult
  # A test that hangs ends after ten minutes and says so, instead of taking the whole run with it.
  code=0
  xcode test-without-building -test-timeouts-enabled YES -default-test-execution-time-allowance 600 \
    -maximum-test-execution-time-allowance 600 -resultBundlePath build/test.xcresult 2>&1 | tee build/test.log || code=$?
  if [ "$code" = 0 ]; then exit 0; fi
  xcrun xcresulttool get test-results summary --path build/test.xcresult \
    | jq -r '.testFailures[]? | "::error::\(.testName): \(.failureText)"' || true
  if [ "$code" = 139 ] && ! grep -qE "Test Case .* failed" build/test.log; then
    echo "::warning::xcodebuild itself crashed (try $try)"
  else
    grep -qE "Failed to install or launch the test runner|The test runner failed to initialize for UI testing" build/test.log || exit 1
    echo "::warning::The simulator did not start the test program (try $try)"
  fi
  xcrun simctl shutdown "$simulator" || true
  xcrun simctl bootstatus "$simulator" -b > /dev/null
done
exit 1
