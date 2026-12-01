#!/usr/bin/env bash
set -euo pipefail

APP_ID="xyz.fontra.FontraPak"
APP_NAME="Fontra Pak"

PREFIX="${PREFIX:-$HOME/.local}"
APP_DIR="${PREFIX}/lib/fontrapak"
BIN_DIR="${PREFIX}/bin"
DESKTOP_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
ICON_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor/scalable/apps"
MIME_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/mime"
METAINFO_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/metainfo"

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd)"

# Python versions Fontra Pak runs on. The upper bound is the newest version
# the dependencies publish prebuilt wheels for. On anything newer pip has to
# compile C extensions, which needs the Python development headers.
MIN_PYTHON_MINOR=11
MAX_PYTHON_MINOR=14

# Print the minor version of a Python 3 interpreter, or 0 if it is not usable.
python_minor() {
    "$1" -c 'import sys; print(sys.version_info.minor if sys.version_info.major == 3 else 0)' 2>/dev/null || echo 0
}

# Print the first supported interpreter found. 3.13 comes first because it is
# what Fontra Pak's own CI builds with.
find_python() {
    local candidate minor

    for candidate in python3.13 python3.14 python3.12 python3.11 python3; do
        command -v "$candidate" >/dev/null 2>&1 || continue
        minor="$(python_minor "$candidate")"

        if (( minor >= MIN_PYTHON_MINOR && minor <= MAX_PYTHON_MINOR )); then
            echo "$candidate"
            return 0
        fi
    done

    return 1
}

if [[ -n "${PYTHON:-}" ]]; then
    # An explicit choice is honoured, but still sanity-checked.
    if ! command -v "$PYTHON" >/dev/null 2>&1; then
        echo "error: PYTHON=${PYTHON} was not found" >&2
        exit 1
    fi

    PYTHON_MINOR="$(python_minor "$PYTHON")"

    if (( PYTHON_MINOR < MIN_PYTHON_MINOR )); then
        echo "error: Python 3.${MIN_PYTHON_MINOR} or newer is required (PYTHON=${PYTHON} is 3.${PYTHON_MINOR})" >&2
        exit 1
    fi

    if (( PYTHON_MINOR > MAX_PYTHON_MINOR )); then
        echo "warning: Python 3.${PYTHON_MINOR} is newer than 3.${MAX_PYTHON_MINOR}; some dependencies may have no prebuilt wheels yet" >&2
    fi
elif ! PYTHON="$(find_python)"; then
    echo "error: no supported Python found (need 3.${MIN_PYTHON_MINOR} to 3.${MAX_PYTHON_MINOR})" >&2
    echo "Install one, for example:" >&2
    echo "  Fedora:        sudo dnf install python3.13" >&2
    echo "  Debian/Ubuntu: sudo apt install python3.13 python3.13-venv" >&2
    echo "or pick an interpreter yourself: PYTHON=/path/to/python ${BASH_SOURCE[0]}" >&2
    exit 1
fi

PYTHON_VERSION="$("$PYTHON" -c 'import sys; print(f"{sys.version_info.major}.{sys.version_info.minor}")')"

echo "==> Installing ${APP_NAME}"
echo "    Source: ${PROJECT_DIR}"
echo "    Prefix: ${PREFIX}"
echo "    Python: ${PYTHON} (${PYTHON_VERSION})"

# Fontra is installed from git, and its build hook runs "npm install" and
# "npm run bundle", so Node.js and npm must be available.
if ! command -v node >/dev/null 2>&1 || ! command -v npm >/dev/null 2>&1; then
    echo "error: Node.js and npm are required to build Fontra (install nodejs and npm)" >&2
    exit 1
fi

NODE_MAJOR="$(node -p 'process.versions.node.split(".")[0]')"

if (( NODE_MAJOR < 24 )); then
    echo "warning: Node.js $(node --version) found; Fontra asks for Node.js 24 or newer" >&2
fi

mkdir -p "$APP_DIR" "$BIN_DIR" "$DESKTOP_DIR" "$ICON_DIR" "$METAINFO_DIR" "${MIME_DIR}/packages"

VENV="${APP_DIR}/venv"

# A venv keeps the Python it was created with, so rebuild it when that differs.
if [[ -d "$VENV" ]] && [[ "$(python_minor "${VENV}/bin/python")" != "$(python_minor "$PYTHON")" ]]; then
    echo "==> Recreating virtual environment (it was built with a different Python)"
    rm -rf "$VENV"
fi

if [[ ! -d "$VENV" ]]; then
    echo "==> Creating virtual environment"
    "$PYTHON" -m venv "$VENV"
fi

echo "==> Updating packaging tools"
"${VENV}/bin/python" -m pip install --upgrade pip

echo "==> Installing Fontra Pak dependencies"
if ! "${VENV}/bin/python" -m pip install -r "${PROJECT_DIR}/requirements.txt"; then
    echo >&2
    echo "error: installing the dependencies failed." >&2
    echo "If pip tried to compile packages (look for \"Python.h: No such file\"), either install the" >&2
    echo "development headers for Python ${PYTHON_VERSION} (python${PYTHON_VERSION}-devel on Fedora," >&2
    echo "python${PYTHON_VERSION}-dev on Debian/Ubuntu), or run again with another version:" >&2
    echo "  PYTHON=python3.13 ${BASH_SOURCE[0]}" >&2
    exit 1
fi

echo "==> Installing Fontra Pak"

# Keep the source tree as the application source for now.
# This avoids PyInstaller and therefore uses the host Linux libraries.
ln -sfn "${PROJECT_DIR}/FontraPakMain.py" "${APP_DIR}/FontraPakMain.py"

cat > "${BIN_DIR}/fontrapak" <<EOF
#!/usr/bin/env bash
exec "${VENV}/bin/python" "${APP_DIR}/FontraPakMain.py" "\$@"
EOF

chmod +x "${BIN_DIR}/fontrapak"

echo "==> Installing desktop entry"

sed "s|^Exec=fontrapak |Exec=${BIN_DIR}/fontrapak |" \
    "${SCRIPT_DIR}/${APP_ID}.desktop" > "${DESKTOP_DIR}/${APP_ID}.desktop"
chmod 0644 "${DESKTOP_DIR}/${APP_ID}.desktop"

echo "==> Installing AppStream metadata"

install -m 0644 \
    "${SCRIPT_DIR}/${APP_ID}.metainfo.xml" \
    "${METAINFO_DIR}/${APP_ID}.metainfo.xml"

echo "==> Installing MIME types"

install -m 0644 \
    "${SCRIPT_DIR}/${APP_ID}.xml" \
    "${MIME_DIR}/packages/${APP_ID}.xml"

if command -v update-mime-database >/dev/null 2>&1; then
    update-mime-database "$MIME_DIR" || true
fi

echo "==> Installing icon"

if [[ -f "${PROJECT_DIR}/icon/FontraIcon.svg" ]]; then
    install -m 0644 \
        "${PROJECT_DIR}/icon/FontraIcon.svg" \
        "${ICON_DIR}/${APP_ID}.svg"
else
    echo "warning: icon/FontraIcon.svg not found; desktop entry installed without an icon file"
fi

if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database "$DESKTOP_DIR" || true
fi

if command -v gtk-update-icon-cache >/dev/null 2>&1; then
    gtk-update-icon-cache -q -t "${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor" || true
fi

echo
echo "Installation complete."
echo
echo "Run:"
echo "  ${BIN_DIR}/fontrapak"
echo
echo "If ${BIN_DIR} is not in PATH:"
echo "  export PATH=\"${BIN_DIR}:\$PATH\""
