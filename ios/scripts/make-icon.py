"""Draws the app icon: a green till slip with a tick, on the app's dark ground.

The same drawing as LogoMark.swift, on a 120 by 120 grid. Run it again after changing a colour:

    python ios/scripts/make-icon.py

Needs Pillow (pip install pillow). Writes Assets.xcassets/AppIcon.appiconset/AppIcon.png.
"""
from pathlib import Path

from PIL import Image, ImageDraw

GROUND = (0x16, 0x18, 0x1B)  # Theme.ground
SLIP = (0x2F, 0xBF, 0x5F)    # Theme.save
TICK = GROUND

SIZE = 1024
OVERSAMPLE = 4               # drawn large, then scaled down, for smooth edges
GRID = 120
ENLARGE = 1.18               # the mark is a little larger in the icon than on the grid
CENTRE = (60, 58)            # the mark's own centre on the grid

OUT = Path(__file__).resolve().parent.parent / "ReceiptScanner/Assets.xcassets/AppIcon.appiconset/AppIcon.png"


def place(x, y):
    """Grid point to pixel, enlarging the mark about its centre and centring it in the icon."""
    pixels = SIZE * OVERSAMPLE / GRID
    return (
        (GRID / 2 + (x - CENTRE[0]) * ENLARGE) * pixels,
        (GRID / 2 + (y - CENTRE[1]) * ENLARGE) * pixels,
    )


def main():
    side = SIZE * OVERSAMPLE
    image = Image.new("RGB", (side, side), GROUND)
    draw = ImageDraw.Draw(image)

    # The slip, with eight teeth along its torn bottom edge.
    slip = [place(38, 22), place(82, 22), place(82, 94)]
    for tooth in range(1, 9):
        slip.append(place(82 - tooth * 5.5, 89 if tooth % 2 else 94))
    draw.polygon(slip, fill=SLIP)

    # The tick, with round ends and a round corner.
    tick = [place(47, 55), place(56.5, 64.5), place(74, 45)]
    width = round(7 * ENLARGE * side / GRID)
    draw.line(tick, fill=TICK, width=width, joint="curve")
    for x, y in tick:
        draw.ellipse((x - width / 2, y - width / 2, x + width / 2, y + width / 2), fill=TICK)

    # The App Store rejects icons with transparency, so this stays RGB with no alpha channel.
    image.resize((SIZE, SIZE), Image.LANCZOS).save(OUT, optimize=True)
    print("Wrote", OUT)


if __name__ == "__main__":
    main()
