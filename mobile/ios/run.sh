#!/bin/sh
# Usage: run.sh BOOTED_SIMULATOR_UDID LOCAL_SESSION_URL
set -eu
cd "$(dirname "$0")"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
app="$stage/Vela.app"
mkdir "$app"
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun --sdk iphonesimulator swiftc -target "$(uname -m)-apple-ios16.0-simulator" -sdk "$sdk" \
    ../VelaSurface.swift ../VelaViewController.swift Launcher.swift -o "$app/Vela"
plist="$app/Info.plist"
plutil -create xml1 "$plist"
plutil -insert CFBundleExecutable -string Vela "$plist"
plutil -insert CFBundleIdentifier -string ui.vela.preview "$plist"
plutil -insert CFBundleName -string Vela "$plist"
plutil -insert CFBundleVersion -string 1 "$plist"
plutil -insert CFBundlePackageType -string APPL "$plist"
plutil -insert UILaunchScreen -dictionary "$plist"
plutil -insert NSAppTransportSecurity -dictionary "$plist"
plutil -insert NSAppTransportSecurity.NSAllowsLocalNetworking -bool YES "$plist"
codesign -s - "$app"
xcrun simctl install "$1" "$app"
SIMCTL_CHILD_VELA_SESSION="$2" xcrun simctl launch --terminate-running-process "$1" ui.vela.preview
