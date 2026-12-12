"""Draws the Sajilo Video app icon and writes the asset catalog.

Run from anywhere:  python tools/make_icon.py
Needs Pillow. Draws at 4x (4096 px) and downsamples to 1024 for smooth edges.
The PNG is opaque RGB (the App Store refuses icons with an alpha channel).
"""
from __future__ import annotations

import json
import math
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
ASSETS = ROOT / "ios" / "Sources" / "Resources" / "Assets.xcassets"
SIZE = 1024
SCALE = 4
S = SIZE * SCALE

ORANGE = (255, 122, 20)
GOLD = (255, 200, 48)
WHITE = (255, 255, 255)


def gradient() -> Image.Image:
    """Diagonal gradient: deep orange bottom-left to gold top-right."""
    small = Image.new("RGB", (256, 256))
    px = small.load()
    for y in range(256):
        for x in range(256):
            t = (x + (255 - y)) / 510.0
            t = t * t * (3 - 2 * t)
            px[x, y] = tuple(round(a + (b - a) * t) for a, b in zip(ORANGE, GOLD))
    return small.resize((S, S), Image.BICUBIC)


def rounded_polygon(draw: ImageDraw.ImageDraw, pts: list[tuple[float, float]], r: float, fill) -> None:
    """A polygon grown outward by r, which rounds its corners."""
    draw.polygon(pts, fill=fill)
    n = len(pts)
    for i in range(n):
        a, b = pts[i], pts[(i + 1) % n]
        draw.line([a, b], fill=fill, width=int(2 * r))
        draw.ellipse([a[0] - r, a[1] - r, a[0] + r, a[1] + r], fill=fill)


def play_points(cx: float, cy: float, h: float) -> list[tuple[float, float]]:
    """Right-pointing triangle, optically centred (centroid on cx)."""
    w = h * 0.88
    left = cx - w / 3
    return [(left, cy - h / 2), (left, cy + h / 2), (left + w, cy)]


def scissors(draw: ImageDraw.ImageDraw, cx: float, cy: float, u: float, fill) -> None:
    """Small open scissors, blades up, handles down. u is the overall height."""
    pivot = (cx, cy + u * 0.06)
    blade_len = u * 0.52
    blade_w = u * 0.085
    ring_r = u * 0.15
    ring_w = int(u * 0.075)
    for sign in (-1, 1):
        ang = math.radians(90 + sign * 24)
        tip = (pivot[0] + sign * 0 + math.cos(ang) * blade_len, pivot[1] - math.sin(ang) * blade_len)
        # blade: thin tapered shape from past the pivot to the tip
        back_ang = ang + math.pi
        back = (pivot[0] + math.cos(back_ang) * u * 0.20, pivot[1] - math.sin(back_ang) * u * 0.20)
        nx, ny = math.sin(ang), math.cos(ang)
        pts = [
            (back[0] - nx * blade_w / 2, back[1] - ny * blade_w / 2),
            (back[0] + nx * blade_w / 2, back[1] + ny * blade_w / 2),
            (tip[0], tip[1]),
        ]
        rounded_polygon(draw, pts, blade_w * 0.45, fill)
        ring_c = (pivot[0] + math.cos(back_ang) * u * 0.33, pivot[1] - math.sin(back_ang) * u * 0.33)
        draw.ellipse(
            [ring_c[0] - ring_r, ring_c[1] - ring_r, ring_c[0] + ring_r, ring_c[1] + ring_r],
            outline=fill,
            width=ring_w,
        )


def build() -> Image.Image:
    img = gradient()

    # soft highlight at the top for a little depth
    glow = Image.new("L", (S, S), 0)
    ImageDraw.Draw(glow).ellipse([-S * 0.2, -S * 0.75, S * 1.2, S * 0.45], fill=70)
    glow = glow.filter(ImageFilter.GaussianBlur(S * 0.06))
    img = Image.composite(Image.new("RGB", (S, S), (255, 236, 170)), img, glow)

    tri = play_points(S * 0.47, S * 0.46, S * 0.44)
    radius = S * 0.045

    # drop shadow under the play triangle
    shadow = Image.new("L", (S, S), 0)
    off = S * 0.016
    rounded_polygon(ImageDraw.Draw(shadow), [(x + off * 0.4, y + off) for x, y in tri], radius, 110)
    shadow = shadow.filter(ImageFilter.GaussianBlur(S * 0.02))
    img = Image.composite(Image.new("RGB", (S, S), (150, 60, 0)), img, shadow)

    draw = ImageDraw.Draw(img)
    rounded_polygon(draw, tri, radius, WHITE)

    # scissors badge, bottom right: white disc shadowed, orange scissors inside
    bc = (S * 0.765, S * 0.765)
    br = S * 0.155
    bsh = Image.new("L", (S, S), 0)
    ImageDraw.Draw(bsh).ellipse([bc[0] - br, bc[1] - br + off, bc[0] + br, bc[1] + br + off], fill=110)
    bsh = bsh.filter(ImageFilter.GaussianBlur(S * 0.018))
    img = Image.composite(Image.new("RGB", (S, S), (150, 60, 0)), img, bsh)
    draw = ImageDraw.Draw(img)
    draw.ellipse([bc[0] - br, bc[1] - br, bc[0] + br, bc[1] + br], fill=WHITE)
    scissors(draw, bc[0], bc[1] - br * 0.02, br * 1.45, (240, 105, 10))

    return img.resize((SIZE, SIZE), Image.LANCZOS).convert("RGB")


def write_json(path: Path, data: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")


def main() -> None:
    icon_dir = ASSETS / "AppIcon.appiconset"
    icon_dir.mkdir(parents=True, exist_ok=True)
    icon = build()
    assert icon.mode == "RGB" and icon.size == (SIZE, SIZE)
    icon.save(icon_dir / "icon-1024.png", optimize=True)

    info = {"author": "xcode", "version": 1}
    write_json(ASSETS / "Contents.json", {"info": info})
    write_json(
        icon_dir / "Contents.json",
        {
            "images": [
                {"filename": "icon-1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}
            ],
            "info": info,
        },
    )
    write_json(
        ASSETS / "AccentColor.colorset" / "Contents.json",
        {
            "colors": [
                {
                    "color": {
                        "color-space": "srgb",
                        "components": {"alpha": "1.000", "red": "1.000", "green": "0.620", "blue": "0.110"},
                    },
                    "idiom": "universal",
                }
            ],
            "info": info,
        },
    )
    print("wrote", icon_dir / "icon-1024.png")
    launch_assets()


def launch_assets() -> None:
    """The launch screen: the app's own dark colour with its sign in the middle, so the app does not open on
    a bare black screen. Made from the finished icon file, so the two always match. The same picture is the
    small sign beside the title on the home page."""
    info = {"author": "xcode", "version": 1}
    write_json(
        ASSETS / "LaunchBackground.colorset" / "Contents.json",
        {
            "colors": [
                {
                    "color": {
                        "color-space": "srgb",
                        # Theme.bg, so the first frame of the app has the same colour as the launch screen
                        "components": {"alpha": "1.000", "red": "0.070", "green": "0.075", "blue": "0.090"},
                    },
                    "idiom": "universal",
                }
            ],
            "info": info,
        },
    )
    logo_dir = ASSETS / "LaunchLogo.imageset"
    logo_dir.mkdir(parents=True, exist_ok=True)
    icon = Image.open(ASSETS / "AppIcon.appiconset" / "icon-1024.png").convert("RGBA")
    images = []
    for scale in (1, 2, 3):
        side = 120 * scale
        # round the corners at 4x and bring the mask down, so the edge is smooth
        big = side * 4
        mask = Image.new("L", (big, big), 0)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, big - 1, big - 1), radius=int(big * 0.225), fill=255)
        mask = mask.resize((side, side), Image.LANCZOS)
        picture = icon.resize((side, side), Image.LANCZOS)
        picture.putalpha(mask)
        name = "launch-logo.png" if scale == 1 else f"launch-logo@{scale}x.png"
        picture.save(logo_dir / name, optimize=True)
        images.append({"filename": name, "idiom": "universal", "scale": f"{scale}x"})
    write_json(logo_dir / "Contents.json", {"images": images, "info": info})
    print("wrote", logo_dir)


if __name__ == "__main__":
    if "--launch-only" in sys.argv:
        launch_assets()
    else:
        main()
