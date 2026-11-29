"""Build the extended system badges from an owner's existing CHA CP2 tile."""

import argparse
from hashlib import sha256
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont


CP2_DIGEST = "9e9b216417b9c02eec7ffd3c0542fa56281c2ff83433d8e5771ed7101e10f1c0"
BLUE = (0, 64, 152, 255)  # Solid ink sampled from the stock CP lettering.
GOLD = (255, 209, 0, 255)
SCALE = 4
MAIN_INK_TOP = 17
MAIN_INK_HEIGHT = 23
MAIN_INK_WIDTH_LIMIT = 90
LABELS = {
    "neogeo": ("NEO", "GEO"),
    "megadrive": ("MEGA", "DRIVE"),
    "sega16": ("SEGA", "SYSTEM 16"),
    "cave": ("CAVE", "68000"),
    "konami": ("KONAMI", "GX456"),
    "iremm72": ("IREM", "M72"),
    "iremm82": ("IREM", "M82"),
    "capcom": ("CAPCOM", "CLASSIC"),
    "mitchell": ("MITCHELL", "ARCADE"),
    "arcade-classic": ("ARCADE", "CLASSIC"),
    "console-classic": ("CONSOLE", "CLASSIC"),
}


def fit(draw, font_path, text, max_size, max_width):
    for size in range(max_size, 5, -1):
        font = ImageFont.truetype(str(font_path), size * SCALE)
        box = draw.textbbox((0, 0), text, font=font)
        if box[2] - box[0] <= max_width * SCALE:
            return font, box
    raise ValueError(f"Could not fit {text!r} in the badge")


def draw_label(base, font_path, top, bottom):
    layer = Image.new("RGBA", (base.width * SCALE, base.height * SCALE))
    draw = ImageDraw.Draw(layer)
    # Give the lettering a pixel of extra top clearance relative to stock CP2.
    # Condense long words horizontally to follow the rounded edge.
    main_font = ImageFont.truetype(str(font_path), 48 * SCALE)
    x0, y0, x1, y1 = draw.textbbox((0, 0), top, font=main_font)
    mask = Image.new("L", (x1 - x0, y1 - y0))
    ImageDraw.Draw(mask).text((-x0, -y0), top, font=main_font, fill=255)
    mask = mask.crop(mask.getbbox())
    height = MAIN_INK_HEIGHT * SCALE
    width = min(round(mask.width * height / mask.height), MAIN_INK_WIDTH_LIMIT * SCALE)
    mask = mask.resize((width, height), Image.Resampling.LANCZOS)
    layer.paste(BLUE, (69 * SCALE - width // 2, MAIN_INK_TOP * SCALE), mask)
    font, (x0, y0, x1, y1) = fit(draw, font_path, bottom, 11, 83)
    half = (x1 - x0) / 2
    draw.rounded_rectangle((66 * SCALE - half, 41 * SCALE, 72 * SCALE + half, 51 * SCALE),
                           radius=SCALE, fill=BLUE)
    draw.text((69 * SCALE - half - x0, 46 * SCALE - (y1 - y0) / 2 - y0),
              bottom, font=font, fill=GOLD)
    return Image.alpha_composite(base, layer.resize(base.size, Image.Resampling.LANCZOS))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stock_cp2", type=Path, help="CP2.png from the owner's CHA")
    parser.add_argument("font", type=Path, help="Local Arial Black font used for the reference artwork")
    parser.add_argument("out", type=Path)
    args = parser.parse_args()
    if sha256(args.stock_cp2.read_bytes()).hexdigest() != CP2_DIGEST:
        parser.error("CP2.png does not match the stock template used to build these badges")
    source = Image.open(args.stock_cp2).convert("RGBA")
    args.out.mkdir(parents=True, exist_ok=True)
    cps3 = source.copy()
    draw = ImageDraw.Draw(cps3)
    draw.rectangle((92, 20, 106, 43), fill=GOLD)
    # Clear the remnant of the original II between the new strokes and the base.
    draw.rectangle((97, 44, 101, 47), fill=GOLD)
    for x in (96, 102):
        draw.line((x, 20, x, 43), fill=BLUE)
    cps3.save(args.out / "cps3.png", optimize=True)

    base = source.copy()
    for y in range(12, 57):
        yellow = []
        for x in range(12, 125):
            r, g, b, _ = source.getpixel((x, y))
            if r > 220 and g > 120 and b < 80:
                yellow.append(x)
        if yellow:
            for x in range(min(yellow), max(yellow) + 1):
                base.putpixel((x, y), GOLD)
    for key, (top, bottom) in LABELS.items():
        draw_label(base, args.font, top, bottom).save(args.out / f"{key}.png", optimize=True)
    print(f"Generated {len(LABELS) + 1} system badges")


if __name__ == "__main__":
    main()
