#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

cd "$PROJECT_ROOT"

EXECUTABLE_NAME="WindowsForMac"
BUNDLE_NAME="WinMac VM"
DIST_DIR="$PROJECT_ROOT/dist"
APP_BUNDLE="$DIST_DIR/${BUNDLE_NAME}.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
SCRATCH_PATH="${SCRATCH_PATH:-$PROJECT_ROOT/.build}"
BINARY_SOURCE="$SCRATCH_PATH/release/${EXECUTABLE_NAME}"
INFO_PLIST_SOURCE="$PROJECT_ROOT/Resources/Info.plist"
ENTITLEMENTS_SOURCE="$PROJECT_ROOT/Resources/WindowsForMac.entitlements"

echo "==> Building ${EXECUTABLE_NAME} (release)..."
# shellcheck disable=SC2086
swift build -c release --scratch-path "$SCRATCH_PATH" ${SWIFT_BUILD_EXTRA_ARGS:-}

if [[ ! -f "$BINARY_SOURCE" ]]; then
    echo "Error: Release binary not found at $BINARY_SOURCE" >&2
    exit 1
fi

echo "==> Assembling app bundle at $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BINARY_SOURCE" "$MACOS_DIR/${EXECUTABLE_NAME}"
chmod +x "$MACOS_DIR/${EXECUTABLE_NAME}"
cp "$INFO_PLIST_SOURCE" "$CONTENTS_DIR/Info.plist"
if [[ -f "$PROJECT_ROOT/Resources/AppIcon.icns" ]]; then
    cp "$PROJECT_ROOT/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi
printf 'APPL????' > "$CONTENTS_DIR/PkgInfo"

echo "==> Signing app bundle with entitlements..."
codesign --force --deep --sign - \
    --entitlements "$ENTITLEMENTS_SOURCE" \
    "$APP_BUNDLE"

echo "==> Verifying code signature..."
codesign --verify --verbose "$APP_BUNDLE"

echo "==> Inspecting applied entitlements..."
codesign -d --entitlements - "$APP_BUNDLE"

echo ""
echo "============================================================"
echo "Build concluído com sucesso!"
echo "App bundle: $APP_BUNDLE"
echo "Para abrir: open \"$APP_BUNDLE\""
echo "============================================================"
