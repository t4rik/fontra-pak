# icons/

Pre-generated PNG icons for Fontra Pak Linux packaging.

Drop files here with these **exact names** and they will be used by `install.sh`
and distro packaging (spec/PKGBUILD/Nix) without requiring any SVG-to-PNG
conversion tool at install time.

| File | Size |
|------|------|
| `256x256.png` | 256 × 256 px |
| `128x128.png` | 128 × 128 px |
| `64x64.png`   |   64 × 64 px |
| `48x48.png`   |   48 × 48 px |
| `32x32.png`   |   32 × 32 px |

The source SVG is at `icon/FontraIcon.svg` (repo root).

If no PNGs are present, `install.sh` will attempt to generate them from the SVG
using `rsvg-convert`, `inkscape`, or ImageMagick `convert` (in that order).
