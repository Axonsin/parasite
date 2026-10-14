"""Regenerate the Android launcher icon from a single square source image.

usage: python scripts/build_app_icons.py <source-image> [--repo PATH] [--mode fit|bleed]

Writes, under app/android/app/src/main/res:

  mipmap-{m,h,xh,xxh,xxxh}dpi/ic_launcher.png        legacy square icon (48..192dp)
  mipmap-{...}/ic_launcher_foreground.png            adaptive foreground layer (108..432dp)
  mipmap-anydpi-v26/ic_launcher.xml                  adaptive icon, API 26+
  values/ic_launcher_background.xml                  adaptive background colour

Mode `fit` (default) scales the whole artwork down so it fits inside the 72dp safe
circle of the 108dp layer: a conforming launcher mask can never remove any of it.
Mode `bleed` fills the layer with the artwork and lets the mask crop its corners,
which makes the drawing larger but discards up to ~21.5% of its area in the process.

Nothing is ever cropped to resize. A non-square source is scaled to square, not
trimmed, so no column or row of the drawing is dropped. The background colour is
sampled from the source's own border and fills whatever the mask leaves uncovered.

The source is expected to be at least 432px square; larger sources are downscaled.
"""

from __future__ import annotations

import argparse
import sys
from collections import Counter
from pathlib import Path

from PIL import Image

# dp sizes per density bucket. Adaptive layers are 108dp; legacy icons 48dp.
DENSITIES = {
    "mdpi": 1.0,
    "hdpi": 1.5,
    "xhdpi": 2.0,
    "xxhdpi": 3.0,
    "xxxhdpi": 4.0,
}
LEGACY_DP = 48
ADAPTIVE_DP = 108
# A shape that conforms to the launcher mask specification is guaranteed to fit inside a
# 66dp circle centred on the 108dp layer. A square inscribed in that circle has side
# 66/sqrt(2) ~= 46.7dp (~43.2% of the layer). Scaling the artwork to that size means no
# conforming mask — circle, squircle, rounded square, teardrop — can clip it.
SAFE_DP = 66 / (2 ** 0.5)

ADAPTIVE_XML = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
</adaptive-icon>
"""

COLOR_XML = """<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">#{rgb}</color>
</resources>
"""


def border_color(image: Image.Image, band: int = 6) -> tuple[int, int, int]:
    """Most common colour in a thin frame around the image: the artwork's own backdrop."""
    width, height = image.size
    pixels = image.load()
    samples = []
    for x in range(width):
        for y in list(range(band)) + list(range(height - band, height)):
            samples.append(pixels[x, y])
    for y in range(height):
        for x in list(range(band)) + list(range(width - band, width)):
            samples.append(pixels[x, y])
    return Counter(samples).most_common(1)[0][0]


def scaled(image: Image.Image, size: int) -> Image.Image:
    """Scale to exactly size x size. Scaling, never cropping: no part of the art is dropped."""
    return image.resize((size, size), Image.LANCZOS)


def square(image: Image.Image) -> Image.Image:
    """Scale a non-square source to square rather than trimming a row or column off it."""
    width, height = image.size
    if width == height:
        return image
    side = max(width, height)
    return image.resize((side, side), Image.LANCZOS)


def foreground(source: Image.Image, layer: int, mode: str, scale: float | None = None) -> Image.Image:
    """The 108dp adaptive foreground layer."""
    if scale is not None:
        art = round(layer * scale)
        offset = (layer - art) // 2
        canvas = Image.new("RGBA", (layer, layer), (0, 0, 0, 0))
        canvas.paste(scaled(source, art).convert("RGBA"), (offset, offset))
        return canvas

    if mode == "bleed":
        return scaled(source, layer).convert("RGBA")

    art = round(SAFE_DP * layer / ADAPTIVE_DP)
    offset = (layer - art) // 2
    canvas = Image.new("RGBA", (layer, layer), (0, 0, 0, 0))
    canvas.paste(scaled(source, art).convert("RGBA"), (offset, offset))
    return canvas


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="source image (scaled to square if not square)")
    parser.add_argument(
        "--repo",
        type=Path,
        default=Path(__file__).resolve().parent.parent,
        help="repository root (default: the parent of this script)",
    )
    parser.add_argument(
        "--mode",
        choices=("fit", "bleed"),
        default="fit",
        help="fit: whole artwork inside the mask's safe circle (default). "
        "bleed: artwork fills the layer and the mask crops its corners",
    )
    parser.add_argument(
        "--scale",
        type=float,
        default=None,
        metavar="FRACTION",
        help="explicit artwork size as a fraction of the 108dp layer, overriding "
        "fit/bleed; e.g. 0.55 for launchers whose mask shows only the central "
        "half of the layer",
    )
    args = parser.parse_args()

    if not args.source.is_file():
        print(f"source image not found: {args.source}", file=sys.stderr)
        return 1

    opened = Image.open(args.source).convert("RGB")
    if opened.size[0] != opened.size[1]:
        print(f"note: source is {opened.size[0]}x{opened.size[1]}, scaling to square (no crop)")
    source = square(opened)
    if min(source.size) < ADAPTIVE_DP * DENSITIES["xxxhdpi"]:
        print(
            f"warning: source is {source.size[0]}px; "
            f"{int(ADAPTIVE_DP * DENSITIES['xxxhdpi'])}px is recommended",
            file=sys.stderr,
        )

    background = border_color(source)
    res = args.repo / "app" / "android" / "app" / "src" / "main" / "res"
    if not res.is_dir():
        print(f"resource directory not found: {res}", file=sys.stderr)
        return 1

    for bucket, scale in DENSITIES.items():
        directory = res / f"mipmap-{bucket}"
        directory.mkdir(parents=True, exist_ok=True)

        # Legacy icon: pre-26 launchers draw this verbatim as a square, with no mask, so the
        # artwork fills it edge to edge and is never clipped.
        legacy = round(LEGACY_DP * scale)
        scaled(source, legacy).save(directory / "ic_launcher.png", "PNG", optimize=True)

        layer = round(ADAPTIVE_DP * scale)
        foreground(source, layer, args.mode, args.scale).save(
            directory / "ic_launcher_foreground.png", "PNG", optimize=True
        )

        if args.scale is not None:
            art = round(layer * args.scale)
            print(f"mipmap-{bucket}: ic_launcher.png {legacy}px, foreground {layer}px (art {art}px, scale {args.scale})")
        elif args.mode == "fit":
            art = round(SAFE_DP * layer / ADAPTIVE_DP)
            print(f"mipmap-{bucket}: ic_launcher.png {legacy}px, foreground {layer}px (art {art}px)")
        else:
            print(f"mipmap-{bucket}: ic_launcher.png {legacy}px, foreground {layer}px (bleed)")

    anydpi = res / "mipmap-anydpi-v26"
    anydpi.mkdir(parents=True, exist_ok=True)
    (anydpi / "ic_launcher.xml").write_text(ADAPTIVE_XML, encoding="utf-8", newline="\n")

    values = res / "values"
    values.mkdir(parents=True, exist_ok=True)
    rgb = "%02X%02X%02X" % background
    (values / "ic_launcher_background.xml").write_text(
        COLOR_XML.format(rgb=rgb), encoding="utf-8", newline="\n"
    )

    print(f"mode={args.mode}  adaptive icon: mipmap-anydpi-v26/ic_launcher.xml, background #{rgb}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
