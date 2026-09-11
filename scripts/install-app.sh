#!/bin/bash
# Installs the stable Flow into /Applications.
#
# Flow is used to plan and build changes to Flow, so the copy you rely on must
# not be the copy that gets replaced every time you rebuild. This installs the
# Release build, which:
#
#   - is named Flow, bundle id com.flow.Flow
#   - keeps its plans in ~/Library/Application Support/Flow
#
# The Debug build is a separate app — "Flow Dev", com.flow.Flow.dev — with its
# own library under Flow-dev. The two run side by side and cannot disturb each
# other's plans.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
DEST="/Applications/Flow.app"

command -v xcodegen >/dev/null || { echo "Install XcodeGen: brew install xcodegen"; exit 1; }

echo "==> Generating the project"
"$REPO/scripts/generate.sh" >/dev/null

echo "==> Building flow-mcp"
swift build -c release --package-path "$REPO"

echo "==> Building Flow (Release)"
xcodebuild \
  -project "$REPO/App/Flow.xcodeproj" \
  -scheme Flow \
  -configuration Release \
  -destination 'platform=macOS,arch=arm64' \
  -skipPackagePluginValidation \
  build >/dev/null

BUILT="$(find "$HOME/Library/Developer/Xcode/DerivedData" \
  -maxdepth 5 -path '*Flow-*/Build/Products/Release/Flow.app' -print -quit)"
[ -n "$BUILT" ] || { echo "Could not find the Release build."; exit 1; }

if pgrep -x Flow >/dev/null; then
  echo "==> Quitting the running Flow"
  osascript -e 'quit app "Flow"' || true
  # Give it a moment to write anything it was holding.
  for _ in $(seq 1 20); do pgrep -x Flow >/dev/null || break; sleep 0.5; done
fi

echo "==> Installing to $DEST"
rm -rf "$DEST"
cp -R "$BUILT" "$DEST"

# Read the version from the bundle, never by running the binary. Flow is a
# SwiftUI app and does not read its arguments, so "Flow --version" starts the
# app and blocks here for ever.
VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" \
  "$DEST/Contents/Info.plist" 2>/dev/null || true)"

echo
echo "Installed Flow ${VERSION:-(no version in the bundle)}"
echo "  stable : $DEST            plans in ~/Library/Application Support/Flow"
echo "  dev    : Debug build       plans in ~/Library/Application Support/Flow-dev"
echo
echo "Open the stable app with:  open $DEST"
