#!/usr/bin/env bash
# Fontra Pak — Linux installer (generic, any distro)
#
# XDG layout after install:
#   App:     $XDG_DATA_HOME/fontra-pak/        (~/.local/share/fontra-pak)
#   Config:  $XDG_CONFIG_HOME/fontra-pak/      (~/.config/fontra-pak)
#   Bin:     $XDG_BIN_HOME/fontra-pak          (~/.local/bin/fontra-pak)
#   Desktop: $XDG_DATA_HOME/applications/xyz.fontra.FontraPak.desktop
#   Icons:   $XDG_DATA_HOME/icons/hicolor/*/apps/xyz.fontra.FontraPak.*
#
# Pre-generated PNGs (optional):
#   Drop PNG files into linux/common/icons/ (see README there) to skip
#   SVG conversion. The installer uses them if present, otherwise falls
#   back to rsvg-convert / inkscape / ImageMagick convert.

set -euo pipefail

# ── Paths ─────────────────────────────────────────────────────────────────────
: "${XDG_DATA_HOME:=$HOME/.local/share}"
: "${XDG_CONFIG_HOME:=$HOME/.config}"
: "${XDG_BIN_HOME:=$HOME/.local/bin}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
COMMON_DIR="${SCRIPT_DIR}/common"
PNG_ICON_DIR="${COMMON_DIR}/icons"
SVG_ICON="${REPO_DIR}/icon/FontraIcon.svg"

INSTALL_DIR="${XDG_DATA_HOME}/fontra-pak"
CONFIG_DIR="${XDG_CONFIG_HOME}/fontra-pak"
VENV_DIR="${INSTALL_DIR}/.venv"
LAUNCHER="${XDG_BIN_HOME}/fontra-pak"
DESKTOP_FILE="${XDG_DATA_HOME}/applications/xyz.fontra.FontraPak.desktop"
MIME_DIR="${XDG_DATA_HOME}/mime"
APP_ID="xyz.fontra.FontraPak"

# ── Helpers ───────────────────────────────────────────────────────────────────
info()    { echo "  → $*"; }
success() { echo "  ✓ $*"; }
warn()    { echo "  ⚠ $*" >&2; }
die()     { echo "ERROR: $*" >&2; exit 1; }

require_cmd() {
    command -v "$1" >/dev/null 2>&1 \
        || die "'$1' is required but not found. Install it and retry."
}

# ── Pre-flight ────────────────────────────────────────────────────────────────
echo ""
echo "╔══════════════════════════════════════╗"
echo "║      Fontra Pak — Linux Installer    ║"
echo "╚══════════════════════════════════════╝"
echo ""

# Distro compatibility hint
if [[ -f /etc/os-release ]]; then
    # shellcheck source=/dev/null
    source /etc/os-release
    if [[ "${ID:-}" == "ubuntu" && "${VERSION_ID:-}" == "24.04" ]]; then
        warn "Ubuntu 24.04 ships PyQt6 6.6.1 — below the 6.8 minimum for the"
        warn "native Adwaita titlebar. pip will install the pinned 6.11 instead."
        warn "Ensure the Qt6 Wayland package is present:"
        warn "  sudo apt install qt6-wayland libqt6waylandclient6"
        echo ""
    fi
fi

# Python
require_cmd python3
PYTHON_VERSION=$(python3 -c 'import sys; print(f"{sys.version_info.major}.{sys.version_info.minor}")')
info "Python $PYTHON_VERSION found"
python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3,10) else 1)' \
    || die "Python 3.10 or newer is required (found $PYTHON_VERSION)"

# Node.js
require_cmd node
require_cmd npm
NODE_VERSION=$(node --version)
NPM_VERSION=$(npm --version)
info "Node.js ${NODE_VERSION} / npm ${NPM_VERSION} found"
node -e 'process.exit(parseInt(process.version.slice(1)) >= 18 ? 0 : 1)' \
    || die "Node.js 18 or newer is required (found ${NODE_VERSION})"

# ── Create directories ─────────────────────────────────────────────────────────
info "Creating directories..."
mkdir -p \
    "${INSTALL_DIR}" \
    "${CONFIG_DIR}" \
    "${XDG_BIN_HOME}" \
    "${XDG_DATA_HOME}/applications" \
    "${XDG_DATA_HOME}/icons/hicolor/scalable/apps" \
    "${XDG_DATA_HOME}/icons/hicolor/256x256/apps" \
    "${XDG_DATA_HOME}/icons/hicolor/128x128/apps" \
    "${XDG_DATA_HOME}/icons/hicolor/64x64/apps" \
    "${XDG_DATA_HOME}/icons/hicolor/48x48/apps" \
    "${XDG_DATA_HOME}/icons/hicolor/32x32/apps" \
    "${MIME_DIR}/packages"

# ── Copy application files ─────────────────────────────────────────────────────
info "Copying application files to ${INSTALL_DIR} ..."
rsync -a --delete \
    --exclude='.venv' \
    --exclude='venv' \
    --exclude='__pycache__' \
    --exclude='*.pyc' \
    --exclude='dist' \
    --exclude='build' \
    --exclude='*.egg-info' \
    --exclude='linux' \
    --exclude='macos' \
    --exclude='windows' \
    --exclude='tests' \
    --exclude='.git' \
    --exclude='node_modules' \
    "${REPO_DIR}/" "${INSTALL_DIR}/" 2>/dev/null \
    || { warn "rsync not found, falling back to cp"; cp -r "${REPO_DIR}/." "${INSTALL_DIR}/"; }

# ── Python virtualenv ──────────────────────────────────────────────────────────
# Use --system-site-packages if system PyQt6 >= 6.8 is available;
# the system Qt runtime then provides the native Adwaita titlebar plugin.
_USE_SITEPACKAGES=false
if python3 -c "
from importlib.metadata import version as _v
from packaging.version import Version
sys_ver = Version(_v('PyQt6'))
raise SystemExit(0 if sys_ver >= Version('6.8') else 1)
" 2>/dev/null; then
    _SYSTEM_PYQT6=$(python3 -c "from importlib.metadata import version; print(version('PyQt6'))" 2>/dev/null || echo "unknown")
    info "System PyQt6 ${_SYSTEM_PYQT6} >= 6.8 — venv will use system-site-packages"
    _USE_SITEPACKAGES=true
else
    info "System PyQt6 not found or < 6.8 — pip will install the pinned version"
fi

# Check for Adwaita Wayland decoration plugin (non-fatal)
_ADWAITA_FOUND=false
for _dir in /usr/lib64/qt6/plugins /usr/lib/qt6/plugins /usr/lib/x86_64-linux-gnu/qt6/plugins; do
    if [[ -f "${_dir}/wayland-decoration-client/libadwaita.so" ]]; then
        _ADWAITA_FOUND=true
        success "Adwaita Wayland plugin found (${_dir}/wayland-decoration-client/)"
        break
    fi
done
if [[ "${_ADWAITA_FOUND}" == false ]]; then
    warn "libadwaita.so Wayland decoration plugin not found — titlebar may not match GNOME theme."
    warn "  Fedora:        sudo dnf install qt6-qtwayland"
    warn "  Debian/Ubuntu: sudo apt install qt6-wayland"
fi

if [[ ! -d "${VENV_DIR}" ]]; then
    info "Creating virtual environment at ${VENV_DIR} ..."
    if [[ "${_USE_SITEPACKAGES}" == true ]]; then
        python3 -m venv --system-site-packages "${VENV_DIR}"
    else
        python3 -m venv "${VENV_DIR}"
    fi
fi

info "Installing Python dependencies..."
"${VENV_DIR}/bin/pip" install --quiet --upgrade pip
"${VENV_DIR}/bin/pip" install --quiet -r "${INSTALL_DIR}/requirements.txt"
success "Python dependencies installed"

# ── Node.js dependencies ───────────────────────────────────────────────────────
info "Installing Node.js dependencies (npm ci) ..."
(cd "${INSTALL_DIR}" && npm ci --silent)
success "Node.js dependencies installed"

# ── Launcher ──────────────────────────────────────────────────────────────────
info "Writing launcher to ${LAUNCHER} ..."
cat > "${LAUNCHER}" << LAUNCHER_EOF
#!/usr/bin/env bash
# Fontra Pak launcher — auto-generated by install.sh
FONTRA_PAK_INSTALL="${INSTALL_DIR}"
FONTRA_PAK_CONFIG="${CONFIG_DIR}"
export FONTRA_PAK_CONFIG

exec "\${FONTRA_PAK_INSTALL}/.venv/bin/python" \\
     "\${FONTRA_PAK_INSTALL}/FontraPakMain.py" "\$@"
LAUNCHER_EOF
chmod +x "${LAUNCHER}"
success "Launcher written"

# ── Icons ──────────────────────────────────────────────────────────────────────
info "Installing icons..."
ICON_DEST="${XDG_DATA_HOME}/icons/hicolor"

# 1. SVG (always)
if [[ -f "${SVG_ICON}" ]]; then
    cp "${SVG_ICON}" "${ICON_DEST}/scalable/apps/${APP_ID}.svg"
    success "Scalable SVG icon installed"
fi

# 2. PNGs: prefer pre-generated files in linux/common/icons/,
#    fall back to converting from SVG.
_svg_to_png() {
    local size="$1" dest="$2"
    if command -v rsvg-convert >/dev/null 2>&1; then
        rsvg-convert -w "$size" -h "$size" "${SVG_ICON}" -o "${dest}"
    elif command -v inkscape >/dev/null 2>&1; then
        inkscape --export-type=png \
                 --export-width="$size" --export-height="$size" \
                 --export-filename="${dest}" "${SVG_ICON}" >/dev/null 2>&1
    elif command -v convert >/dev/null 2>&1; then
        convert -background none -resize "${size}x${size}" "${SVG_ICON}" "${dest}" 2>/dev/null
    else
        return 1
    fi
}

_PNG_TOOL=""
command -v rsvg-convert >/dev/null 2>&1 && _PNG_TOOL="rsvg-convert"
[[ -z "${_PNG_TOOL}" ]] && command -v inkscape >/dev/null 2>&1 && _PNG_TOOL="inkscape"
[[ -z "${_PNG_TOOL}" ]] && command -v convert  >/dev/null 2>&1 && _PNG_TOOL="convert (ImageMagick)"

for size in 256 128 64 48 32; do
    dest_dir="${ICON_DEST}/${size}x${size}/apps"
    dest="${dest_dir}/${APP_ID}.png"
    prebuilt="${PNG_ICON_DIR}/${size}x${size}.png"

    if [[ -f "${prebuilt}" ]]; then
        cp "${prebuilt}" "${dest}"
        success "${size}×${size} PNG installed (pre-built)"
    elif [[ -n "${_PNG_TOOL}" && -f "${SVG_ICON}" ]]; then
        if _svg_to_png "${size}" "${dest}"; then
            success "${size}×${size} PNG generated via ${_PNG_TOOL}"
        else
            warn "Failed to generate ${size}×${size} PNG"
        fi
    else
        warn "No PNG for ${size}×${size} (add ${size}x${size}.png to linux/common/icons/ or install rsvg-convert)"
    fi
done

gtk-update-icon-cache -qf "${ICON_DEST}" 2>/dev/null || true

# ── Desktop entry ──────────────────────────────────────────────────────────────
info "Installing desktop entry..."
# Use the versioned file from common/, substituting the actual launcher path.
sed "s|Exec=fontra-pak|Exec=${LAUNCHER}|g; s|TryExec=fontra-pak|TryExec=${LAUNCHER}|g" \
    "${COMMON_DIR}/xyz.fontra.FontraPak.desktop" > "${DESKTOP_FILE}"
update-desktop-database "${XDG_DATA_HOME}/applications" 2>/dev/null || true
success "Desktop entry installed"

# ── MIME types ─────────────────────────────────────────────────────────────────
info "Registering MIME types..."
cp "${COMMON_DIR}/xyz.fontra.FontraPak-mimetypes.xml" \
   "${MIME_DIR}/packages/${APP_ID}.xml"
update-mime-database "${MIME_DIR}" 2>/dev/null || true

if command -v xdg-mime >/dev/null 2>&1; then
    xdg-mime default "${APP_ID}.desktop" application/vnd.fontra.ufo         2>/dev/null || true
    xdg-mime default "${APP_ID}.desktop" application/vnd.fontra.designspace  2>/dev/null || true
    xdg-mime default "${APP_ID}.desktop" application/vnd.fontra.rcjk         2>/dev/null || true
fi
success "MIME types registered"

# ── PATH hint ─────────────────────────────────────────────────────────────────
if [[ ":$PATH:" != *":${XDG_BIN_HOME}:"* ]]; then
    echo ""
    warn "${XDG_BIN_HOME} is not in your PATH."
    echo "     Add this to your ~/.bashrc or ~/.zshrc:"
    echo "       export PATH=\"\$HOME/.local/bin:\$PATH\""
fi

# ── Done ──────────────────────────────────────────────────────────────────────
echo ""
echo "  ✅ Fontra Pak installed successfully!"
echo ""
echo "     App:    ${INSTALL_DIR}"
echo "     Config: ${CONFIG_DIR}"
echo "     Run:    fontra-pak"
echo "     Or:     launch 'Fontra Pak' from your app menu"
echo ""
