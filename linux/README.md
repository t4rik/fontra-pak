# Fontra Pak — Linux Packaging

This directory contains everything needed to install and package Fontra Pak on Linux.

## Directory layout

```
linux/
├── install.sh               User-space installer (any distro, no root needed)
├── uninstall.sh             Companion uninstaller
├── common/                  Shared assets — single source of truth
│   ├── xyz.fontra.FontraPak.desktop
│   ├── xyz.fontra.FontraPak-mimetypes.xml
│   ├── xyz.fontra.FontraPak.Native.xml
│   └── icons/               Pre-generated PNGs (optional, see below)
│       └── README.md
├── fedora/
│   └── fontra-pak.spec      RPM spec for Fedora / RHEL / openSUSE
├── arch/
│   └── PKGBUILD             AUR-style package for Arch Linux / Manjaro
└── nixos/
    └── package.nix          Nix derivation (NixOS / nix-env / flake)
```

---

## Requirements

| Dependency | Minimum | Notes |
|-----------|---------|-------|
| Python | 3.10 | |
| PyQt6 | **6.8** | For native Adwaita titlebar under GNOME Wayland — see [below](#pyqt6--adwaita-titlebar) |
| Qt6 Wayland | matching Qt | Provides `libadwaita.so` decoration plugin |
| Node.js | 18 LTS | |
| npm | any | |

---

## Generic install (any distro, user-space)

No root required. Installs entirely under `~/.local`.

```bash
git clone https://github.com/fontra/fontra-pak.git
cd fontra-pak
./linux/install.sh
```

### What gets installed

| Path | Purpose |
|------|---------|
| `~/.local/share/fontra-pak/` | App files + Python venv |
| `~/.config/fontra-pak/` | User config (preserved on uninstall) |
| `~/.local/bin/fontra-pak` | Launcher |
| `~/.local/share/applications/xyz.fontra.FontraPak.desktop` | App menu entry |
| `~/.local/share/icons/hicolor/*/apps/` | Icons |
| `~/.local/share/mime/packages/` | Custom MIME types |

> [!TIP]
> Make sure `~/.local/bin` is in your `PATH`:
> ```bash
> echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.bashrc
> ```

### Uninstall

```bash
# Keep ~/.config/fontra-pak (user config)
./linux/uninstall.sh

# Remove everything including config
./linux/uninstall.sh --purge
```

---

## Distro packages

### Fedora / RHEL / openSUSE

**Minimum: Fedora 43 (with updates) or Fedora 45+**

```bash
# 1. Create a source tarball from your checkout
tar czf ~/rpmbuild/SOURCES/fontra-pak-2025.11.1.tar.gz \
    --transform "s,^,fontra-pak-2025.11.1/," \
    -C /path/to/fontra-pak .

# 2. Copy the spec
cp linux/fedora/fontra-pak.spec ~/rpmbuild/SPECS/

# 3. Build
rpmbuild -ba ~/rpmbuild/SPECS/fontra-pak.spec

# 4. Install
sudo dnf install ~/rpmbuild/RPMS/noarch/fontra-pak-*.rpm
```

The spec uses `--system-site-packages` so the system `python3-pyqt6` and system Qt6
(with `libadwaita.so`) are used for the native GNOME titlebar.

> [!NOTE]
> Update `%global calver` at the top of the spec file for each release.

---

### Arch Linux / Manjaro

**Requires the AUR helper of your choice, or manual `makepkg`.**

```bash
cd linux/arch

# Update sha256sum first
updpkgsums

# Build and install
makepkg -si
```

Or with an AUR helper once published:

```bash
yay -S fontra-pak
# or
paru -S fontra-pak
```

The PKGBUILD bootstraps a per-user `--system-site-packages` venv on first run,
so the system `python-pyqt6` + system Qt6 provide the native Adwaita titlebar.

---

### NixOS / nix

**Requires nixpkgs with PyQt6 >= 6.8 (nixpkgs unstable or 24.11+).**

#### As a flake package

```nix
# flake.nix
{
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }: {
    packages.x86_64-linux.fontra-pak =
      nixpkgs.legacyPackages.x86_64-linux.callPackage
        ./linux/nixos/package.nix {};
  };
}
```

```bash
nix build .#fontra-pak
nix run .#fontra-pak
```

#### In NixOS configuration

```nix
# configuration.nix
{ config, pkgs, ... }:
{
  environment.systemPackages = [
    (pkgs.callPackage ./linux/nixos/package.nix {})
  ];
}
```

#### Standalone (nix-build)

```bash
nix-build linux/nixos/package.nix
./result/bin/fontra-pak
```

> [!IMPORTANT]
> Update the `hash` field in `package.nix` after changing the version:
> ```bash
> nix-prefetch-github fontra fontra-pak --rev 2025.11.1
> ```

---

## PyQt6 & Adwaita titlebar

PyQt6 **6.8 or newer** is required for the native Adwaita titlebar under GNOME Wayland.
The check that actually matters is whether the system Qt6 runtime includes
`libadwaita.so` in its `wayland-decoration-client/` plugin directory.

| Distro | PyQt6 version | Adwaita titlebar |
|--------|--------------|-----------------|
| Ubuntu 24.04 LTS | 6.6.1 | ✗ Too old — pip installs 6.11 from PyPI (but bundled Qt may lack `libadwaita.so`) |
| Debian 13 (Trixie) | 6.9.0 | ✓ |
| Ubuntu 26.04 LTS | 6.10.2 | ✓ |
| Fedora 43 (+ updates) | 6.9.1 → 6.11.0 | ✓ |
| Fedora 45 | 6.11.0 | ✓ |
| Ubuntu 26.10 | 6.11.0 | ✓ |
| Arch Linux (rolling) | latest | ✓ |
| NixOS unstable | latest | ✓ |
| Debian Sid | 6.12.1 | ✓ |

The installer automatically detects the system PyQt6 version and creates the venv
with `--system-site-packages` when >= 6.8 is found, so the system Qt runtime
(and its Adwaita plugin) is used rather than a bundled pip Qt.

Verify the plugin is present on your system:

```bash
# Fedora
ls /usr/lib64/qt6/plugins/wayland-decoration-client/libadwaita.so

# Debian / Ubuntu
ls /usr/lib/x86_64-linux-gnu/qt6/plugins/wayland-decoration-client/libadwaita.so
```

If missing, install the Qt6 Wayland package:

```bash
# Fedora
sudo dnf install qt6-qtwayland

# Debian / Ubuntu
sudo apt install qt6-wayland

# Arch
sudo pacman -S qt6-wayland
```

---

## Icons

The source icon is `icon/FontraIcon.svg` (repo root).

Pre-generated PNGs can be dropped into `linux/common/icons/` to avoid needing
a conversion tool at install / package-build time:

| File | Size |
|------|------|
| `linux/common/icons/256x256.png` | 256 × 256 px |
| `linux/common/icons/128x128.png` | 128 × 128 px |
| `linux/common/icons/64x64.png` | 64 × 64 px |
| `linux/common/icons/48x48.png` | 48 × 48 px |
| `linux/common/icons/32x32.png` | 32 × 32 px |

If no PNGs are present, the installer and package builds fall back to generating
them from the SVG using `rsvg-convert` (preferred), `inkscape`, or ImageMagick `convert`.

```bash
# Generate all sizes manually (Fedora: dnf install librsvg2-tools)
for size in 256 128 64 48 32; do
    rsvg-convert -w $size -h $size icon/FontraIcon.svg \
        -o linux/common/icons/${size}x${size}.png
done
```

---

## Common assets (`common/`)

All packaging methods install these files from `common/` — edit them once,
all distros pick up the change automatically.

| File | Purpose |
|------|---------|
| `xyz.fontra.FontraPak.desktop` | Freedesktop desktop entry |
| `xyz.fontra.FontraPak-mimetypes.xml` | Custom MIME types (`.ufo`, `.designspace`, `.rcjk`) |
| `xyz.fontra.FontraPak.Native.xml` | Additional native type definitions |

### Registered MIME types

| Extension | MIME type |
|-----------|-----------|
| `.ufo` | `application/vnd.fontra.ufo` |
| `.designspace` | `application/vnd.fontra.designspace` |
| `.rcjk` | `application/vnd.fontra.rcjk` |
| `.otf` / `.ttf` | `application/x-font-otf` / `application/x-font-ttf` |
| `.woff` / `.woff2` | `font/woff` / `font/woff2` |
