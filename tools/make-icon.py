#!/usr/bin/env python3
"""Render the PadKeyboard app icon (blue-violet squircle + 3×3 T9 keypad).

Draws at 4× supersampling and downsizes, then writes every size the macOS
AppIcon.appiconset expects (16…1024). Requires Pillow and DejaVu Sans Bold:

    python3 tools/make-icon.py

Output: PadKeyboard/PadKeyboard/Assets.xcassets/AppIcon.appiconset/AppIcon*.png
        icons/pad_icon_1024.png
"""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
ASSETS = ROOT / "PadKeyboard/PadKeyboard/Assets.xcassets/AppIcon.appiconset"
ICONS = ROOT / "icons"
FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"

S = 4                    # supersample factor per 1024 px
U = 1024 * S / 200.0     # one "200-unit" design unit in pixels
INSET = 96 * S           # body inset from the 1024 canvas edge
BODY = 200 * U           # body edge length


def lin(top, bottom, width, height):
    """Vertical two-stop gradient image."""
    grad = Image.new("RGB", (1, height))
    px = grad.load()
    for y in range(height):
        t = y / max(1, height - 1)
        px[0, y] = tuple(round(top[i] + (bottom[i] - top[i]) * t) for i in range(3))
    return grad.resize((width, height))


def main():
    W = 1024 * S
    canvas = Image.new("RGBA", (W, W), (0, 0, 0, 0))

    # --- squircle body with vertical gradient and soft top sheen ------------
    body = Image.new("RGBA", (int(BODY), int(BODY)), (0, 0, 0, 0))
    body.paste(lin((79, 141, 247), (59, 52, 214), int(BODY), int(BODY)), (0, 0))
    sheen = Image.new("RGBA", (int(BODY), int(BODY)), (0, 0, 0, 0))
    sp = sheen.load()
    for y in range(int(BODY)):
        a = int(110 * max(0.0, 1 - y / (BODY * 0.55)) ** 1.5)
        for x in range(int(BODY)):
            sp[x, y] = (255, 255, 255, a)
    body = Image.alpha_composite(body, sheen)

    mask = Image.new("L", (int(BODY), int(BODY)), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [0, 0, BODY - 1, BODY - 1], radius=int(0.225 * BODY), fill=255)
    body.putalpha(mask)

    # soft drop shadow under the tile
    shadow = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    sh = ImageDraw.Draw(shadow)
    sh.rounded_rectangle([INSET, INSET + int(0.012 * W), INSET + BODY, INSET + BODY],
                         radius=int(0.225 * BODY), fill=(20, 20, 80, 90))
    shadow = shadow.filter(ImageFilter.GaussianBlur(int(0.018 * W)))
    canvas = Image.alpha_composite(canvas, shadow)
    canvas.paste(body, (INSET, INSET), body)

    # --- 3×3 keypad grid ----------------------------------------------------
    key = 34.0     # side in design units
    gap = 14.0
    start = (200.0 - (key * 3 + gap * 2)) / 2       # centred
    keys = []
    for r in range(3):
        for c in range(3):
            x = INSET + (start + c * (key + gap)) * U
            y = INSET + (start + r * (key + gap)) * U
            keys.append((x, y, x + key * U, y + key * U))

    # key shadows
    kshadow = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    kd = ImageDraw.Draw(kshadow)
    for (x0, y0, x1, y1) in keys:
        kd.rounded_rectangle([x0, y0 + 0.008 * W, x1, y1 + 0.008 * W],
                             radius=int(0.16 * key * U), fill=(14, 16, 90, 85))
    kshadow = kshadow.filter(ImageFilter.GaussianBlur(int(0.012 * W)))
    canvas = Image.alpha_composite(canvas, kshadow)

    # keys with subtle white→ice gradient
    key_img = lin((255, 255, 255), (232, 238, 255), int(key * U), int(key * U))
    kmask = Image.new("L", key_img.size, 0)
    ImageDraw.Draw(kmask).rounded_rectangle(
        [0, 0, key_img.width - 1, key_img.height - 1], radius=int(0.16 * key * U), fill=255)
    key_rgba = key_img.convert("RGBA")
    key_rgba.putalpha(kmask)

    # digits 1–9
    font = ImageFont.truetype(FONT, int(20 * U))
    draw = ImageDraw.Draw(canvas)
    for i, (x0, y0, x1, y1) in enumerate(keys):
        canvas.paste(key_rgba, (int(x0), int(y0)), key_rgba)
        cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
        draw.text((cx, cy - 0.004 * W), str(i + 1), font=font,
                  fill=(56, 66, 196, 255), anchor="mm")

    # --- export -------------------------------------------------------------
    ASSETS.mkdir(parents=True, exist_ok=True)
    ICONS.mkdir(parents=True, exist_ok=True)
    final = canvas.resize((1024, 1024), Image.LANCZOS)
    final.save(ICONS / "pad_icon_1024.png")
    for s in (16, 32, 64, 128, 256, 512, 1024):
        final.resize((s, s), Image.LANCZOS).save(ASSETS / f"AppIcon{s}.png")
    print("wrote icon sizes 16…1024")


if __name__ == "__main__":
    main()
