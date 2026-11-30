# Fontra Pak — NixOS package derivation
#
# Usage options:
#
# A) Standalone (nix-build / nix shell):
#   nix-build linux/nixos/package.nix
#
# B) In a flake (flake.nix):
#   packages.x86_64-linux.fontra-pak = pkgs.callPackage ./linux/nixos/package.nix {};
#
# C) NixOS system config (configuration.nix):
#   environment.systemPackages = [ (pkgs.callPackage ./linux/nixos/package.nix {}) ];
#
# PyQt6 >= 6.8 note:
#   nixpkgs unstable / 24.11+ carries a recent PyQt6. If your channel is older,
#   override python3Packages.pyqt6 or use the unstable overlay.

{ lib
, stdenv
, fetchFromGitHub
, python3
, nodejs_20
, nodePackages
, qt6
, makeWrapper
, desktop-file-utils
, shared-mime-info
, librsvg               # for rsvg-convert (PNG icon generation, optional)
, copyDesktopItems
, makeDesktopItem
}:

let
  # Pin to CalVer release tag
  version = "2025.11.1";

  # Python environment with all required packages.
  # Uses the system Qt6 so the Adwaita wayland decoration plugin is available.
  pythonEnv = python3.withPackages (ps: with ps; [
    pyqt6          # >= 6.8 required for native Adwaita titlebar
    # Add any other packages from requirements.txt here if they aren't
    # auto-detected; most fontra deps are pure Python and pip-installed below.
  ]);

  pname = "fontra-pak";
  appId = "xyz.fontra.FontraPak";

in stdenv.mkDerivation rec {
  inherit pname version;

  src = fetchFromGitHub {
    owner = "fontra";
    repo  = "fontra-pak";
    rev   = version;
    # Update with: nix-prefetch-github fontra fontra-pak --rev <version>
    hash  = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
  };

  nativeBuildInputs = [
    makeWrapper
    desktop-file-utils
    copyDesktopItems
    librsvg          # rsvg-convert for PNG icon generation
    nodejs_20
    nodePackages.npm
  ];

  buildInputs = [
    pythonEnv
    qt6.qtbase
    qt6.qtwayland    # provides libadwaita.so Wayland decoration plugin
  ];

  # Let Qt6 find its plugins (Wayland decoration, platform themes)
  QT_PLUGIN_PATH = "${qt6.qtbase}/${qt6.qtbase.qtPluginPrefix}:${qt6.qtwayland}/${qt6.qtbase.qtPluginPrefix}";

  desktopItems = [
    (makeDesktopItem {
      name            = appId;
      desktopName     = "Fontra Pak";
      genericName     = "Font Editor";
      comment         = "Browser-based variable-first font editor (local server)";
      exec            = "fontra-pak %F";
      icon            = appId;
      terminal        = false;
      categories      = [ "Graphics" "Publishing" ];
      keywords        = [ "font" "typeface" "variable" "ufo" "opentype" "designspace" ];
      mimeTypes       = [
        "application/x-font-otf"
        "application/x-font-ttf"
        "font/otf"
        "font/ttf"
        "font/woff"
        "font/woff2"
        "application/vnd.fontra.ufo"
        "application/vnd.fontra.designspace"
        "application/vnd.fontra.rcjk"
      ];
      startupNotify   = true;
      startupWMClass  = "FontraPak";
    })
  ];

  buildPhase = ''
    runHook preBuild

    # Node.js deps (npm ci requires package-lock.json)
    npm ci --offline 2>/dev/null || npm install --prefer-offline

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall

    # ── Application files ──────────────────────────────────────────────────
    pyapp_dir="$out/share/fontra-pak"
    mkdir -p "$pyapp_dir"
    cp -a FontraPakMain.py requirements.txt \
           package.json package-lock.json node_modules \
           "$pyapp_dir/"
    for d in fontra_pak_src scripts; do
      [ -d "$d" ] && cp -a "$d" "$pyapp_dir/" || true
    done

    # ── Launcher ───────────────────────────────────────────────────────────
    mkdir -p "$out/bin"
    makeWrapper ${pythonEnv}/bin/python "$out/bin/fontra-pak" \
      --add-flags "$pyapp_dir/FontraPakMain.py" \
      --set QT_PLUGIN_PATH "${QT_PLUGIN_PATH}" \
      --set FONTRA_PAK_DATA "$pyapp_dir"

    # ── Icons ──────────────────────────────────────────────────────────────
    # SVG
    install -Dm644 icon/FontraIcon.svg \
      "$out/share/icons/hicolor/scalable/apps/${appId}.svg"

    # PNGs: prefer pre-built, fall back to rsvg-convert
    for size in 256 128 64 48 32; do
      prebuilt="linux/common/icons/''${size}x''${size}.png"
      dest="$out/share/icons/hicolor/''${size}x''${size}/apps/${appId}.png"
      mkdir -p "$(dirname "$dest")"
      if [ -f "$prebuilt" ]; then
        install -m644 "$prebuilt" "$dest"
      else
        rsvg-convert -w "$size" -h "$size" icon/FontraIcon.svg -o "$dest"
      fi
    done

    # ── MIME types ─────────────────────────────────────────────────────────
    install -Dm644 linux/common/${appId}-mimetypes.xml \
      "$out/share/mime/packages/${appId}.xml"

    # ── AppStream metainfo ─────────────────────────────────────────────────
    install -Dm644 /dev/stdin \
      "$out/share/metainfo/${appId}.metainfo.xml" << 'METAINFO'
<?xml version="1.0" encoding="UTF-8"?>
<component type="desktop-application">
  <id>xyz.fontra.FontraPak</id>
  <name>Fontra Pak</name>
  <summary>Browser-based variable-first font editor</summary>
  <metadata_license>CC0-1.0</metadata_license>
  <project_license>Apache-2.0</project_license>
  <description>
    <p>Fontra Pak runs a local Python server and opens the Fontra font editor UI
       in your default web browser. Supports UFO, Designspace, OpenType, TrueType,
       and RoboCJK font files.</p>
  </description>
  <launchable type="desktop-id">xyz.fontra.FontraPak.desktop</launchable>
  <url type="homepage">https://fontra.xyz</url>
  <url type="bugtracker">https://github.com/fontra/fontra-pak/issues</url>
  <provides><binary>fontra-pak</binary></provides>
  <content_rating type="oars-1.1"/>
</component>
METAINFO

    runHook postInstall
  '';

  meta = with lib; {
    description = "Browser-based variable-first font editor (local server)";
    longDescription = ''
      Fontra Pak bundles the Fontra font editor as a local desktop application.
      It starts a Python server and opens the editing UI in your default browser.
      Requires PyQt6 >= 6.8 for the native GNOME Adwaita titlebar.
    '';
    homepage    = "https://fontra.xyz";
    license     = licenses.asl20;
    maintainers = [];
    platforms   = platforms.linux;
    mainProgram = "fontra-pak";
  };
}
