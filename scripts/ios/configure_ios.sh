#!/usr/bin/env bash
# Prepares the generated ios/ project for Musify on iPhone and iPad.
# Run from the repository root after `flutter create --platforms=ios .`.
set -euo pipefail

PLIST=ios/Runner/Info.plist
PB=/usr/libexec/PlistBuddy
MIN_IOS=15.0

set_key() { # key type value
  $PB -c "Delete :$1" "$PLIST" >/dev/null 2>&1 || true
  $PB -c "Add :$1 $2 $3" "$PLIST"
}

# App name on the Home Screen.
set_key CFBundleDisplayName string Musify

# Keep playing when the app is in the background or the screen is locked
# (needed by audio_service / just_audio).
$PB -c "Delete :UIBackgroundModes" "$PLIST" >/dev/null 2>&1 || true
$PB -c "Add :UIBackgroundModes array" "$PLIST"
$PB -c "Add :UIBackgroundModes:0 string audio" "$PLIST"

# Full iPad support: every orientation, Split View and Slide Over.
set_key UIRequiresFullScreen bool false
$PB -c "Delete :UISupportedInterfaceOrientations~ipad" "$PLIST" >/dev/null 2>&1 || true
$PB -c "Add :UISupportedInterfaceOrientations~ipad array" "$PLIST"
i=0
for o in Portrait PortraitUpsideDown LandscapeLeft LandscapeRight; do
  $PB -c "Add :UISupportedInterfaceOrientations~ipad:$i string UIInterfaceOrientation$o" "$PLIST"
  i=$((i + 1))
done

# musify://playlist/... links, as on Android.
$PB -c "Delete :CFBundleURLTypes" "$PLIST" >/dev/null 2>&1 || true
$PB -c "Add :CFBundleURLTypes array" "$PLIST"
$PB -c "Add :CFBundleURLTypes:0 dict" "$PLIST"
$PB -c "Add :CFBundleURLTypes:0:CFBundleURLName string com.gokadzev.musify" "$PLIST"
$PB -c "Add :CFBundleURLTypes:0:CFBundleURLSchemes array" "$PLIST"
$PB -c "Add :CFBundleURLTypes:0:CFBundleURLSchemes:0 string musify" "$PLIST"

# Show downloaded/offline songs in the Files app, and allow local imports.
set_key UIFileSharingEnabled bool true
set_key LSSupportsOpeningDocumentsInPlace bool true

# Streams come from many hosts over HTTP(S); media loads must not be blocked.
$PB -c "Delete :NSAppTransportSecurity" "$PLIST" >/dev/null 2>&1 || true
$PB -c "Add :NSAppTransportSecurity dict" "$PLIST"
$PB -c "Add :NSAppTransportSecurity:NSAllowsArbitraryLoadsForMedia bool true" "$PLIST"
# just_audio sends request headers through a local 127.0.0.1 proxy.
$PB -c "Add :NSAppTransportSecurity:NSAllowsLocalNetworking bool true" "$PLIST"

# Local network prompt text (local sync / proxy features).
set_key NSLocalNetworkUsageDescription string "Musify uses the local network to sync with your other devices."

set_key ITSAppUsesNonExemptEncryption bool false

# Minimum iOS version for the plugins Musify uses.
if [ -f ios/Podfile ]; then
  sed -i '' -E "s/^#? *platform :ios, '[0-9.]+'/platform :ios, '$MIN_IOS'/" ios/Podfile
  grep -q "^platform :ios" ios/Podfile || sed -i '' "1s/^/platform :ios, '$MIN_IOS'\n/" ios/Podfile
fi
sed -i '' -E "s/IPHONEOS_DEPLOYMENT_TARGET = [0-9.]+;/IPHONEOS_DEPLOYMENT_TARGET = $MIN_IOS;/g" \
  ios/Runner.xcodeproj/project.pbxproj
# 1 = iPhone, 2 = iPad.
sed -i '' -E 's/TARGETED_DEVICE_FAMILY = "?[0-9,]+"?;/TARGETED_DEVICE_FAMILY = "1,2";/g' \
  ios/Runner.xcodeproj/project.pbxproj

# Use the Musify icon instead of the Flutter placeholder.
ICON=assets/icons/ic_launcher.png
SET=ios/Runner/Assets.xcassets/AppIcon.appiconset
if [ -f "$ICON" ] && [ -d "$SET" ]; then
  for f in "$SET"/*.png; do
    size=$(sips -g pixelWidth "$f" | awk '/pixelWidth/ {print $2}')
    sips -s format png -z "$size" "$size" "$ICON" --out "$f" >/dev/null
  done
  # The App Store-size icon must not have transparency.
  big="$SET/Icon-App-1024x1024@1x.png"
  if [ -f "$big" ]; then
    sips -s format jpeg "$big" --out /tmp/icon.jpg >/dev/null
    sips -s format png /tmp/icon.jpg --out "$big" >/dev/null
  fi
fi

echo "iOS project configured."
