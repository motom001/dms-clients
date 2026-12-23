#!/usr/bin/env bash
# Builds the app for the App Store and packs it as ios/build/Ablago.xcarchive.
#
#   scripts/archive.sh <team id> <build number>
#
# The archive is signed only locally, with the final permissions inside; Apple's certificate comes on export
# (.github/workflows/ios-testflight.yml). So building needs neither a development certificate nor a registered device.
set -euo pipefail
team="${1:?team id}"
build="${2:?build number}"
cd "$(dirname "$0")/.."
archive=build/Ablago.xcarchive
rm -rf "$archive"

xcodebuild archive -quiet -project Ablago.xcodeproj -scheme Ablago -destination 'generic/platform=iOS' \
  -archivePath "$archive" MARKETING_VERSION="$(tr -d '[:space:]' < VERSION)" CURRENT_PROJECT_VERSION="$build" \
  DEVELOPMENT_TEAM="$team" CODE_SIGNING_ALLOWED=NO

app="$archive/Products/Applications/Ablago.app"
sign() { # <bundle> <entitlements> <bundle id>
  local rights="build/$2"
  sed "s/\$(AppIdentifierPrefix)/$team./" "Config/$2" > "$rights"
  /usr/libexec/PlistBuddy -c "Add :application-identifier string $team.$3" \
    -c "Add :com.apple.developer.team-identifier string $team" "$rights"
  codesign --force --sign - --entitlements "$rights" --generate-entitlement-der "$1"
}
sign "$app/PlugIns/AblagoShare.appex" Share.entitlements app.ablago.clients.ios.share
sign "$app" App.entitlements app.ablago.clients.ios
codesign --verify --deep --strict "$app"

/usr/libexec/PlistBuddy -c "Add :ApplicationProperties:Team string $team" "$archive/Info.plist" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Set :ApplicationProperties:Team $team" "$archive/Info.plist"
echo "$archive: version $(cat VERSION), build $build"
