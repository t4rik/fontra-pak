#!/usr/bin/env bash
# Fontra Pak — Linux installer
# Installs to XDG-compliant locations; keeps appdata separate from the app.
#
# Layout after install:
#   App:        $INSTALL_DIR   (default: ~/.local/share/fontra-pak)
#   Config:     $XDG_CONFIG_HOME/fontra-pak         (~/.config/fontra-pak)
#   Data/cache: $XDG_DATA_HOME/fontra-pak           (~/.local/share/fontra-pak)
#               ↳ Note: the venv lives here too, inside the install dir.
#   Launcher:   ~/.local/bin/fontra-pak
#   Desktop:    ~/.local/share/applications/xyz.fontra.FontraPak.desktop
#   Icon:       ~/.local/share/icons/hicolor/<size>/apps/xyz.fontra.FontraPak.png

set -euo pipefail

# ── Configurable paths ────────────────────────────────────────────────────────
: "${XDG_DATA_HOME:=$HOME/.local/share}"
: "${XDG_CONFIG_HOME:=$HOME/.config}"
: "${XDG_BIN_HOME:=$HOME/.local/bin}"

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALL_DIR="${XDG_DATA_HOME}/fontra-pak"   # app lives here
CONFIG_DIR="${XDG_CONFIG_HOME}/fontra-pak"  # user config
VENV_DIR="${INSTALL_DIR}/.venv"
LAUNCHER="${XDG_BIN_HOME}/fontra-pak"
DESKTOP_FILE="${XDG_DATA_HOME}/applications/xyz.fontra.FontraPak.desktop"
ICON_SRC="${REPO_DIR}/icon"

APP_ID="xyz.fontra.FontraPak"

# ── Helpers ───────────────────────────────────────────────────────────────────
info()    { echo "  → $*"; }
success() { echo "  ✓ $*"; }
warn()    { echo "  ⚠ $*" >&2; }
die()     { echo "ERROR: $*" >&2; exit 1; }

require_cmd() {
    command -v "$1" >/dev/null 2>&1 || die "'$1' is required but not found. Install it and retry."
}

# ── Pre-flight ────────────────────────────────────────────────────────────────
echo ""
echo "╔══════════════════════════════════════╗"
echo "║      Fontra Pak — Linux Installer    ║"
echo "╚══════════════════════════════════════╝"
echo ""

# ── Distro compatibility hint ─────────────────────────────────────────────────
# PyQt6 >= 6.8 is required for the native Adwaita titlebar under GNOME Wayland.
# Ubuntu 24.04 ships 6.6.1 (too old); pip will install the pinned version instead.
# Fedora 43+ (with updates), Fedora 45+, Debian 13+, Ubuntu 26.04+ are fine.
if [[ -f /etc/os-release ]]; then
    # shellcheck source=/dev/null
    source /etc/os-release
    if [[ "${ID:-}" == "ubuntu" && "${VERSION_ID:-}" == "24.04" ]]; then
        warn "Ubuntu 24.04 ships PyQt6 6.6.1 — below the 6.8 minimum for the"
        warn "native Adwaita titlebar. The installer will use pip to get 6.11."
        warn "Make sure the Wayland decoration plugin is present:"
        warn "  libqt6waylandclient6 / qt6-wayland"
        echo ""
    fi
fi

# ── Python ────────────────────────────────────────────────────────────────────
require_cmd python3
PYTHON_VERSION=$(python3 -c 'import sys; print(f"{sys.version_info.major}.{sys.version_info.minor}")')
info "Python $PYTHON_VERSION found"

# Check minimum Python version (3.10+)
python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3,10) else 1)' \
    || die "Python 3.10 or newer is required (found $PYTHON_VERSION)"

# ── Node.js ───────────────────────────────────────────────────────────────────
require_cmd node
require_cmd npm
NODE_VERSION=$(node --version)
NPM_VERSION=$(npm --version)
info "Node.js ${NODE_VERSION} / npm ${NPM_VERSION} found"

# Minimum Node.js 18 (LTS)
node -e 'process.exit(parseInt(process.version.slice(1)) >= 18 ? 0 : 1)' \
    || die "Node.js 18 or newer is required (found ${NODE_VERSION})"

# ── Create directories ─────────────────────────────────────────────────────────
info "Creating directories..."
mkdir -p "${INSTALL_DIR}" "${CONFIG_DIR}" "${XDG_BIN_HOME}" \
         "${XDG_DATA_HOME}/applications" \
         "${XDG_DATA_HOME}/icons/hicolor/scalable/apps" \
         "${XDG_DATA_HOME}/icons/hicolor/256x256/apps" \
         "${XDG_DATA_HOME}/icons/hicolor/128x128/apps" \
         "${XDG_DATA_HOME}/icons/hicolor/64x64/apps"

# ── Copy application files ─────────────────────────────────────────────────────
info "Copying application files to ${INSTALL_DIR} ..."
# Sync source files (exclude venv, __pycache__, build artefacts, platform dirs)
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

# ── Virtual environment ────────────────────────────────────────────────────────
# Check whether the system PyQt6 is >= 6.8 (needed for native Adwaita titlebar).
# If yes, use --system-site-packages so the venv inherits the system Qt runtime
# (which carries libadwaita.so and other Wayland decoration plugins).
# If no (e.g. Ubuntu 24.04), use an isolated venv and let pip pull 6.11 from PyPI.
_USE_SITEPACKAGES=false
if python3 -c "import PyQt6; from PyQt6.QtCore import PYQT_VERSION_STR; \
    v=tuple(int(x) for x in PYQT_VERSION_STR.split('.')); \
    raise SystemExit(0 if v >= (6,8) else 1)" 2>/dev/null; then
    _SYSTEM_PYQT6=$(python3 -c "from PyQt6.QtCore import PYQT_VERSION_STR; print(PYQT_VERSION_STR)" 2>/dev/null)
    info "System PyQt6 ${_SYSTEM_PYQT6} >= 6.8 found — using system-site-packages venv"
    info "(system Qt runtime will provide the native Adwaita titlebar)"
    _USE_SITEPACKAGES=true
else
    info "System PyQt6 not found or < 6.8 — pip will install the pinned version (6.11)"
fi

# Check for the Adwaita Wayland decoration plugin (best-effort, non-fatal)
_ADWAITA_FOUND=false
for _dir in /usr/lib64/qt6/plugins /usr/lib/qt6/plugins /usr/lib/x86_64-linux-gnu/qt6/plugins; do
    if [[ -f "${_dir}/wayland-decoration-client/libadwaita.so" ]]; then
        _ADWAITA_FOUND=true
        success "Adwaita Wayland plugin found at ${_dir}/wayland-decoration-client/libadwaita.so"
        break
    fi
done
if [[ "${_ADWAITA_FOUND}" == false ]]; then
    warn "libadwaita.so Wayland decoration plugin not found."
    warn "On Fedora:        sudo dnf install qt6-qtwayland"
    warn "On Debian/Ubuntu: sudo apt install qt6-wayland"
    warn "Without it the app titlebar may not match your GNOME theme."
fi

if [[ ! -d "${VENV_DIR}" ]]; then
    info "Creating virtual environment at ${VENV_DIR} ..."
    if [[ "${_USE_SITEPACKAGES}" == true ]]; then
        python3 -m venv --system-site-packages "${VENV_DIR}"
    else
        python3 -m venv "${VENV_DIR}"
    fi
fi

info "Installing/upgrading Python dependencies..."
"${VENV_DIR}/bin/pip" install --quiet --upgrade pip
"${VENV_DIR}/bin/pip" install --quiet -r "${INSTALL_DIR}/requirements.txt"
success "Python dependencies installed"

# ── Node.js dependencies ───────────────────────────────────────────────────────
info "Installing Node.js dependencies (npm ci) ..."
(cd "${INSTALL_DIR}" && npm ci --silent)
success "Node.js dependencies installed"

# ── Launcher script ────────────────────────────────────────────────────────────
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

SVG_ICON="${ICON_SRC}/FontraIcon.svg"
ICON_DEST_BASE="${XDG_DATA_HOME}/icons/hicolor"

# Install scalable SVG (always present)
if [[ -f "${SVG_ICON}" ]]; then
    cp "${SVG_ICON}" "${ICON_DEST_BASE}/scalable/apps/${APP_ID}.svg"
    success "Scalable SVG icon installed"
else
    warn "No SVG icon found at ${SVG_ICON}"
fi

# Generate PNG sizes from SVG using the best available converter
_svg_to_png() {
    local size="$1" dest="$2"
    if command -v rsvg-convert >/dev/null 2>&1; then
        rsvg-convert -w "$size" -h "$size" "${SVG_ICON}" -o "${dest}" 2>/dev/null
    elif command -v inkscape >/dev/null 2>&1; then
        inkscape --export-type=png --export-width="$size" --export-height="$size" \
                 --export-filename="${dest}" "${SVG_ICON}" >/dev/null 2>&1
    elif command -v convert >/dev/null 2>&1; then
        # ImageMagick — needs librsvg or Inkscape delegate for SVG
        convert -background none -resize "${size}x${size}" "${SVG_ICON}" "${dest}" 2>/dev/null
    else
        return 1
    fi
}

_PNG_TOOL=""
command -v rsvg-convert >/dev/null 2>&1 && _PNG_TOOL="rsvg-convert"
[[ -z "${_PNG_TOOL}" ]] && command -v inkscape    >/dev/null 2>&1 && _PNG_TOOL="inkscape"
[[ -z "${_PNG_TOOL}" ]] && command -v convert     >/dev/null 2>&1 && _PNG_TOOL="convert (ImageMagick)"

if [[ -n "${_PNG_TOOL}" && -f "${SVG_ICON}" ]]; then
    info "Generating PNG icons with ${_PNG_TOOL}..."
    for size in 256 128 64 48 32; do
        dest_dir="${ICON_DEST_BASE}/${size}x${size}/apps"
        mkdir -p "${dest_dir}"
        if _svg_to_png "${size}" "${dest_dir}/${APP_ID}.png"; then
            success "  ${size}×${size} PNG generated"
        else
            warn "  Failed to generate ${size}×${size} PNG"
        fi
    done
else
    if [[ -z "${_PNG_TOOL}" ]]; then
        warn "No SVG→PNG converter found (rsvg-convert, inkscape, or ImageMagick convert)."
        warn "Only the scalable SVG icon will be installed."
        warn "On Fedora: sudo dnf install librsvg2-tools"
        warn "On Debian/Ubuntu: sudo apt install librsvg2-bin"
    fi
fi

gtk-update-icon-cache -qf "${ICON_DEST_BASE}" 2>/dev/null || true

# ── Desktop entry ──────────────────────────────────────────────────────────────
info "Writing desktop entry to ${DESKTOP_FILE} ..."
cat > "${DESKTOP_FILE}" << DESKTOP_EOF
[Desktop Entry]
Type=Application
Version=1.5
Name=Fontra Pak
GenericName=Font Editor
Comment=Browser-based variable-first font editor (local server)
Exec=${LAUNCHER} %F
TryExec=${LAUNCHER}
Icon=${APP_ID}
Terminal=false
Categories=Graphics;Publishing;
Keywords=font;typeface;variable;ufo;opentype;truetype;designspace;
MimeType=application/x-font-otf;application/x-font-ttf;font/otf;font/ttf;application/vnd.ms-fontobject;font/woff;font/woff2;application/x-font-woff;
StartupNotify=true
StartupWMClass=FontraPak
X-GNOME-UsesNotifications=false
DESKTOP_EOF

update-desktop-database "${XDG_DATA_HOME}/applications" 2>/dev/null || true
success "Desktop entry written and database updated"

# ── MIME-type registration for UFO / designspace ───────────────────────────────
# These types aren't in shared-mime-info yet; register them locally.
MIME_DIR="${XDG_DATA_HOME}/mime"
MIME_PKG_DIR="${MIME_DIR}/packages"
mkdir -p "${MIME_PKG_DIR}"

cat > "${MIME_PKG_DIR}/xyz.fontra.FontraPak-mimetypes.xml" << MIME_EOF
<?xml version="1.0" encoding="UTF-8"?>
<mime-info xmlns="http://www.freedesktop.org/standards/shared-mime-info">

  <mime-type type="application/vnd.fontra.ufo">
    <comment>Unified Font Object (UFO)</comment>
    <glob pattern="*.ufo" weight="80"/>
    <icon name="${APP_ID}"/>
  </mime-type>

  <mime-type type="application/vnd.fontra.designspace">
    <comment>Designspace font project</comment>
    <glob pattern="*.designspace" weight="80"/>
    <icon name="${APP_ID}"/>
  </mime-type>

  <mime-type type="application/vnd.fontra.rcjk">
    <comment>RoboCJK font project</comment>
    <glob pattern="*.rcjk" weight="80"/>
    <icon name="${APP_ID}"/>
  </mime-type>

</mime-info>
MIME_EOF

update-mime-database "${MIME_DIR}" 2>/dev/null || true

# Re-write desktop file with the UFO/designspace types appended
sed -i 's|^MimeType=.*|MimeType=application/x-font-otf;application/x-font-ttf;font/otf;font/ttf;application/vnd.ms-fontobject;font/woff;font/woff2;application/x-font-woff;application/vnd.fontra.ufo;application/vnd.fontra.designspace;application/vnd.fontra.rcjk;|' \
    "${DESKTOP_FILE}"
update-desktop-database "${XDG_DATA_HOME}/applications" 2>/dev/null || true
success "Custom MIME types registered"

# ── xdg-open association (optional, non-fatal) ─────────────────────────────────
if command -v xdg-mime >/dev/null 2>&1; then
    xdg-mime default "xyz.fontra.FontraPak.desktop" application/vnd.fontra.ufo         2>/dev/null || true
    xdg-mime default "xyz.fontra.FontraPak.desktop" application/vnd.fontra.designspace  2>/dev/null || true
    xdg-mime default "xyz.fontra.FontraPak.desktop" application/vnd.fontra.rcjk         2>/dev/null || true
    success "Default app associations set"
fi

# ── PATH hint ─────────────────────────────────────────────────────────────────
if [[ ":$PATH:" != *":${XDG_BIN_HOME}:"* ]]; then
    echo ""
    warn "${XDG_BIN_HOME} is not in your PATH."
    echo "     Add this to your shell rc file (~/.bashrc, ~/.zshrc, etc.):"
    echo ""
    echo "       export PATH=\"\$HOME/.local/bin:\$PATH\""
    echo ""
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
