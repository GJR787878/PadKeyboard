#!/usr/bin/env python3
"""Regenerate the macOS AppIcon set from the master app icon.

The master artwork is ``icons/pad_icon_1024.png`` (1024×1024 transparent PNG,
the blue-green stacked floating-window design). This script only resizes it to
every size ``AppIcon.appiconset`` expects (16…1024) so the asset catalog and
Launcher icon stay in sync:

    python3 tools/make-icon.py

Requires Pillow.
"""
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
ASSETS = ROOT / "PadKeyboard/PadKeyboard/Assets.xcassets/AppIcon.appiconset"
MASTER = ROOT / "icons/pad_icon_1024.png"


def main() -> None:
    icon = Image.open(MASTER).convert("RGBA")
    if icon.size != (1024, 1024):
        raise SystemExit(f"{MASTER} must be 1024×1024, got {icon.size}")
    ASSETS.mkdir(parents=True, exist_ok=True)
    for size in (16, 32, 64, 128, 256, 512, 1024):
        icon.resize((size, size), Image.LANCZOS).save(
            ASSETS / f"AppIcon{size}.png", optimize=True
        )
    print("wrote AppIcon 16…1024 from", MASTER.relative_to(ROOT))


if __name__ == "__main__":
    main()
