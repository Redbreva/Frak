#!/usr/bin/env python3
"""
Decode and render the exact 1984 BBC Micro Frak! Level 1, 2, and 3 maps
from Frak/reference/decoded_ssd/Frak_runtime_ram_0000_5fff.bin.
"""

from __future__ import annotations
from pathlib import Path
from PIL import Image, ImageDraw
import sys

ROOT = Path(__file__).resolve().parent.parent
RAM_PATH = ROOT / "reference" / "decoded_ssd" / "Frak_runtime_ram_0000_5fff.bin"
OUT_DIR = ROOT / "reference" / "original_levels"

sys.path.insert(0, str(ROOT / "reference"))
from decode_ssd_and_extract_sprites import SpriteExtractor  # noqa: E402


LEVEL_DEFS = [
    (1, 0x05D4, (0, 255, 255, 255), "Level 1 - Original 1984 Prehistoric Skies (Tag C, @$05D4)"),
    (2, 0x0689, (0, 255, 0, 255),   "Level 2 - Original 1984 Jungle Canopy (Tag J, @$0689)"),
    (3, 0x073C, (255, 0, 0, 255),   "Level 3 - Original 1984 City Skyline (Tag G, @$073C)"),
]

PALETTE_RGBA = {
    1: (255, 0, 255, 255),  # Magenta
    2: (255, 255, 0, 255),  # Yellow
    3: (0, 0, 0, 255),      # Black
}


def decode_level(ram: bytes, addr: int) -> tuple[str, list[tuple[str, int, int, int]]]:
    p = addr
    theme_tag = ram[p]
    p += 1
    tbl = None
    tx = 0
    while ram[0x17AE + tx] < 0x80:
        if ram[0x17AE + tx] == theme_tag:
            tbl = ram[0x17AF + tx] | (ram[0x17B0 + tx] << 8)
            break
        tx += 3
    assert tbl is not None

    objs = []
    while ram[p] < 0x80:
        cat = ram[p]
        p += 1
        y = 0
        while ram[0x0B02 + y] != 0:
            if ram[0x0B02 + y] == cat:
                break
            y += 3
        q = tbl
        while ram[q] < 0x80:
            if ram[q] == y:
                break
            q += 1
            while ram[q] < 0x80:
                q += 1
            q += 1
        while True:
            hdr = ram[p]
            cnt = hdr >> 3
            if cnt == 0:
                p += 1
                break
            var = hdr & 7
            spr = ram[q + 1 + var] & 0x7F
            p += 1
            for _ in range(cnt):
                x_bytes, y_px = ram[p], ram[p + 1]
                p += 2
                objs.append((chr(cat), spr, x_bytes, y_px))
    return chr(theme_tag), objs


def main() -> None:
    ram = bytearray(RAM_PATH.read_bytes())
    ext = SpriteExtractor(ram)
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    # Full BBC virtual level spans X=0..192 bytes (0..768 px), Y_up=0..255 px
    w_px = 768
    h_px = 256

    for lvl_num, addr, sky_col, title in LEVEL_DEFS:
        tag, objs = decode_level(ram, addr)
        img = Image.new("RGBA", (w_px, h_px), sky_col)
        px = img.load()
        # Draw F/L terrain first, then K pickups, then M monsters, then T Trogg
        order = {"F": 0, "L": 1, "K": 2, "M": 3, "T": 4}
        for cat, spr, x_b, y_up in sorted(objs, key=lambda o: order.get(o[0], 5)):
            pts = ext.collect_draws(spr, bx_bytes=x_b, by_up=y_up)
            for x, y, c, _ in pts:
                iy = h_px - 1 - y
                if 0 <= x < w_px and 0 <= iy < h_px and c != 0:
                    px[x, iy] = PALETTE_RGBA[c]

        # Scale 2x cleanly with nearest-neighbor
        scaled = img.resize((w_px * 2, h_px * 2), Image.Resampling.NEAREST)
        out_path = OUT_DIR / f"level{lvl_num}_original.png"
        scaled.save(out_path)
        print(f"Saved {out_path} ({len(objs)} objects, tag={tag})")


if __name__ == "__main__":
    main()
