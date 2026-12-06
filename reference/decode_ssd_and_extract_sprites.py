#!/usr/bin/env python3
"""
Decode Frak! (1984 Aardvark Software) BBC Micro Disc006-Frak.ssd archive,
save decrypted/relocated binaries, and extract all 92 Mode 1 sprites as PNGs.
"""

from __future__ import annotations
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
SSD_PATH = ROOT / "reference" / "Disc006-Frak.ssd"
DECODED_DIR = ROOT / "reference" / "decoded_ssd"
SPRITES_DIR = ROOT / "reference" / "sprites"
NATIVE_DIR = SPRITES_DIR / "native_1x"

# Exact BBC Micro Mode 1 Level 1 palette from $14ED / $1968:
# Logical colour 0 = Cyan (sky / transparent inside sprite masks)
# Logical colour 1 = Magenta
# Logical colour 2 = Yellow
# Logical colour 3 = Black
PALETTE_RGBA = {
    0: (0, 0, 0, 0),          # Transparent (for isolated sprites)
    1: (255, 0, 255, 255),    # Magenta
    2: (255, 255, 0, 255),    # Yellow
    3: (0, 0, 0, 255),        # Black
}
SKY_CYAN = (0, 255, 255, 255)


def s8(b: int) -> int:
    return b if b < 128 else b - 256


def parse_dfs_catalog(ssd: bytes) -> list[dict]:
    num_files = ssd[0x105] // 8
    entries = []
    for i in range(num_files):
        n_off = 8 + i * 8
        m_off = 0x108 + i * 8
        name = ssd[n_off:n_off + 7].decode("ascii", errors="replace").rstrip(" ")
        dir_ch = chr(ssd[n_off + 7] & 0x7F)
        locked = bool(ssd[n_off + 7] & 0x80)
        load = ssd[m_off] | (ssd[m_off + 1] << 8)
        exe = ssd[m_off + 2] | (ssd[m_off + 3] << 8)
        length = ssd[m_off + 4] | (ssd[m_off + 5] << 8)
        extra = ssd[m_off + 6]
        sec = ssd[m_off + 7] | ((extra & 0x03) << 8)
        load |= ((extra >> 2) & 0x03) << 16
        length |= ((extra >> 4) & 0x03) << 16
        exe |= ((extra >> 6) & 0x03) << 16
        entries.append({
            "dfs_name": f"{dir_ch}.{name}",
            "name": name,
            "dir": dir_ch,
            "locked": locked,
            "load": load,
            "exec": exe,
            "length": length,
            "sector": sec,
            "data": ssd[sec * 256 : sec * 256 + length],
        })
    return entries


def decrypt_frak3(f2: bytes, f3: bytes) -> bytearray:
    """Exact replica of the $237D / $2354 decryptor in Disc006-Frak.ssd."""
    out = bytearray(len(f3) - 0x100)
    kptr = 0x204C
    r98 = 1
    c = 1
    for i, b in enumerate(f3[0x100:]):
        t1 = r98 + f2[kptr - 0x204C] + c
        c = 1 if t1 > 255 else 0
        t2 = (t1 & 0xFF) + b + c
        c = 1 if t2 > 255 else 0
        r98 = t2 & 0xFF
        out[i] = r98
        kptr += 1
        if kptr == 0x2639:
            kptr = 0x204C
    return out


def build_runtime_ram(f2: bytes, f3_header: bytes, f3_dec: bytes) -> bytearray:
    """Apply the 8 startup JSR $47DF relocations at $46A6..$46ED."""
    ram = bytearray(0x6000)
    ram[0x204C : 0x204C + len(f2)] = f2
    ram[0x2F00:0x3000] = f3_header
    ram[0x3000 : 0x3000 + len(f3_dec)] = f3_dec

    relocations = [
        (0x3000, 0x0B00, 0x01F3),
        (0x31F3, 0x0D01, 0x14EB),
        (0x482C, 0x1FFD, 0x1003),  # Complete sprite bank ($1FFD..$2FFF)
        (0x592F, 0x0507, 0x02F8),
        (0x5C27, 0x0880, 0x0024),
        (0x582F, 0x0A00, 0x0100),  # Mode 1 transparency LUT
        (0x44EB, 0x01A4, 0x005C),  # Self-modifying blitter stub
        (0x4543, 0x0380, 0x0110),  # The Cast / intro screen
    ]
    for src, dst, ln in relocations:
        ram[dst : dst + ln] = ram[src : src + ln]
    return ram


def decode_mode1_byte(byte_val: int) -> list[int]:
    """Decode 1 BBC Micro Mode 1 byte into 4 logical pixel indices (left to right)."""
    pixels = []
    for p in range(4):
        b0 = (byte_val >> (3 - p)) & 1
        b1 = (byte_val >> (7 - p)) & 1
        pixels.append((b1 << 1) | b0)
    return pixels


class SpriteExtractor:
    def __init__(self, ram: bytearray):
        self.ram = ram
        self.count = 0x5C  # 92 sprites ($00..$5B)
        self.descriptors = []
        for i in range(self.count):
            dx = s8(ram[0x1FFD + i])
            dy = s8(ram[0x2059 + i])
            lo = ram[0x20B5 + i]
            hi = ram[0x2111 + i]
            wf = ram[0x216D + i]
            ht = ram[0x21C9 + i]
            w = wf & 0x7F
            vflip = bool(wf & 0x80)
            self.descriptors.append({
                "id": i,
                "dx": dx,
                "dy": dy,
                "lo": lo,
                "hi": hi,
                "w": w,
                "vflip": vflip,
                "h": ht,
            })

    def collect_draws(self, sprite_id: int, bx_bytes: int = 0, by_up: int = 0) -> list[tuple[int, int, int, int]]:
        """Return list of (x_px, y_up, color_idx, sprite_id) relative to origin (0, 0)."""
        d = self.descriptors[sprite_id]
        w, h = d["w"], d["h"]
        out: list[tuple[int, int, int, int]] = []

        if w == 0:
            # Composite sprite: table at $1FFD + (lo | hi<<8) with h entries of (sub_id, dx, dy)
            addr = 0x1FFD + (d["lo"] | (d["hi"] << 8))
            for k in range(h):
                sub_id = self.ram[addr + k * 3]
                sdx = s8(self.ram[addr + k * 3 + 1])
                sdy = s8(self.ram[addr + k * 3 + 2])
                out.extend(self.collect_draws(sub_id, bx_bytes + sdx, by_up + sdy))
            return out

        x0_bytes = bx_bytes + d["dx"]
        y0_up = by_up + d["dy"]

        if d["hi"] & 0x80:
            # Solid fill sprite using pattern byte `lo`
            pix = decode_mode1_byte(d["lo"])
            for col in range(w):
                for row in range(h):
                    y = y0_up + row
                    for p, c in enumerate(pix):
                        if c != 0:
                            out.append(((x0_bytes + col) * 4 + p, y, c, sprite_id))
            return out

        # Leaf bitmap sprite: column-major w bytes wide, h scanlines tall.
        # Byte index r=0 is top scanline when un-flipped (or bottom when vflip/$80 is set).
        addr = 0x1FFD + (d["lo"] | (d["hi"] << 8))
        for col in range(w):
            for row in range(h):
                src_row = row if d["vflip"] else (h - 1 - row)
                b = self.ram[addr + col * h + src_row]
                y = y0_up + row
                for p, c in enumerate(decode_mode1_byte(b)):
                    if c != 0:
                        out.append(((x0_bytes + col) * 4 + p, y, c, sprite_id))
        return out

    def render_sprite(self, sprite_id: int, pad: int = 1, bg_rgba=(0, 0, 0, 0)) -> Image.Image:
        pts = self.collect_draws(sprite_id)
        if not pts:
            return Image.new("RGBA", (8, 8), bg_rgba)
        min_x = min(p[0] for p in pts)
        max_x = max(p[0] for p in pts)
        min_y = min(p[1] for p in pts)
        max_y = max(p[1] for p in pts)
        w = (max_x - min_x + 1) + pad * 2
        h = (max_y - min_y + 1) + pad * 2
        img = Image.new("RGBA", (w, h), bg_rgba)
        px = img.load()
        for x, y_up, c, _ in pts:
            ix = (x - min_x) + pad
            iy = (max_y - y_up) + pad  # invert y_up -> top-down image Y
            px[ix, iy] = PALETTE_RGBA[c]
        return img


def make_contact_sheet(
    extractor: SpriteExtractor,
    items: list[tuple[int, str]],
    cols: int,
    scale: int,
    cell_w: int,
    cell_h: int,
    title: str,
) -> Image.Image:
    font = ImageFont.load_default()
    rows = (len(items) + cols - 1) // cols
    header_h = 34
    sheet = Image.new("RGBA", (cols * cell_w, header_h + rows * cell_h), (24, 28, 36, 255))
    draw = ImageDraw.Draw(sheet)
    draw.text((12, 10), title, fill=(255, 255, 0, 255), font=font)

    for idx, (sid, label) in enumerate(items):
        r, c = divmod(idx, cols)
        x0 = c * cell_w
        y0 = header_h + r * cell_h
        # Sky box inside cell
        draw.rectangle([x0 + 4, y0 + 4, x0 + cell_w - 5, y0 + cell_h - 22], fill=SKY_CYAN, outline=(80, 90, 110, 255))
        spr = extractor.render_sprite(sid, pad=0)
        sw, sh = spr.size
        # Scale crisp nearest-neighbor, fitting inside cell if huge
        s = scale
        while sw * s > cell_w - 16 or sh * s > cell_h - 32:
            if s <= 1:
                break
            s -= 1
        spr_s = spr.resize((max(1, sw * s), max(1, sh * s)), Image.Resampling.NEAREST)
        px = x0 + (cell_w - spr_s.width) // 2
        py = y0 + 4 + ((cell_h - 26) - spr_s.height) // 2
        sheet.paste(spr_s, (px, py), spr_s)
        draw.text((x0 + 6, y0 + cell_h - 17), label, fill=(235, 240, 248, 255), font=font)
    return sheet


def main() -> None:
    ssd = SSD_PATH.read_bytes()
    entries = parse_dfs_catalog(ssd)

    DECODED_DIR.mkdir(parents=True, exist_ok=True)
    SPRITES_DIR.mkdir(parents=True, exist_ok=True)
    NATIVE_DIR.mkdir(parents=True, exist_ok=True)

    by_name = {e["name"]: e for e in entries}
    for e in entries:
        fname = {
            "!BOOT": "BOOT.txt",
            "Frak-L": "Frak-L.bin",
            "Frak": "Frak.bin",
            "FrakScr": "FrakScr.bin",
            "Frak2": "Frak2.bin",
            "Frak3": "Frak3_encrypted_2f00_5c4b.bin",
        }.get(e["name"], f"{e['name']}.bin")
        (DECODED_DIR / fname).write_bytes(e["data"])

    f2 = by_name["Frak2"]["data"]
    f3 = by_name["Frak3"]["data"]
    f3_header = f3[:0x100]
    f3_dec = decrypt_frak3(f2, f3)
    ram = build_runtime_ram(f2, f3_header, f3_dec)

    (DECODED_DIR / "Frak3_header_2f00_2fff.bin").write_bytes(f3_header)
    (DECODED_DIR / "Frak3_decrypted_3000_5c4a.bin").write_bytes(f3_dec)
    (DECODED_DIR / "Frak_runtime_ram_0000_5fff.bin").write_bytes(ram)
    (DECODED_DIR / "Frak_sprite_bank_1ffd_2fff.bin").write_bytes(ram[0x1FFD:0x3000])

    readme = [
        "# Decoded Disc006-Frak.ssd Reference Archive",
        "",
        "Extracted from `Frak/reference/Disc006-Frak.ssd` (Acorn DFS, 204,800 bytes).",
        "",
        "## DFS Catalog",
        "",
        "| DFS File | Local File | Load | Exec | Length | Sector |",
        "|---|---|---:|---:|---:|---:|",
    ]
    for e in entries:
        readme.append(
            f"| `{e['dfs_name']}` | `...` | `${e['load']:04X}` | `${e['exec']:04X}` | `0x{e['length']:04X}` | `{e['sector']}` |"
        )
    readme.extend([
        "",
        "## Decrypted & Relocated Artifacts",
        "",
        "- `Frak3_header_2f00_2fff.bin` — Plaintext `$2F00..$2FFF` (`0x100` bytes).",
        "- `Frak3_decrypted_3000_5c4a.bin` — Decrypted main game binary (`$3000..$5C4A`, `0x2C4B` bytes) decoded via the `$237D`/`$2354` chained-carry ADC decryptor using keystream `$.Frak2` (`$204C..$2638`).",
        "- `Frak_runtime_ram_0000_5fff.bin` — Reconstructed 24 KB BBC Micro RAM after executing the 8 `JSR $47DF` relocations at `$46A6..$46ED` (entry point `$468B` -> `$0380`).",
        "- `Frak_sprite_bank_1ffd_2fff.bin` — Relocated sprite descriptor tables (`$1FFD..$2224`, 92 sprites `$00..$5B`) and Mode 1 pixel/composite tables (`$2225..$2FFF`).",
        "",
        "## Mode 1 Palette (Level 1)",
        "",
        "- Colour `0`: Sky / Transparent (Cyan `#00FFFF`)",
        "- Colour `1`: Magenta (`#FF00FF`)",
        "- Colour `2`: Yellow (`#FFFF00`)",
        "- Colour `3`: Black (`#000000`)",
    ])
    (DECODED_DIR / "README.md").write_text("\n".join(readme) + "\n")

    ext = SpriteExtractor(ram)

    # Save all leaf sprites ($00..$27) at 1x native and 4x crisp PNG
    for sid in range(0x28):
        img1 = ext.render_sprite(sid, pad=1)
        img1.save(NATIVE_DIR / f"leaf_{sid:02X}.png")
        img4 = img1.resize((img1.width * 4, img1.height * 4), Image.Resampling.NEAREST)
        img4.save(SPRITES_DIR / f"leaf_{sid:02X}.png")

    # Save key composite sprites ($34..$5B) at 1x native and 4x PNG
    for sid in range(0x34, 0x5C):
        img1 = ext.render_sprite(sid, pad=1)
        img1.save(NATIVE_DIR / f"comp_{sid:02X}.png")
        img4 = img1.resize((img1.width * 4, img1.height * 4), Image.Resampling.NEAREST)
        img4.save(SPRITES_DIR / f"comp_{sid:02X}.png")

    # Save named character, item, hazard, and tile sprites at 4x PNG
    named_dir = SPRITES_DIR / "named"
    named_dir.mkdir(parents=True, exist_ok=True)
    named_map = {
        0x34: "trogg_walk_right_1",
        0x35: "trogg_walk_right_2",
        0x36: "trogg_walk_right_3",
        0x37: "trogg_walk_right_4",
        0x38: "trogg_walk_left_1",
        0x39: "trogg_walk_left_2",
        0x3A: "trogg_walk_left_3",
        0x3B: "trogg_walk_left_4",
        0x3C: "trogg_lunge_right",
        0x3D: "trogg_lunge_left",
        0x13: "trogg_climb_1",
        0x14: "trogg_climb_2",
        0x0D: "yoyo_puck_1",
        0x0E: "yoyo_puck_2",
        0x12: "scrubbly",
        0x1D: "hooter",
        0x1E: "poglet",
        0x22: "frak_bubble",
        0x17: "key",
        0x16: "gem",
        0x23: "light_bulb",
        0x27: "balloon",
        0x25: "dagger_1",
        0x26: "dagger_2",
        0x11: "tile_turf_pod",
        0x4F: "platform_turf_3",
        0x24: "tile_ladder_rung",
        0x58: "ladder_section",
        0x00: "tile_rope",
        0x44: "platform_log",
        0x15: "tile_cornice",
        0x40: "platform_cornice_4",
        0x4B: "chain_section",
    }
    for sid, name in named_map.items():
        img1 = ext.render_sprite(sid, pad=1)
        img4 = img1.resize((img1.width * 4, img1.height * 4), Image.Resampling.NEAREST)
        img4.save(named_dir / f"{name}.png")

    # Curated showcase sheet
    cast_items = [
        (0x35, "Trogg R ($35)"),
        (0x38, "Trogg L ($38)"),
        (0x3C, "Trogg Throw ($3C)"),
        (0x13, "Trogg Climb ($13)"),
        (0x12, "Scrubbly ($12)"),
        (0x1D, "Hooter ($1D)"),
        (0x1E, "Poglet ($1E)"),
        (0x22, "FRAK! ($22)"),
        (0x17, "Key ($17)"),
        (0x16, "Gem ($16)"),
        (0x23, "Light Bulb ($23)"),
        (0x0D, "Yo-Yo ($0D)"),
        (0x27, "Balloon ($27)"),
        (0x25, "Dagger ($25)"),
        (0x4F, "Turf Platform ($4F)"),
        (0x44, "Log Platform ($44)"),
        (0x40, "Cornice ($40)"),
        (0x58, "Ladder ($58)"),
        (0x00, "Rope ($00)"),
        (0x4B, "Chain ($4B)"),
    ]
    make_contact_sheet(
        ext, cast_items, cols=5, scale=4, cell_w=240, cell_h=190,
        title="FRAK! (1984 BBC Micro) - Cast, Items & Terrain Sprites (Original 4x Mode 1)",
    ).save(SPRITES_DIR / "cast_and_key_sprites_sheet.png")

    # Save contact sheets
    leaf_items = [(sid, f"${sid:02X} ({ext.descriptors[sid]['w']*4}x{ext.descriptors[sid]['h']})") for sid in range(0x28)]
    make_contact_sheet(
        ext, leaf_items, cols=8, scale=4, cell_w=175, cell_h=175,
        title="FRAK! (1984 BBC Micro) - Leaf Sprites $00..$27 (4x Mode 1 Pixels, Level 1 Palette)",
    ).save(SPRITES_DIR / "all_leaf_sprites_sheet.png")

    comp_items = [(sid, f"${sid:02X} (n={ext.descriptors[sid]['h']})") for sid in range(0x34, 0x5C)]
    make_contact_sheet(
        ext, comp_items, cols=6, scale=3, cell_w=240, cell_h=190,
        title="FRAK! (1984 BBC Micro) - Composite Sprites $34..$5B (Trogg, Platforms, Ladders, Ropes)",
    ).save(SPRITES_DIR / "all_composite_sprites_sheet.png")

    print(f"Decoded SSD written to {DECODED_DIR}")
    print(f"Extracted 92 sprites & sheets to {SPRITES_DIR}")


if __name__ == "__main__":
    main()
