#!/bin/bash
# Build TypeSpeed and (optionally) install it to /Applications.
#
#   ./build.sh            build a Debug .app into ./build
#   ./build.sh release    build Release
#   ./build.sh install    build Release and copy to /Applications
set -euo pipefail

cd "$(dirname "$0")"

DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export DEVELOPER_DIR

CONFIG="Debug"
INSTALL=0
case "${1:-}" in
  release) CONFIG="Release" ;;
  install) CONFIG="Release"; INSTALL=1 ;;
  ""|debug) ;;
  *) echo "unknown argument: $1"; exit 1 ;;
esac

echo "Building TypeSpeed ($CONFIG) with Xcode at $DEVELOPER_DIR"

xcodebuild \
  -project TypeSpeed.xcodeproj \
  -scheme TypeSpeed \
  -configuration "$CONFIG" \
  -derivedDataPath build \
  CODE_SIGN_IDENTITY=- \
  CODE_SIGN_STYLE=Manual \
  PROVISIONING_PROFILE_SPECIFIER= \
  CODE_SIGNING_REQUIRED=YES \
  CODE_SIGNING_ALLOWED=YES \
  build

APP="build/Build/Products/$CONFIG/TypeSpeed.app"
echo "Built: $APP"

if [ "$INSTALL" -eq 1 ]; then
  echo "Installing to /Applications/TypeSpeed.app"
  rm -rf "/Applications/TypeSpeed.app"
  cp -R "$APP" "/Applications/TypeSpeed.app"
  echo "Done. Launch it from /Applications, then grant Input Monitoring."
fi
