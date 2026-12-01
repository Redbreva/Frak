#!/usr/bin/env python3
"""
Export the exact 1984 BBC Micro Frak! Level 1, 2, and 3 geometries,
Trogg starts, enemies, keys, light bulbs, and gems into Sources/FrakCore/LevelData.swift.
Coordinates are converted from BBC Mode 1 pixels (Y-down in [0..255]) to FrakCore
world units scaled by WorldConfig.bbcScale (= 2.0).
"""

from __future__ import annotations
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parent.parent
RAM_PATH = ROOT / "reference" / "decoded_ssd" / "Frak_runtime_ram_0000_5fff.bin"
SWIFT_OUT = ROOT / "Sources" / "FrakCore" / "LevelData.swift"

sys.path.insert(0, str(ROOT / "reference"))
from decode_ssd_and_extract_sprites import SpriteExtractor  # noqa: E402
from render_original_levels import decode_level  # noqa: E402

SCALE = 2.0

# Exact unit count lookup per terrain/climbable sprite ID
PLATFORM_UNITS = {
    0x11: 1, 0x4E: 2, 0x51: 5, 0x52: 6,  # Level 1 turf pods (16px wide each)
    0x44: 1, 0x45: 1, 0x46: 1, 0x47: 1, 0x48: 1, 0x49: 1,  # Level 2 complete logs
    0x15: 1, 0x3E: 2, 0x3F: 3, 0x40: 4, 0x41: 5, 0x43: 7,  # Level 3 cornices (12px wide each)
}
CLIMB_UNITS = {
    0x24: 1, 0x57: 2, 0x58: 3, 0x59: 4,  # Level 1 ladders (14px tall each)
    0x00: 1, 0x54: 2, 0x55: 3, 0x56: 4,  # Level 2 ropes (25px stride + 1px overlap)
    0x4A: 1, 0x4B: 2, 0x4C: 3, 0x4D: 4,  # Level 3 chains (14px hook + n*14px mid + 6px cap)
}

LEVEL_META = [
    (0, 0x05D4, ".prehistoricSkies", ".scrubbly", 1440.0),  # max X = 689px * 2 = 1378 -> 1440
    (1, 0x0689, ".jungleCanopy",     ".poglet",   1200.0),  # max X = 556px * 2 = 1112 -> 1200
    (2, 0x073C, ".citySkyline",      ".hooter",   1536.0),  # max X = 742px * 2 = 1484 -> 1536
]


def extract_bbox(ext: SpriteExtractor, spr: int, xb: int, yup: int) -> tuple[float, float, float, float]:
    pts = ext.collect_draws(spr, bx_bytes=xb, by_up=yup)
    x0 = min(p[0] for p in pts) * SCALE
    x1 = (max(p[0] for p in pts) + 1) * SCALE
    y0 = min(255 - p[1] for p in pts) * SCALE
    y1 = (max(255 - p[1] for p in pts) + 1) * SCALE
    return x0, y0, x1, y1


def emit_swift() -> str:
    ram = bytearray(RAM_PATH.read_bytes())
    ext = SpriteExtractor(ram)

    out = [
        "// Auto-generated from Disc006-Frak.ssd by reference/export_original_levels_swift.py",
        "import Foundation",
        "",
        "public enum LevelData {",
        "    public static func level(index: Int) -> LevelBlueprint {",
        "        let normalized = ((index % 3) + 3) % 3",
        "        switch normalized {",
        "        case 0: return level1",
        "        case 1: return level2",
        "        default: return level3",
        "        }",
        "    }",
        "",
    ]

    for idx, addr, theme, enemy_kind, world_w in LEVEL_META:
        _, objs = decode_level(ram, addr)
        platforms = []
        raw_climbs = []
        statues = []
        pickups = []
        start_pos = (82.0, 416.0)
        next_id = 1

        for cat, spr, xb, yup in objs:
            x0, y0, x1, y1 = extract_bbox(ext, spr, xb, yup)
            cx = 0.5 * (x0 + x1)
            cy = 0.5 * (y0 + y1)
            if cat == "F":
                # Floor collision height for logs ($44..$48) uses 12*2=24u body, turf/cornice 14*2=28u
                body_h = 24.0 if spr in (0x44, 0x45, 0x46, 0x47, 0x48, 0x49) else (y1 - y0)
                platforms.append((x0, x1, y0, y1, y0 + body_h, spr, PLATFORM_UNITS[spr]))
            elif cat == "L":
                raw_climbs.append((cx, 0.5 * (x1 - x0), y0, y1, spr, CLIMB_UNITS[spr]))
            elif cat == "T":
                # Align Trogg feet cleanly onto exact supporting platform topY
                start_pos = (cx, y1)
            elif cat == "M":
                statues.append((next_id, enemy_kind, cx, y1, ".left"))
                next_id += 1
            elif cat == "K":
                kind = ".key" if spr == 0x17 else (".lightBulb" if spr == 0x23 else ".gem")
                pickups.append((next_id, kind, cx, cy))
                next_id += 1

        # Match startPos Y cleanly to its supporting platform topY
        for p in platforms:
            if p[0] - 8 <= start_pos[0] <= p[1] + 8 and abs(p[2] - start_pos[1]) <= 6:
                start_pos = (start_pos[0], p[2])
                break

        # Link every climbable's climbTopY directly to the top surface of its attached platform above
        # Prefer platforms whose horizontal span strictly covers cx (attached directly above the ladder).
        climbs = []
        for cx, hw, vtop, vbot, spr, units in raw_climbs:
            climb_top = vtop
            exact_hits = [
                (abs((vtop - ptop) - (24.0 if idx == 1 else 28.0)), vtop - ptop, ptop)
                for px0, px1, ptop, pbot, _, _, _ in platforms
                if px0 <= cx <= px1 and 0.0 <= (vtop - ptop) <= 32.0
            ]
            if exact_hits:
                exact_hits.sort()
                climb_top = exact_hits[0][2]
            else:
                near_hits = [
                    (vtop - ptop, ptop)
                    for px0, px1, ptop, pbot, _, _, _ in platforms
                    if px0 - 12.0 <= cx <= px1 + 12.0 and 0.0 <= (vtop - ptop) <= 32.0
                ]
                if near_hits:
                    near_hits.sort()
                    climb_top = near_hits[0][1]
            climbs.append((cx, hw, vtop, climb_top, vbot, spr, units))

        lvl_num = idx + 1
        out.append(f"    private static let level{lvl_num} = LevelBlueprint(")
        out.append(f"        index: {idx},")
        out.append(f"        theme: {theme},")
        out.append(f"        worldWidth: {world_w:.1f},")
        out.append(f"        platforms: [")
        for x0, x1, y0, y1, _, spr, units in platforms:
            out.append(f"            PlatformPiece(minX: {x0:.1f}, maxX: {x1:.1f}, topY: {y0:.1f}, bottomY: {y1:.1f}, spriteId: 0x{spr:02X}, unitCount: {units}),")
        out.append("        ],")
        out.append("        climbables: [")
        for cx, hw, vtop, ctop, vbot, spr, units in climbs:
            out.append(f"            ClimbablePiece(centerX: {cx:.1f}, halfWidth: {hw:.1f}, visualTopY: {vtop:.1f}, climbTopY: {ctop:.1f}, bottomY: {vbot:.1f}, spriteId: 0x{spr:02X}, unitCount: {units}),")
        out.append("        ],")
        out.append(f"        startPos: Vec2({start_pos[0]:.1f}, {start_pos[1]:.1f}),")
        out.append("        statues: [")
        for sid, ek, x, y, fac in statues:
            out.append(f"            EnemyStatue(id: {sid}, kind: {ek}, pos: Vec2({x:.1f}, {y:.1f}), facing: {fac}),")
        out.append("        ],")
        out.append("        pickups: [")
        for pid, pk, x, y in pickups:
            out.append(f"            PickupItem(id: {pid}, kind: {pk}, pos: Vec2({x:.1f}, {y:.1f})),")
        out.append("        ]")
        out.append("    )")
        out.append("")

    out.append("}")
    return "\n".join(out) + "\n"


def main() -> None:
    SWIFT_OUT.write_text(emit_swift())
    print(f"Wrote exact 1984 level data to {SWIFT_OUT}")


if __name__ == "__main__":
    main()
