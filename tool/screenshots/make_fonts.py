#!/usr/bin/env python3
"""Adds the arrow symbols (from DejaVu Sans) to Roboto, for the screenshots.

A phone falls back to another font for symbols Roboto lacks, such as the
key bar's arrows; Flutter's test renderer doesn't, and shows boxes. Needs
fonttools:  pip install fonttools;  python3 tool/screenshots/make_fonts.py
Writes build/screenshot_fonts/Roboto-*.ttf, which screenshots_test.dart uses.
"""
import os
import pathlib
import subprocess
import sys

from fontTools import subset
from fontTools.merge import Merger
from fontTools.ttLib import TTFont

ROOT = pathlib.Path(__file__).resolve().parents[2]
OUT = ROOT / "build/screenshot_fonts"
DEJAVU = pathlib.Path("/usr/share/fonts/truetype/dejavu")


def flutter_fonts():
    flutter = os.environ.get("FLUTTER_ROOT")
    if not flutter:
        exe = subprocess.run(["which", "flutter"], capture_output=True, text=True).stdout.strip()
        if not exe:
            sys.exit("flutter not found")
        flutter = str(pathlib.Path(exe).resolve().parent.parent)
    return pathlib.Path(flutter) / "bin/cache/artifacts/material_fonts"


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    fonts = flutter_fonts()
    for weight, dejavu in [("Regular", "DejaVuSans.ttf"), ("Medium", "DejaVuSans.ttf"), ("Bold", "DejaVuSans-Bold.ttf")]:
        symbols = OUT / f"symbols-{weight}.ttf"
        font = TTFont(DEJAVU / dejavu)
        sub = subset.Subsetter(subset.Options(notdef_outline=True, name_IDs=["*"], layout_features=[]))
        sub.populate(unicodes=range(0x2190, 0x2200))
        sub.subset(font)
        font.save(symbols)
        merged = Merger().merge([str(fonts / f"Roboto-{weight}.ttf"), str(symbols)])
        merged.save(OUT / f"Roboto-{weight}.ttf")
        symbols.unlink()
    print("Wrote", OUT)


if __name__ == "__main__":
    main()
