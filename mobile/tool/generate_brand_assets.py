"""Generate native PNGs from the courtyard SVGs. Requires Pillow.

Run from mobile/: python tool/generate_brand_assets.py
"""
import json
import re
from pathlib import Path
from xml.etree import ElementTree

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
SVG = ROOT / "assets/brand"
EMERALD = (27, 126, 60, 255)
WHITE = (255, 255, 255, 255)


def sample_path(path):
    """Sample the SVG's absolute M, L, C and Z commands."""
    tokens = iter(re.findall(r"[A-Za-z]|-?\d+(?:\.\d+)?", path))
    points = []
    current = (0.0, 0.0)
    for command in tokens:
        if command in ("M", "L"):
            current = (float(next(tokens)), float(next(tokens)))
            points.append(current)
        elif command == "C":
            x1, y1, x2, y2, x3, y3 = (float(next(tokens)) for _ in range(6))
            x0, y0 = current
            for step in range(1, 33):
                t = step / 32
                u = 1 - t
                points.append((u**3*x0 + 3*u*u*t*x1 + 3*u*t*t*x2 + t**3*x3,
                               u**3*y0 + 3*u*u*t*y1 + 3*u*t*t*y2 + t**3*y3))
            current = (x3, y3)
        elif command != "Z":
            raise ValueError(f"Unsupported SVG command: {command}")
    return points


def draw_mark(size, source, background=None, scale=1, monochrome=None):
    """Sample SVG curves at high resolution, then downsample for clean edges."""
    factor = 4
    canvas = Image.new("RGBA", (size * factor, size * factor), background or (0, 0, 0, 0))
    draw = ImageDraw.Draw(canvas)
    for element in ElementTree.parse(source).getroot():
        if not element.tag.endswith("path"):
            continue
        points = [((x * scale / 100 + (1-scale)/2) * size * factor,
                   (y * scale / 100 + (1-scale)/2) * size * factor)
                  for x, y in sample_path(element.attrib["d"])]
        draw.polygon(points, fill=monochrome or element.attrib["fill"])
    return canvas.resize((size, size), Image.Resampling.LANCZOS)


def main():
    ios = ROOT / "ios/Runner/Assets.xcassets"
    icon_dir = ios / "AppIcon.appiconset"
    for entry in json.loads((icon_dir / "Contents.json").read_text(encoding="utf-8"))["images"]:
        pixels = round(float(entry["size"].split("x")[0]) * int(entry["scale"][0]))
        draw_mark(pixels, SVG / "logo.svg", EMERALD, .8, WHITE).convert("RGB").save(icon_dir / entry["filename"])

    android = ROOT / "android/app/src/main/res"
    for density, pixels in (("mdpi", 48), ("hdpi", 72), ("xhdpi", 96), ("xxhdpi", 144), ("xxxhdpi", 192)):
        draw_mark(pixels, SVG / "logo.svg", EMERALD, .8, WHITE).save(android / f"mipmap-{density}/ic_launcher.png")

    launch = ios / "LaunchImage.imageset"
    for scale, suffix in ((1, ""), (2, "@2x"), (3, "@3x")):
        for dark in (False, True):
            source = SVG / ("logo_dark.svg" if dark else "logo.svg")
            draw_mark(128 * scale, source).save(launch / f"LaunchImage{suffix}{'-dark' if dark else ''}.png")


if __name__ == "__main__":
    main()
