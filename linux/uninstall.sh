#!/usr/bin/env bash
# Fontra Pak — Linux uninstaller
# Removes all files created by install.sh; optionally keeps user config/data.

set -euo pipefail

: "${XDG_DATA_HOME:=$HOME/.local/share}"
: "${XDG_CONFIG_HOME:=$HOME/.config}"
: "${XDG_BIN_HOME:=$HOME/.local/bin}"

INSTALL_DIR="${XDG_DATA_HOME}/fontra-pak"
CONFIG_DIR="${XDG_CONFIG_HOME}/fontra-pak"
LAUNCHER="${XDG_BIN_HOME}/fontra-pak"
DESKTOP_FILE="${XDG_DATA_HOME}/applications/xyz.fontra.FontraPak.desktop"
MIME_FILE="${XDG_DATA_HOME}/mime/packages/xyz.fontra.FontraPak-mimetypes.xml"
APP_ID="xyz.fontra.FontraPak"

info()    { echo "  → $*"; }
success() { echo "  ✓ $*"; }

echo ""
echo "╔══════════════════════════════════════╗"
echo "║     Fontra Pak — Linux Uninstaller   ║"
echo "╚══════════════════════════════════════╝"
echo ""

# Ask whether to keep config
KEEP_CONFIG=true
if [[ "${1:-}" == "--purge" ]]; then
    KEEP_CONFIG=false
else
    echo "  Tip: run with --purge to also remove ~/.config/fontra-pak"
    echo ""
fi

# Remove launcher
[[ -f "${LAUNCHER}" ]] && { rm -f "${LAUNCHER}"; success "Removed launcher ${LAUNCHER}"; }

# Remove desktop entry
[[ -f "${DESKTOP_FILE}" ]] && { rm -f "${DESKTOP_FILE}"; success "Removed desktop entry"; }
update-desktop-database "${XDG_DATA_HOME}/applications" 2>/dev/null || true

# Remove MIME definitions
[[ -f "${MIME_FILE}" ]] && { rm -f "${MIME_FILE}"; success "Removed MIME definitions"; }
update-mime-database "${XDG_DATA_HOME}/mime" 2>/dev/null || true

# Remove icons
for size in scalable 256x256 128x128 64x64; do
    icon_png="${XDG_DATA_HOME}/icons/hicolor/${size}/apps/${APP_ID}.png"
    icon_svg="${XDG_DATA_HOME}/icons/hicolor/${size}/apps/${APP_ID}.svg"
    [[ -f "${icon_png}" ]] && rm -f "${icon_png}"
    [[ -f "${icon_svg}" ]] && rm -f "${icon_svg}"
done
gtk-update-icon-cache -qf "${XDG_DATA_HOME}/icons/hicolor" 2>/dev/null || true
success "Removed icons"

# Remove application files (keeps config unless --purge)
[[ -d "${INSTALL_DIR}" ]] && { rm -rf "${INSTALL_DIR}"; success "Removed ${INSTALL_DIR}"; }

if [[ "${KEEP_CONFIG}" == false ]]; then
    [[ -d "${CONFIG_DIR}" ]] && { rm -rf "${CONFIG_DIR}"; success "Removed config ${CONFIG_DIR}"; }
else
    info "Kept config directory ${CONFIG_DIR} (use --purge to remove)"
fi

echo ""
echo "  ✅ Fontra Pak uninstalled."
echo ""
