#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

cd "$PROJECT_ROOT"

VERSION="${VERSION:-1.1.1}"
BUNDLE_NAME="WinMac VM"
DIST_DIR="$PROJECT_ROOT/dist"
APP_BUNDLE="$DIST_DIR/${BUNDLE_NAME}.app"
DMG_NAME="WinMacVM-${VERSION}-arm64.dmg"
DMG_PATH="$DIST_DIR/${DMG_NAME}"
STAGING_DIR="$(mktemp -d /tmp/winmac-dmg.XXXXXX)"

cleanup() {
    rm -rf "$STAGING_DIR"
}
trap cleanup EXIT

if [[ ! -d "$APP_BUNDLE" ]]; then
    echo "==> App bundle not found; running build-app.sh first..."
    "$SCRIPT_DIR/build-app.sh"
fi

echo "==> Preparing DMG staging directory..."
cp -R "$APP_BUNDLE" "$STAGING_DIR/${BUNDLE_NAME}.app"
ln -s /Applications "$STAGING_DIR/Applications"

cat > "$STAGING_DIR/LEIA-ME.txt" <<'EOF'
WinMac VM — Virtualize Windows 11 ARM64 e Linux ARM64 no Mac Apple Silicon
Autor: Professor Rafael Selvagio

INSTALAÇÃO VIA HOMEBREW (RECOMENDADO):
  brew install --cask --force professor-rafael-selvagio/winmac-vm/winmac-vm

INSTALAÇÃO MANUAL PELO DMG:
1. Arraste "WinMac VM.app" para a pasta "Applications" (Aplicativos).
2. Instale o QEMU pelo Terminal (caso ainda não tenha):
   brew install qemu
3. Abra "WinMac VM.app" na pasta Aplicativos.
   (Na primeira vez, se o macOS avisar sobre desenvolvedor não verificado,
   vá em Ajustes do Sistema -> Privacidade e Segurança -> Abrir Mesmo Assim,
   ou execute: xattr -cr "/Applications/WinMac VM.app")

Documentação completa:
https://professor-rafael-selvagio.github.io/winmac-vm/
EOF

echo "==> Building compressed DMG at $DMG_PATH..."
rm -f "$DMG_PATH"
hdiutil create \
    -volname "$BUNDLE_NAME" \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH"

echo "==> Generating SHA-256 checksum..."
shasum -a 256 "$DMG_PATH" > "${DMG_PATH}.sha256"
cat "${DMG_PATH}.sha256"

echo ""
echo "============================================================"
echo "Instalador DMG criado com sucesso!"
echo "Arquivo: $DMG_PATH"
echo "============================================================"
