#!/usr/bin/env python3
"""
Normalize, baseline-align, defringe, and package 3D Trogg sprites,
yoyo sprites, and HUD troggHead icon from macOS Vision cutouts into
Frak/reference/sprites_hires/.
"""

from __future__ import annotations

from pathlib import Path
import cv2
import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
SRC_DIR = ROOT / "reference" / "trogg_3d_source"
CUT_DIR = SRC_DIR / "cutouts"
RAW_VIDEO_DIR = Path("/tmp/trogg_3d_raw")
OUT_DIR = ROOT / "reference" / "sprites_hires"

WALK_R_KEYS = [f"troggWalkR{i}" for i in range(8)]
WALK_L_KEYS = [f"troggWalkL{i}" for i in range(8)]
IDLE_KEYS = ["troggIdleR", "troggIdleL"]
ALL_TROGG_VIDEO_KEYS = WALK_R_KEYS + WALK_L_KEYS + IDLE_KEYS

FOOT_BASELINE_Y = 280  # 8 px ground margin inside 288 px height (matches 1-BBC-px pad)
WALK_CANVAS = (240, 288)
CLIMB_CANVAS = (176, 288)
YOYO_CANVAS = (128, 128)
HEAD_CANVAS = (112, 112)


def repair_cutout_holes(im: Image.Image, raw_rgb_path: Path | None, max_hole_area: int) -> Image.Image:
    """Restore small false interior alpha holes (e.g., yellow yoyo crescent) from raw RGB."""
    arr = np.array(im.convert("RGBA"), dtype=np.uint8)
    a = arr[..., 3]
    mask = (a >= 128).astype(np.uint8)
    h, w = mask.shape
    ff = mask.copy()
    cv2.floodFill(ff, np.zeros((h + 2, w + 2), np.uint8), (0, 0), 2)
    holes = (ff == 0).astype(np.uint8)
    if holes.sum() == 0:
        return im

    n_labels, labels, stats, _ = cv2.connectedComponentsWithStats(holes)
    fill_mask = np.zeros((h, w), dtype=bool)
    for i in range(1, n_labels):
        if int(stats[i, cv2.CC_STAT_AREA]) <= max_hole_area:
            fill_mask |= (labels == i)
    if not fill_mask.any():
        return im

    # Dilate fill slightly by 1 px so seam with Vision mask has no grey/transparent hairline
    dilated = cv2.dilate(fill_mask.astype(np.uint8), np.ones((3, 3), np.uint8)) > 0
    if raw_rgb_path is not None and raw_rgb_path.exists():
        raw_rgb = np.array(Image.open(raw_rgb_path).convert("RGB"), dtype=np.uint8)
        if raw_rgb.shape[:2] == arr.shape[:2]:
            arr[dilated, :3] = raw_rgb[dilated]
    arr[dilated, 3] = 255
    return Image.fromarray(arr, mode="RGBA")


def clean_cutout(im: Image.Image) -> Image.Image:
    """Trim tiny noise alpha and clamp matte edges cleanly without grey halo."""
    arr = np.array(im.convert("RGBA"), dtype=np.float32)
    alpha = arr[..., 3]
    # Suppress faint background compression noise (< 18 / 255)
    alpha = np.where(alpha < 18.0, 0.0, alpha)
    # Tighten soft outer fringe smoothly while preserving interior anti-aliasing
    alpha = np.clip((alpha - 18.0) / (245.0 - 18.0) * 255.0, 0.0, 255.0)
    arr[..., 3] = alpha
    arr[alpha == 0.0, :3] = 0.0
    return Image.fromarray(np.round(arr).astype(np.uint8), mode="RGBA")


def tight_bbox(im: Image.Image, thresh: int = 12) -> tuple[int, int, int, int]:
    arr = np.array(im)
    ys, xs = np.where(arr[..., 3] > thresh)
    if len(xs) == 0:
        return (0, 0, im.width, im.height)
    return (int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1)


def head_x_median(im: Image.Image) -> float:
    """Median X of opaque pixels in top 35% of character bounding box."""
    arr = np.array(im)
    ys, xs = np.where(arr[..., 3] > 24)
    if len(xs) == 0:
        return im.width * 0.5
    y_top = int(ys.min())
    y_cut = y_top + int((ys.max() - y_top) * 0.35)
    top_xs = xs[ys <= y_cut]
    return float(np.median(top_xs))


def place_on_canvas(
    crop: Image.Image,
    scale: float,
    canvas_size: tuple[int, int],
    foot_y: int,
    head_offset_x: float,
    target_head_x: float | None,
) -> Image.Image:
    nw = max(1, int(round(crop.width * scale)))
    nh = max(1, int(round(crop.height * scale)))
    resized = crop.resize((nw, nh), Image.LANCZOS)

    cw, ch = canvas_size
    if target_head_x is not None:
        paste_x = int(round(target_head_x - head_offset_x * scale))
    else:
        paste_x = (cw - nw) // 2
    paste_x = max(2, min(cw - nw - 2, paste_x))

    paste_y = foot_y - nh
    if paste_y < 2:
        paste_y = 2

    out = Image.new("RGBA", canvas_size, (0, 0, 0, 0))
    out.alpha_composite(resized, (paste_x, paste_y))
    return out


def make_trogg_head(idle_cutout: Image.Image) -> Image.Image:
    """Extract a crisp 112x112 HUD head+hair+nose portrait from troggIdleR cutout."""
    x0, y0, x1, y1 = tight_bbox(idle_cutout)
    ch = y1 - y0
    # Top ~34% captures crown hair, brown back hair tip, expressive eye, smiling jaw & nose
    head_crop = idle_cutout.crop((x0, y0, x1, y0 + int(round(ch * 0.34))))
    hx0, hy0, hx1, hy1 = tight_bbox(head_crop)
    head_tight = head_crop.crop((hx0, hy0, hx1, hy1))

    cw, ch_out = HEAD_CANVAS
    scale = min((cw - 12) / head_tight.width, (ch_out - 12) / head_tight.height)
    nw = max(1, int(round(head_tight.width * scale)))
    nh = max(1, int(round(head_tight.height * scale)))
    resized = head_tight.resize((nw, nh), Image.LANCZOS)
    out = Image.new("RGBA", HEAD_CANVAS, (0, 0, 0, 0))
    out.alpha_composite(resized, ((cw - nw) // 2, (ch_out - nh) // 2))
    return out


def make_yoyo_sprites(yoyo_cutout: Image.Image) -> tuple[Image.Image, Image.Image]:
    bx0, by0, bx1, by1 = tight_bbox(yoyo_cutout)
    tight = yoyo_cutout.crop((bx0, by0, bx1, by1))
    cw, ch = YOYO_CANVAS
    target = int(round(cw * 0.86))
    scale = min(target / tight.width, target / tight.height)
    nw = max(1, int(round(tight.width * scale)))
    nh = max(1, int(round(tight.height * scale)))
    resized = tight.resize((nw, nh), Image.LANCZOS)
    y0 = Image.new("RGBA", YOYO_CANVAS, (0, 0, 0, 0))
    y0.alpha_composite(resized, ((cw - nw) // 2, (ch - nh) // 2))
    y1 = y0.rotate(180, resample=Image.BICUBIC)
    return y0, y1


def tunic_bounds(im: Image.Image) -> tuple[int, int]:
    """Vertical (top, bottom) bounds of Trogg's yellow tunic for consistent climb body scaling."""
    arr = np.array(im.convert("RGBA"))
    mask = (arr[..., 3] > 128) & (arr[..., 0] > 180) & (arr[..., 1] > 140) & (arr[..., 2] < 90)
    ys = np.where(mask)[0]
    if len(ys) == 0:
        b = tight_bbox(im)
        return b[1], b[3]
    return int(ys.min()), int(ys.max()) + 1


def place_climb_matched(
    im: Image.Image,
    scale: float,
    target_tunic_cy: float,
    canvas_size: tuple[int, int] = CLIMB_CANVAS,
) -> Image.Image:
    cb = tight_bbox(im)
    crop = im.crop(cb)
    ty0, ty1 = tunic_bounds(im)
    tunic_cy_local = ((ty0 + ty1) * 0.5) - cb[1]
    scale = min(scale, (canvas_size[0] - 8) / crop.width, (FOOT_BASELINE_Y - 4) / crop.height)
    nw = max(1, int(round(crop.width * scale)))
    nh = max(1, int(round(crop.height * scale)))
    resized = crop.resize((nw, nh), Image.LANCZOS)
    paste_x = (canvas_size[0] - nw) // 2
    paste_y = int(round(target_tunic_cy - tunic_cy_local * scale))
    paste_y = max(2, min(canvas_size[1] - nh - 2, paste_y))
    out = Image.new("RGBA", canvas_size, (0, 0, 0, 0))
    out.alpha_composite(resized, (paste_x, paste_y))
    return out


def build_3d_trogg_sprites() -> dict[str, Image.Image]:
    raw_video: dict[str, tuple[Image.Image, tuple[int, int, int, int], float]] = {}
    heights: list[int] = []

    for key in ALL_TROGG_VIDEO_KEYS:
        src = CUT_DIR / f"{key}.png"
        raw_p = RAW_VIDEO_DIR / f"{key}.png"
        im = repair_cutout_holes(Image.open(src), raw_p, max_hole_area=400)
        im = clean_cutout(im)
        bbox = tight_bbox(im)
        crop = im.crop(bbox)
        hx = head_x_median(im) - bbox[0]
        raw_video[key] = (crop, bbox, hx)
        if key.startswith("troggWalk"):
            heights.append(bbox[3] - bbox[1])

    # Global scale anchored so tallest walk frame never touches top edge while foot stays at y=280
    h_ref = float(np.median(heights))
    walk_scale = 266.0 / h_ref

    out: dict[str, Image.Image] = {}
    for key in ALL_TROGG_VIDEO_KEYS:
        crop, bbox, hx = raw_video[key]
        # Respect max width & max height safety
        scale = min(walk_scale, (WALK_CANVAS[0] - 8) / crop.width, (FOOT_BASELINE_Y - 4) / crop.height)
        out[key] = place_on_canvas(
            crop=crop,
            scale=scale,
            canvas_size=WALK_CANVAS,
            foot_y=FOOT_BASELINE_Y,
            head_offset_x=hx,
            target_head_x=WALK_CANVAS[0] * 0.5,
        )

    # Throw Right + flipped Throw Left (upright posture at matching walk_scale height)
    throw_im = clean_cutout(Image.open(CUT_DIR / "troggThrowR.png"))
    tb = tight_bbox(throw_im)
    t_crop = throw_im.crop(tb)
    t_hx = head_x_median(throw_im) - tb[0]
    t_scale = min(walk_scale, (WALK_CANVAS[0] - 8) / t_crop.width, (FOOT_BASELINE_Y - 4) / t_crop.height)
    out["troggThrowR"] = place_on_canvas(
        crop=t_crop,
        scale=t_scale,
        canvas_size=WALK_CANVAS,
        foot_y=FOOT_BASELINE_Y,
        head_offset_x=t_hx,
        target_head_x=WALK_CANVAS[0] * 0.42,
    )
    out["troggThrowL"] = out["troggThrowR"].transpose(Image.FLIP_LEFT_RIGHT)

    # 4-frame rung-synced climb cycle (176x288):
    #   0: left high reach, 1: pull-up/passing, 2: natural right high reach, 3: mirrored pull-up/passing
    climb0_im = clean_cutout(Image.open(CUT_DIR / "troggClimb0.png"))
    cb0 = tight_bbox(climb0_im)
    c_crop0 = climb0_im.crop(cb0)
    c_scale0 = min((CLIMB_CANVAS[0] - 12) / c_crop0.width, 272.0 / c_crop0.height)
    out["troggClimb0"] = place_on_canvas(
        crop=c_crop0,
        scale=c_scale0,
        canvas_size=CLIMB_CANVAS,
        foot_y=FOOT_BASELINE_Y,
        head_offset_x=0.0,
        target_head_x=None,
    )
    t0_y0, t0_y1 = tunic_bounds(climb0_im)
    t0_h = max(1, t0_y1 - t0_y0)
    t0_out_y0, t0_out_y1 = tunic_bounds(out["troggClimb0"])
    t0_out_cy = (t0_out_y0 + t0_out_y1) * 0.5

    climb1_im = clean_cutout(Image.open(CUT_DIR / "troggClimb1.png"))
    t1_y0, t1_y1 = tunic_bounds(climb1_im)
    c_scale1 = c_scale0 * (t0_h / max(1, t1_y1 - t1_y0))
    out["troggClimb1"] = place_climb_matched(climb1_im, c_scale1, t0_out_cy)

    climb2_im = clean_cutout(Image.open(CUT_DIR / "troggClimb2.png"))
    t2_y0, t2_y1 = tunic_bounds(climb2_im)
    c_scale2 = c_scale0 * (t0_h / max(1, t2_y1 - t2_y0))
    out["troggClimb2"] = place_climb_matched(climb2_im, c_scale2, t0_out_cy)

    out["troggClimb3"] = out["troggClimb1"].transpose(Image.FLIP_LEFT_RIGHT)

    # Yo-Yo 0 + Yo-Yo 1 (128x128) — repair solid disk holes from raw JPG
    yoyo_im = repair_cutout_holes(Image.open(CUT_DIR / "yoyo0.png"), SRC_DIR / "yoyo0.jpg", max_hole_area=200_000)
    yoyo_im = clean_cutout(yoyo_im)
    out["yoyo0"], out["yoyo1"] = make_yoyo_sprites(yoyo_im)

    # HUD lives head portrait (112x112)
    idle_r_full = clean_cutout(repair_cutout_holes(Image.open(CUT_DIR / "troggIdleR.png"), RAW_VIDEO_DIR / "troggIdleR.png", max_hole_area=400))
    out["troggHead"] = make_trogg_head(idle_r_full)

    return out


def load_3d_trogg_sprites() -> dict[str, Image.Image]:
    """Return all normalized 3D Trogg/yo-yo/head RGBA images."""
    return build_3d_trogg_sprites()


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    sprites = build_3d_trogg_sprites()
    for name, im in sprites.items():
        im.save(OUT_DIR / f"{name}.png")

    # Build visual verification contact sheet on BBC cyan background
    order = (
        WALK_R_KEYS
        + ["troggIdleR", "troggThrowR", "troggClimb0", "troggClimb1", "troggClimb2", "troggClimb3", "yoyo0"]
        + WALK_L_KEYS
        + ["troggIdleL", "troggThrowL", "yoyo1", "troggHead"]
    )
    cols = 6
    cell_w, cell_h = 156, 206
    pad = 10
    rows = (len(order) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * cell_w + pad * 2, rows * cell_h + 44), (20, 26, 34))
    draw = ImageDraw.Draw(sheet)
    draw.text((16, 12), "3D Trogg + Yo-Yo + HUD Head Contact Sheet (Cyan Matte + Foot Baseline Check)", fill=(255, 255, 100))

    cyan = (0, 235, 245, 255)
    for idx, key in enumerate(order):
        r, c = divmod(idx, cols)
        x0 = pad + c * cell_w
        y0 = 40 + r * cell_h
        im = sprites[key]
        # Scale down uniformly inside cell box preserving aspect ratio
        box_h = cell_h - 26
        sc = min((cell_w - 14) / im.width, box_h / im.height)
        nw = max(1, int(round(im.width * sc)))
        nh = max(1, int(round(im.height * sc)))
        bg = Image.new("RGBA", (nw, nh), cyan)
        bg.alpha_composite(im.resize((nw, nh), Image.LANCZOS))
        px = x0 + (cell_w - nw) // 2
        py = y0 + (box_h - nh)
        sheet.paste(bg.convert("RGB"), (px, py))
        # Subtle baseline guide line
        draw.line([(x0 + 8, y0 + box_h - int(round(8 * sc))), (x0 + cell_w - 8, y0 + box_h - int(round(8 * sc)))], fill=(255, 0, 255), width=1)
        draw.text((x0 + 8, y0 + box_h + 4), key, fill=(220, 230, 240))

    sheet_path = OUT_DIR / "trogg_3d_sheet.png"
    sheet.save(sheet_path)
    print(f"Saved {len(sprites)} 3D sprites to {OUT_DIR}")
    print(f"Saved contact sheet: {sheet_path}")


if __name__ == "__main__":
    main()
