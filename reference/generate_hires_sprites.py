#!/usr/bin/env python3
"""
Generate 8x Hi-Res thin-ink sprites from the original 1984 BBC Micro sprite bank,
verify 4x resolution reduction + 4-colour quantization roundtrip fidelity, render a
3-column comparison sheet, and emit Sources/FrakApp/SpriteBankData.swift with both
authentic 1984 BBC sprite data and verified Hi-Res PNG assets.
"""

from __future__ import annotations
import base64
import io
from pathlib import Path
import sys

import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import binary_dilation, binary_erosion, binary_fill_holes, distance_transform_edt, gaussian_filter
from skimage.morphology import skeletonize

ROOT = Path(__file__).resolve().parent.parent
RAM_PATH = ROOT / "reference" / "decoded_ssd" / "Frak_runtime_ram_0000_5fff.bin"
BANK_PATH = ROOT / "reference" / "decoded_ssd" / "Frak_sprite_bank_1ffd_2fff.bin"
OUT_DIR = ROOT / "reference" / "sprites_hires"
SWIFT_OUT = ROOT / "Sources" / "FrakApp" / "SpriteBankData.swift"

sys.path.insert(0, str(ROOT / "reference"))
from decode_ssd_and_extract_sprites import SpriteExtractor  # noqa: E402
from process_3d_trogg import load_3d_trogg_sprites  # noqa: E402
from process_3d_world import load_3d_world_sprites  # noqa: E402
from render_hires_trogg import render_trogg_sprite  # noqa: E402

SCALE = 8  # 8x Hi-Res per BBC Mode 1 pixel

BBC_RGBA = {
    0: (0, 0, 0, 0),
    1: (255, 0, 255, 255),
    2: (255, 255, 0, 255),
    3: (0, 0, 0, 255),
}

# HD cel-shading tones strictly within BBC Magenta / Yellow / Black hue families
COL_MAG_BASE = np.array([255.0, 20.0, 240.0])
COL_MAG_HIGH = np.array([255.0, 122.0, 252.0])
COL_MAG_SHAD = np.array([204.0, 0.0, 200.0])

COL_YEL_BASE = np.array([255.0, 236.0, 18.0])
COL_YEL_HIGH = np.array([255.0, 255.0, 134.0])
COL_YEL_SHAD = np.array([224.0, 178.0, 0.0])

COL_BLK_BASE = np.array([10.0, 10.0, 15.0])
COL_BLK_HIGH = np.array([46.0, 48.0, 66.0])

COL_INK = np.array([8.0, 8.0, 12.0])

RGBA_MAG = (255, 20, 240, 255)
RGBA_MAG_HI = (255, 122, 252, 255)
RGBA_MAG_SH = (204, 0, 200, 255)
RGBA_YEL = (255, 236, 18, 255)
RGBA_YEL_HI = (255, 255, 134, 255)
RGBA_YEL_SH = (224, 178, 0, 255)
RGBA_BLK = (10, 10, 15, 255)
RGBA_INK = (8, 8, 12, 255)


def sprite_to_label_grid(ext: SpriteExtractor, sprite_id: int) -> np.ndarray:
    pts = ext.collect_draws(sprite_id)
    min_x = min(p[0] for p in pts)
    max_x = max(p[0] for p in pts)
    min_y = min(p[1] for p in pts)
    max_y = max(p[1] for p in pts)
    w = max_x - min_x + 1
    h = max_y - min_y + 1
    grid = np.zeros((h, w), dtype=np.int32)
    for x, y_up, c, _ in pts:
        grid[max_y - y_up, x - min_x] = c
    return grid


def scale2x_labels(arr: np.ndarray) -> np.ndarray:
    padded = np.pad(arr, 1, mode="constant", constant_values=0)
    P = padded[1:-1, 1:-1]
    A = padded[:-2, 1:-1]
    D = padded[2:, 1:-1]
    C = padded[1:-1, :-2]
    B = padded[1:-1, 2:]
    e0 = np.where((C == A) & (C != D) & (A != B), C, P)
    e1 = np.where((A == B) & (A != C) & (B != D), A, P)
    e2 = np.where((D == C) & (D != B) & (C != A), D, P)
    e3 = np.where((B == D) & (B != A) & (D != C), B, P)
    h, w = arr.shape
    out = np.empty((h * 2, w * 2), dtype=arr.dtype)
    out[0::2, 0::2] = e0
    out[0::2, 1::2] = e1
    out[1::2, 0::2] = e2
    out[1::2, 1::2] = e3
    return out


def classify_black(g: np.ndarray, key: str) -> tuple[np.ndarray, np.ndarray]:
    """
    Split black pixels (g == 3) into:
      solid_black: intentional solid black masses (hair, yo-yo, pupils, bulb cap)
      bg_ink: pure-black lines protruding into BG with no coloured fill underneath (antennae, balloon knot)
    Everything else in (g == 3) is thin outline/crease ink.
    """
    h, w = g.shape
    black = g == 3
    struct4 = np.array([[0, 1, 0], [1, 1, 1], [0, 1, 0]], dtype=bool)
    struct8 = np.ones((3, 3), dtype=bool)
    color_fill = (g == 1) | (g == 2)
    bg_dil = binary_dilation(g == 0, structure=struct8, border_value=1)
    color_near4 = binary_dilation(color_fill, structure=struct4)

    solid = np.zeros_like(black)
    bg_ink = black & (~color_near4)

    if key in {"scrubbly", "hooter", "poglet"}:
        # Pupils surrounded by yellow eyes
        yel_near = binary_dilation(g == 2, structure=struct4)
        solid = black & yel_near & (~bg_dil)
        if key == "hooter":
            # Two top antennae protrude into BG (top 4 rows above head)
            bg_ink = black & (~color_near4)
        return solid, bg_ink

    if key.startswith("yoyo"):
        return black & (~bg_dil), np.zeros_like(black)

    if key == "frakBubble":
        return np.zeros_like(black), np.zeros_like(black)

    if key.startswith("trogg"):
        # Only preserve genuine solid black features:
        # 1) Hair cap (top ~13 rows, connected black pixels near top of sprite)
        # 2) Eye pupil inside yellow eye (upper half, surrounded by non-BG)
        # 3) Yo-yo held in fist on idle/walk frames (not throw/climb frames)
        from scipy.ndimage import label as cc_label
        comp, n_comp = cc_label(black)
        core = binary_erosion(black, structure=struct4, border_value=0)
        solid = np.zeros_like(black)
        hair_zone = np.arange(h)[:, None] <= 12
        for cid in range(1, n_comp + 1):
            cmask = comp == cid
            # Keep core interior of components in hair zone (top of head)
            if np.any(cmask & hair_zone & core):
                # Limit to upper hair region (rows <= 14) so outline pixels further down legs/arms stay thin ink
                solid |= cmask & core & (np.arange(h)[:, None] <= 14)
        # Yo-yo held in hand (only on walk frames, in lower torso y = 16..27)
        if "Walk" in key:
            hand_zone = (np.arange(h)[:, None] >= 16) & (np.arange(h)[:, None] <= 27)
            solid |= (binary_dilation(core & hand_zone, structure=struct4) & black & hand_zone)
        yel_near = binary_dilation(g == 2, structure=struct4)
        pupil = black & yel_near & (~bg_dil) & (np.arange(h)[:, None] < h // 2)
        solid = (binary_dilation(solid, structure=struct4) & black & (np.arange(h)[:, None] <= 27)) if "Climb" in key else (solid | pupil)
        if "Climb" in key:
            # Trogg Climb: only solid black hair dome in rows <= 13
            solid = binary_dilation(core & (np.arange(h)[:, None] <= 12), structure=struct4) & black & (np.arange(h)[:, None] <= 13)
        bg_ink = black & (~color_near4) & (~solid)
        return solid, bg_ink

    # Tiles, logs, etc.
    return np.zeros_like(black), bg_ink


def smooth_fill_sdf(mask_8x: np.ndarray, sigma: float) -> np.ndarray:
    d_in = distance_transform_edt(mask_8x)
    d_out = distance_transform_edt(~mask_8x)
    return gaussian_filter(d_in - d_out, sigma=sigma)


def render_organic_hires(grid: np.ndarray, key: str, scale: int = SCALE) -> Image.Image:
    """Algorithmic Scale2x + smoothed-SDF + thin-ink reconstruction for character & log sprites."""
    h, w = grid.shape
    pad = 2
    g = np.pad(grid, pad, mode="constant", constant_values=0)
    solid_black, bg_ink = classify_black(g, key)

    lbl = g.copy()
    is_thin_ink = (g == 3) & (~solid_black) & (~bg_ink)
    lbl[is_thin_ink | bg_ink] = 4

    # Interior holes (enclosed pockets of BG completely surrounded by non-BG pixels) must never be eaten!
    ext_bg = ~(binary_fill_holes(g != 0))
    interior_bg_hole = (g == 0) & (~ext_bg)

    bg_seed = lbl == 0
    mag_seed = lbl == 1
    yel_seed = lbl == 2
    blk_seed = lbl == 3

    d_bg = distance_transform_edt(~bg_seed)
    # Bias ONLY external BG outward slightly (+0.42) so silhouette lands cleanly along ink centerline,
    # NEVER eat interior enclosed BG holes!
    d_bg_biased = np.where(interior_bg_hole, d_bg * 0.85, d_bg + 0.42)
    d_mag = distance_transform_edt(~mag_seed) if np.any(mag_seed) else np.full_like(d_bg, 1e6)
    d_yel = distance_transform_edt(~yel_seed) if np.any(yel_seed) else np.full_like(d_bg, 1e6)
    d_blk = distance_transform_edt(~blk_seed) if np.any(blk_seed) else np.full_like(d_bg, 1e6)

    stack = np.stack([d_bg_biased, d_mag, d_yel, d_blk], axis=0)
    fill_1x = np.argmin(stack, axis=0).astype(np.int32)

    # Interior same-colour creases + BG-protruding ink (e.g. Hooter's antennae)
    pad_fill = np.pad(fill_1x, 1, mode="constant", constant_values=0)
    same_lr = (pad_fill[1:-1, :-2] == pad_fill[1:-1, 2:]) & (pad_fill[1:-1, :-2] == fill_1x) & (fill_1x != 0)
    same_ud = (pad_fill[:-2, 1:-1] == pad_fill[2:, 1:-1]) & (pad_fill[:-2, 1:-1] == fill_1x) & (fill_1x != 0)
    same_d1 = (pad_fill[:-2, :-2] == pad_fill[2:, 2:]) & (pad_fill[:-2, :-2] == fill_1x) & (fill_1x != 0)
    same_d2 = (pad_fill[:-2, 2:] == pad_fill[2:, :-2]) & (pad_fill[:-2, 2:] == fill_1x) & (fill_1x != 0)
    interior_crease_1x = is_thin_ink & (same_lr | same_ud | same_d1 | same_d2)
    if key == "frakBubble":
        interior_crease_1x = np.zeros_like(interior_crease_1x)

    # 3 passes of Scale2x -> 8x with crisp diagonals
    f8 = scale2x_labels(scale2x_labels(scale2x_labels(fill_1x)))
    H8, W8 = f8.shape

    sigma = 1.45 if key in {"hooter", "scrubbly", "poglet", "frakBubble"} else 1.55
    ink_half_w = 1.45  # ~2.9 px crisp thin black ink at 8x (stays visible when downsampled 4x!)

    sdfs = []
    for cid in range(4):
        m = f8 == cid
        sdfs.append(smooth_fill_sdf(m, sigma=sigma) if np.any(m) else np.full((H8, W8), -100.0))
    sdfs_arr = np.stack(sdfs, axis=0)

    sorted_idx = np.argsort(sdfs_arr, axis=0)
    top1 = sorted_idx[-1]
    top2 = sorted_idx[-2]
    yy, xx = np.ogrid[:H8, :W8]
    v1 = sdfs_arr[top1, yy, xx]
    v2 = sdfs_arr[top2, yy, xx]
    dist_to_edge = 0.5 * (v1 - v2)

    inward_dist = np.maximum(0.0, -sdfs_arr[0])
    fg_mask = top1 != 0
    if np.any(fg_mask):
        ys, xs = np.where(fg_mask)
        cy, cx = 0.5 * (ys.min() + ys.max()), 0.5 * (xs.min() + xs.max())
        ry, rx = max(1.0, 0.5 * (ys.max() - ys.min())), max(1.0, 0.5 * (xs.max() - xs.min()))
        ny = (np.arange(H8)[:, None] - cy) / ry
        nx = (np.arange(W8)[None, :] - cx) / rx
        light_dot = -(nx * 0.6 + ny * 0.8)
    else:
        light_dot = np.zeros((H8, W8))

    rgb = np.zeros((H8, W8, 3), dtype=np.float32)
    alpha = np.clip(0.5 + (-sdfs_arr[0]) * 1.1, 0.0, 1.0)

    hi_band = np.clip((light_dot + (1.0 - np.clip(inward_dist / 10.0, 0.0, 1.0)) * 0.45 - 0.52) * 3.0, 0.0, 1.0)
    sh_band = np.clip((-light_dot - 0.42) * 3.0, 0.0, 1.0)

    m_col = np.broadcast_to(COL_MAG_BASE, (H8, W8, 3)).copy()
    m_col = m_col * (1 - hi_band[..., None]) + COL_MAG_HIGH * hi_band[..., None]
    m_col = m_col * (1 - sh_band[..., None] * 0.65) + COL_MAG_SHAD * (sh_band[..., None] * 0.65)

    y_col = np.broadcast_to(COL_YEL_BASE, (H8, W8, 3)).copy()
    y_col = y_col * (1 - hi_band[..., None]) + COL_YEL_HIGH * hi_band[..., None]
    y_col = y_col * (1 - sh_band[..., None] * 0.65) + COL_YEL_SHAD * (sh_band[..., None] * 0.65)

    b_col = np.broadcast_to(COL_BLK_BASE, (H8, W8, 3)).copy()
    b_col = b_col * (1 - hi_band[..., None] * 0.55) + COL_BLK_HIGH * (hi_band[..., None] * 0.55)

    rgb[top1 == 1] = m_col[top1 == 1]
    rgb[top1 == 2] = y_col[top1 == 2]
    rgb[top1 == 3] = b_col[top1 == 3]
    bg_win = (top1 == 0)
    rgb[bg_win & (top2 == 1)] = m_col[bg_win & (top2 == 1)]
    rgb[bg_win & (top2 == 2)] = y_col[bg_win & (top2 == 2)]
    rgb[bg_win & (top2 == 3)] = b_col[bg_win & (top2 == 3)]

    ink_cov = np.clip(1.0 - (dist_to_edge - (ink_half_w - 0.5)) / 1.05, 0.0, 1.0)
    ink_cov = np.minimum(ink_cov, np.clip(0.5 + (ink_half_w - sdfs_arr[0]), 0.0, 1.0))

    # Skeletonize internal creases separately from free-standing BG strokes (like Hooter's antennae)
    if np.any(interior_crease_1x):
        c8 = scale2x_labels(scale2x_labels(scale2x_labels(interior_crease_1x.astype(np.int32)))) > 0
        c8_smooth = gaussian_filter(c8.astype(np.float32), sigma=1.35) > 0.38
        skel = skeletonize(c8_smooth)
        if np.any(skel):
            d_skel = distance_transform_edt(~skel)
            crease_cov = np.clip(1.0 - (d_skel - (ink_half_w * 0.80 - 0.5)) / 0.95, 0.0, 1.0)
            # Clip internal creases cleanly INSIDE fill interior so they never poke outside fur spikes!
            crease_cov *= np.clip((-sdfs_arr[0] - 2.2) * 0.75, 0.0, 1.0)
            ink_cov = np.maximum(ink_cov, crease_cov)
    if np.any(bg_ink):
        b8 = scale2x_labels(scale2x_labels(scale2x_labels(bg_ink.astype(np.int32)))) > 0
        b8_smooth = gaussian_filter(b8.astype(np.float32), sigma=1.35) > 0.36
        skel_b = skeletonize(b8_smooth)
        if np.any(skel_b):
            d_b = distance_transform_edt(~skel_b)
            bg_cov = np.clip(1.0 - (d_b - (ink_half_w * 0.85 - 0.5)) / 0.95, 0.0, 1.0)
            ink_cov = np.maximum(ink_cov, bg_cov)
            alpha = np.maximum(alpha, bg_cov)

    final_alpha = np.maximum(alpha, ink_cov * np.clip(0.5 + (ink_half_w - sdfs_arr[0] + 0.3), 0.0, 1.0))
    rgb = rgb * (1.0 - ink_cov[..., None]) + COL_INK * ink_cov[..., None]

    crop = (pad - 1) * scale
    rgb_c = rgb[crop : H8 - crop, crop : W8 - crop]
    a_c = final_alpha[crop : H8 - crop, crop : W8 - crop]

    rgba = np.zeros((rgb_c.shape[0], rgb_c.shape[1], 4), dtype=np.uint8)
    rgba[..., :3] = np.clip(np.rint(rgb_c), 0, 255).astype(np.uint8)
    rgba[..., 3] = np.clip(np.rint(a_c * 255.0), 0, 255).astype(np.uint8)
    img = Image.fromarray(rgba, mode="RGBA")

    if key == "frakBubble":
        img = draw_crisp_frak_letters(img, scale=scale)
    elif key == "hooter":
        img = polish_hooter_face(img, scale=scale)
    return img


def polish_hooter_face(img: Image.Image, scale: int) -> Image.Image:
    """Ensure Hooter's iconic big yellow spectacles, pupils, brows & top antennae stay razor-sharp."""
    # Draw cleanly on 2x supersampled overlay then composite back onto img
    ss = 2
    ov = Image.new("RGBA", (img.width * ss, img.height * ss), (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)

    def P(x: float, y: float) -> tuple[float, float]:
        return ((x + 1.0) * scale * ss, (y + 1.0) * scale * ss)

    w_ink = max(2, int(round(0.32 * scale * ss)))
    # Top antennae arcing outward from rows 0..3
    d.arc([P(1.5, 0.2), P(7.2, 6.2)], start=195, end=295, fill=RGBA_INK, width=w_ink)
    d.ellipse([P(1.8, 0.4), P(3.0, 1.6)], fill=RGBA_INK)
    d.arc([P(12.8, 0.2), P(18.5, 6.2)], start=245, end=345, fill=RGBA_INK, width=w_ink)
    d.ellipse([P(17.0, 0.4), P(18.2, 1.6)], fill=RGBA_INK)

    # Big round yellow goggle eyes (left cols 4.2..9.4, right cols 10.6..15.8, rows 2.0..6.8)
    for x0, x1, px0 in [(4.3, 9.5, 6.3), (10.5, 15.7, 12.5)]:
        d.ellipse([P(x0, 1.9), P(x1, 6.6)], fill=RGBA_YEL, outline=RGBA_INK, width=w_ink)
        d.arc([P(x0 + 0.5, 2.3), P(x1 - 0.5, 6.0)], start=200, end=320, fill=RGBA_YEL_HI, width=max(2, int(0.45 * scale * ss)))
        d.ellipse([P(px0, 3.6), P(px0 + 1.4, 5.1)], fill=RGBA_INK)

    ov_down = ov.resize(img.size, Image.Resampling.LANCZOS)
    return Image.alpha_composite(img, ov_down)


def draw_crisp_frak_letters(img: Image.Image, scale: int) -> Image.Image:
    draw = ImageDraw.Draw(img)
    ink = RGBA_INK

    def sline(p0, p1, lw=1.22):
        pts = [(p0[0] * scale, p0[1] * scale), (p1[0] * scale, p1[1] * scale)]
        draw.line(pts, fill=ink, width=max(2, int(round(lw * scale))))

    sline((8.8, 5.8), (8.8, 13.8))
    sline((8.8, 5.8), (13.4, 5.8))
    sline((8.8, 9.5), (12.4, 9.5))

    sline((16.5, 5.8), (16.5, 13.8))
    sline((16.5, 5.8), (20.6, 5.8))
    sline((20.6, 5.8), (21.3, 7.6))
    sline((21.3, 7.6), (20.4, 9.5))
    sline((16.5, 9.5), (20.4, 9.5))
    sline((19.0, 9.5), (21.6, 13.8))

    sline((24.8, 13.8), (27.8, 5.8))
    sline((27.8, 5.8), (30.8, 13.8))
    sline((26.0, 10.7), (29.6, 10.7))

    sline((34.2, 5.8), (34.2, 13.8))
    sline((39.5, 5.8), (34.8, 10.0))
    sline((35.5, 9.3), (39.8, 13.8))

    sline((43.4, 5.8), (43.4, 10.6))
    r = 0.72 * scale
    cx, cy = 43.4 * scale, 13.1 * scale
    draw.ellipse([cx - r, cy - r, cx + r, cy + r], fill=ink)
    return img


# ---------------------------------------------------------------------------
# Crisp Thin-Ink Vector Vectorization for Pickups, Hazards & Tiles
# Aligned pixel-for-pixel to the 1x BBC sprite grids + 1-BBC-px (8 HD px) padding!
# ---------------------------------------------------------------------------

def aa_vector_canvas(grid_hw: tuple[int, int], draw_fn) -> Image.Image:
    """Draw vector art at 2x supersampled resolution (16x) and LANCZOS down to 8x for silk-smooth thin ink."""
    h, w = grid_hw
    ss = SCALE * 2  # 16 px per BBC pixel
    img = Image.new("RGBA", ((w + 2) * ss, (h + 2) * ss), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)

    def P(x: float, y: float) -> tuple[float, float]:
        return ((x + 1.0) * ss, (y + 1.0) * ss)

    draw_fn(draw, P, ss)
    return img.resize(((w + 2) * SCALE, (h + 2) * SCALE), Image.Resampling.LANCZOS)


def draw_vector_sprite(key: str, grid_hw: tuple[int, int]) -> Image.Image | None:
    ink_w_ratio = 0.34  # ~2.7 px at 8x -> razor-crisp thin ink, survives 4x reduction cleanly!

    if key == "lightBulb":  # 12x15
        def fn(d: ImageDraw.ImageDraw, P, ss: int):
            w = max(2, int(round(ink_w_ratio * ss)))
            # Screw cap at top (rows 0..3.5, cols 4.2..7.8)
            d.rounded_rectangle([P(4.2, 0.2), P(7.8, 3.6)], radius=int(0.8 * ss), fill=RGBA_BLK, outline=RGBA_INK, width=w)
            d.line([P(4.6, 1.5), P(7.4, 1.5)], fill=(58, 60, 78, 255), width=max(2, ss // 4))
            # Pear bulb glass (neck cols 4..8 widening to belly cols 1.6..10.4, rows 3.2..14.4)
            poly = [P(4.4, 3.4), P(7.6, 3.4), P(8.0, 5.2), P(10.3, 8.2), P(10.5, 11.0),
                    P(8.8, 13.8), P(6.0, 14.5), P(3.2, 13.8), P(1.5, 11.0), P(1.7, 8.2), P(4.0, 5.2)]
            d.polygon(poly, fill=RGBA_YEL)
            # Subtle warm highlight crescent on left + cel shade bottom-right
            d.arc([P(2.5, 6.2), P(8.6, 13.4)], start=115, end=225, fill=RGBA_YEL_HI, width=max(2, int(0.85 * ss)))
            d.arc([P(2.4, 6.0), P(9.8, 13.8)], start=355, end=95, fill=RGBA_YEL_SH, width=max(2, int(0.75 * ss)))
            # Crisp thin ink contour
            d.line(poly + [poly[0]], fill=RGBA_INK, width=w, joint="curve")
        return aa_vector_canvas(grid_hw, fn)

    if key == "gem":  # 12x9 inverted-cone diamond
        def fn(d: ImageDraw.ImageDraw, P, ss: int):
            w = max(2, int(round(ink_w_ratio * ss)))
            outer = [P(2.2, 0.6), P(9.8, 0.6), P(11.3, 3.3), P(6.0, 8.4), P(0.7, 3.3)]
            d.polygon(outer, fill=RGBA_YEL)
            # Crown highlight facet & pavilion cel shade
            d.polygon([P(2.2, 0.6), P(9.8, 0.6), P(8.2, 3.2), P(3.8, 3.2)], fill=RGBA_YEL_HI)
            d.polygon([P(6.0, 8.4), P(8.2, 3.2), P(11.3, 3.3)], fill=RGBA_YEL_SH)
            # Crisp facet ink lines
            d.line(outer + [outer[0]], fill=RGBA_INK, width=w, joint="curve")
            d.line([P(0.7, 3.3), P(11.3, 3.3)], fill=RGBA_INK, width=max(2, int(0.28 * ss)))
            d.line([P(3.8, 3.3), P(6.0, 8.4)], fill=RGBA_INK, width=max(2, int(0.24 * ss)))
            d.line([P(8.2, 3.3), P(6.0, 8.4)], fill=RGBA_INK, width=max(2, int(0.24 * ss)))
        return aa_vector_canvas(grid_hw, fn)

    if key == "key":  # 24x10
        def fn(d: ImageDraw.ImageDraw, P, ss: int):
            w = max(2, int(round(ink_w_ratio * ss)))
            # Bow on right (cols 14.5..23.3, rows 0.7..9.3), shaft on left (cols 0.8..15.2, rows 3.8..6.2), teeth on bottom-left (cols 1.2..6.8, rows 5.8..9.1)
            d.polygon([P(1.1, 3.7), P(15.5, 3.7), P(15.5, 6.2), P(6.8, 6.2), P(6.8, 9.1), P(4.9, 9.1),
                       P(4.9, 7.1), P(3.5, 7.1), P(3.5, 9.1), P(1.2, 9.1), P(1.2, 6.2), P(1.1, 6.2)], fill=RGBA_YEL)
            d.ellipse([P(14.3, 0.6), P(23.3, 9.4)], fill=RGBA_YEL, outline=RGBA_INK, width=w)
            # Key bow inner sky hole!
            d.ellipse([P(17.1, 3.4), P(20.5, 6.6)], fill=(0, 0, 0, 0), outline=RGBA_INK, width=w)
            # Top shaft highlight + outline
            d.line([P(1.5, 4.4), P(15.0, 4.4)], fill=RGBA_YEL_HI, width=max(2, int(0.55 * ss)))
            shaft_pts = [P(14.8, 3.7), P(1.1, 3.7), P(1.1, 9.1), P(3.5, 9.1), P(3.5, 7.1), P(4.9, 7.1),
                         P(4.9, 9.1), P(6.8, 9.1), P(6.8, 6.2), P(14.8, 6.2)]
            d.line(shaft_pts, fill=RGBA_INK, width=w, joint="curve")
        return aa_vector_canvas(grid_hw, fn)

    if key == "balloon":  # 12x10
        def fn(d: ImageDraw.ImageDraw, P, ss: int):
            w = max(2, int(round(ink_w_ratio * ss)))
            # Balloon body (cols 0.5..11.5, rows 0.5..8.5)
            d.ellipse([P(0.5, 0.5), P(11.5, 8.4)], fill=RGBA_MAG, outline=RGBA_INK, width=w)
            # Bottom tied knot + tiny string stub (cols 5..7, rows 8.1..9.7)
            d.polygon([P(5.2, 8.2), P(6.8, 8.2), P(7.2, 9.5), P(4.8, 9.5)], fill=RGBA_MAG)
            d.line([P(5.2, 8.3), P(4.8, 9.5), P(7.2, 9.5), P(6.8, 8.3)], fill=RGBA_INK, width=w, joint="curve")
            # Yellow glint at top-right matching original $27 yellow highlight pixels!
            d.arc([P(2.2, 1.5), P(9.8, 7.2)], start=295, end=348, fill=RGBA_YEL, width=max(2, int(0.95 * ss)))
            d.ellipse([P(7.5, 2.3), P(9.2, 3.6)], fill=RGBA_YEL)
        return aa_vector_canvas(grid_hw, fn)

    if key in {"dagger0", "dagger1"}:  # 12x11 diagonal flying dagger
        def fn(d: ImageDraw.ImageDraw, P, ss: int):
            w = max(2, int(round(ink_w_ratio * ss)))
            flip = (key == "dagger1")
            def Q(x, y):
                return P(x, 11.0 - y if flip else y)
            # Blade from bottom-left (0.7, 10.2) to hilt (8.4, 2.6)
            blade = [Q(0.7, 10.2), Q(4.8, 4.1), Q(7.2, 6.4)]
            d.polygon(blade, fill=RGBA_YEL)
            d.line([Q(0.7, 10.2), Q(5.8, 5.2)], fill=RGBA_YEL_HI, width=max(2, int(0.5 * ss)))
            d.line(blade + [blade[0]], fill=RGBA_INK, width=w, joint="curve")
            # Crossguard + pommel hilt at top-right (matching $25 pixels)
            d.line([Q(4.4, 2.4), Q(8.9, 6.9)], fill=RGBA_BLK, width=max(2, int(1.05 * ss)))
            d.line([Q(6.1, 4.8), Q(9.9, 1.0)], fill=RGBA_BLK, width=max(2, int(1.1 * ss)))
            p_a = Q(8.8, 0.5)
            p_b = Q(10.6, 2.3)
            d.ellipse([min(p_a[0], p_b[0]), min(p_a[1], p_b[1]), max(p_a[0], p_b[0]), max(p_a[1], p_b[1])], fill=RGBA_BLK)
        return aa_vector_canvas(grid_hw, fn)

    if key == "tileGirder":  # 12x14 hourglass cornice
        def fn(d: ImageDraw.ImageDraw, P, ss: int):
            w = max(2, int(round(0.32 * ss)))
            # Exact double-triangle hourglass matching $15 (outer cyan sky in left & right bays!)
            top_tri = [P(0.6, 0.6), P(11.4, 0.6), P(11.4, 2.4), P(6.0, 7.2), P(0.6, 2.4)]
            bot_tri = [P(6.0, 6.8), P(11.4, 11.6), P(11.4, 13.4), P(0.6, 13.4), P(0.6, 11.6)]
            d.polygon(top_tri, fill=RGBA_YEL)
            d.polygon(bot_tri, fill=RGBA_YEL)
            # Open cyan diagonal cutout inside top & bottom triangles matching $15 inner triangles
            d.polygon([P(3.1, 2.1), P(8.9, 2.1), P(6.0, 5.1)], fill=(0, 0, 0, 0), outline=RGBA_INK, width=w)
            d.polygon([P(6.0, 8.9), P(8.9, 11.9), P(3.1, 11.9)], fill=(0, 0, 0, 0), outline=RGBA_INK, width=w)
            # Thin black crisp outline around hourglass beams
            d.line(top_tri + [top_tri[0]], fill=RGBA_INK, width=w, joint="curve")
            d.line(bot_tri + [bot_tri[0]], fill=RGBA_INK, width=w, joint="curve")
        return aa_vector_canvas(grid_hw, fn)

    if key == "ladderWood":  # 12x14 ladder tile
        def fn(d: ImageDraw.ImageDraw, P, ss: int):
            w = max(2, int(round(0.30 * ss)))
            # Vertical central poles (cols 4.0..5.2 and 6.8..8.0) + 2 cross rungs (rows 3.0..4.8 and 9.5..11.3)
            # Matching $24 exactly (transparent sky gaps between double vertical rails!)
            d.rectangle([P(3.6, 0.0), P(5.2, 14.0)], fill=RGBA_YEL)
            d.rectangle([P(6.8, 0.0), P(8.4, 14.0)], fill=RGBA_YEL)
            d.rectangle([P(0.6, 2.8), P(11.4, 4.7)], fill=RGBA_YEL, outline=RGBA_INK, width=w)
            d.rectangle([P(0.6, 9.3), P(11.4, 11.2)], fill=RGBA_YEL, outline=RGBA_INK, width=w)
            # Vertical rail strokes & transparent sky center channel
            for rx0, rx1 in [(3.6, 5.2), (6.8, 8.4)]:
                d.line([P(rx0, 0.0), P(rx0, 14.0)], fill=RGBA_INK, width=w)
                d.line([P(rx1, 0.0), P(rx1, 14.0)], fill=RGBA_INK, width=w)
            # Re-draw yellow rung interiors cleanly over rail seams
            d.rectangle([P(1.0, 3.2), P(11.0, 4.3)], fill=RGBA_YEL)
            d.rectangle([P(1.0, 9.7), P(11.0, 10.8)], fill=RGBA_YEL)
        return aa_vector_canvas(grid_hw, fn)

    if key == "ladderRope":  # 8x26 braided rope ($00)
        def fn(d: ImageDraw.ImageDraw, P, ss: int):
            w = max(2, int(round(0.30 * ss)))
            pts_c = [(4.0 + 1.05 * np.sin(y / 26.0 * 4.0 * np.pi), y) for y in np.linspace(0, 26, 28)]
            left_e = [P(x - 1.35, y) for x, y in pts_c]
            right_e = [P(x + 1.35, y) for x, y in reversed(pts_c)]
            d.polygon(left_e + right_e, fill=RGBA_YEL)
            hi_e = [P(x - 0.35, y) for x, y in pts_c]
            d.line(hi_e, fill=RGBA_YEL_HI, width=max(2, int(0.65 * ss)))
            d.line(left_e, fill=RGBA_INK, width=w, joint="curve")
            d.line(list(reversed(right_e)), fill=RGBA_INK, width=w, joint="curve")
            # Braid twist cross-marks along rope
            for k in range(3, 25, 4):
                cx = 4.0 + 1.05 * np.sin(k / 26.0 * 4.0 * np.pi)
                d.line([P(cx - 1.2, k - 0.6), P(cx + 1.2, k + 0.8)], fill=RGBA_INK, width=max(2, int(0.24 * ss)))
        return aa_vector_canvas(grid_hw, fn)

    if key == "tileStone":  # 16x14 floating turf pod ($11)
        def fn(d: ImageDraw.ImageDraw, P, ss: int):
            w = max(2, int(round(0.32 * ss)))
            # Notched double-tapered golden woven rock basket below matching original $11 underside!
            basket = [
                P(1.1, 4.3), P(14.9, 4.3), P(14.0, 8.8), P(12.4, 13.3),
                P(9.3, 13.3), P(8.0, 10.7), P(6.7, 13.3), P(3.6, 13.3), P(2.0, 8.8),
            ]
            d.polygon(basket, fill=RGBA_YEL)
            # Bottom-right cel shade on basket
            d.polygon([P(9.5, 4.3), P(14.9, 4.3), P(14.0, 8.8), P(12.4, 13.3), P(9.3, 13.3), P(8.0, 10.7)], fill=RGBA_YEL_SH)
            # Crisp diamond crosshatch weave inside basket
            for off in range(-4, 16, 3):
                d.line([P(max(1.5, min(14.5, off + 2.5)), 4.4), P(max(2.6, min(13.4, off - 2.5)), 12.6)],
                       fill=RGBA_INK, width=max(2, int(0.28 * ss)))
                d.line([P(max(1.5, min(14.5, off - 1.5)), 4.4), P(max(2.6, min(13.4, off + 3.5)), 12.6)],
                       fill=RGBA_INK, width=max(2, int(0.28 * ss)))
            d.line(basket + [basket[0]], fill=RGBA_INK, width=w, joint="curve")

            # Overhanging wavy Magenta turf cap across top (rows 0.5..5.0)
            turf = [
                P(0.4, 2.1), P(1.6, 0.7), P(3.8, 1.3), P(6.0, 0.6), P(8.2, 1.3),
                P(10.6, 0.6), P(12.8, 1.2), P(14.8, 0.7), P(15.6, 2.1),
                P(15.3, 4.5), P(12.6, 5.4), P(9.8, 4.3), P(7.9, 5.4), P(5.8, 4.3), P(3.2, 5.2), P(0.8, 4.6),
            ]
            d.polygon(turf, fill=RGBA_MAG)
            d.line([P(1.4, 1.8), P(14.2, 1.7)], fill=RGBA_MAG_HI, width=max(2, int(0.55 * ss)))
            d.line(turf + [turf[0]], fill=RGBA_INK, width=w, joint="curve")
        return aa_vector_canvas(grid_hw, fn)

    if key in {"ladderChainMid", "ladderChainTop", "ladderChainBot"}:
        # 8x14 or 8x6 chains with chunky inked magenta & yellow interlocking oval links
        def fn(d: ImageDraw.ImageDraw, P, ss: int):
            w = max(2, int(round(0.30 * ss)))
            if key == "ladderChainBot":  # 8x6 bottom U-cap ($1F)
                u_pts = [P(1.4, 0.3), P(6.6, 0.3), P(6.6, 3.6), P(5.3, 5.4), P(2.7, 5.4), P(1.4, 3.6)]
                d.polygon(u_pts, fill=RGBA_YEL)
                d.polygon([P(3.0, 0.3), P(5.0, 0.3), P(4.7, 3.6), P(3.3, 3.6)], fill=(0, 0, 0, 0), outline=RGBA_INK, width=w)
                d.line(u_pts + [u_pts[0]], fill=RGBA_INK, width=w, joint="curve")
                return
            if key == "ladderChainTop":  # 8x14 top bracket ($21) + link
                d.rounded_rectangle([P(1.0, 0.5), P(7.0, 3.0)], radius=int(0.5 * ss), fill=RGBA_YEL, outline=RGBA_INK, width=w)
                d.rounded_rectangle([P(1.6, 3.0), P(6.4, 13.8)], radius=int(2.1 * ss), fill=(0, 0, 0, 0), outline=RGBA_INK, width=max(2, int(1.8 * ss)))
                d.rounded_rectangle([P(1.9, 3.3), P(6.1, 13.5)], radius=int(1.8 * ss), fill=(0, 0, 0, 0), outline=RGBA_MAG, width=max(2, int(1.15 * ss)))
                return
            # Middle interlocking yellow + magenta vertical chain ($20, 8x14)
            d.rounded_rectangle([P(1.3, 0.2), P(6.7, 8.0)], radius=int(2.1 * ss), fill=(0, 0, 0, 0), outline=RGBA_INK, width=max(2, int(1.9 * ss)))
            d.rounded_rectangle([P(1.6, 0.5), P(6.4, 7.7)], radius=int(1.8 * ss), fill=(0, 0, 0, 0), outline=RGBA_MAG, width=max(2, int(1.25 * ss)))
            d.rounded_rectangle([P(1.3, 6.0), P(6.7, 13.8)], radius=int(2.1 * ss), fill=(0, 0, 0, 0), outline=RGBA_INK, width=max(2, int(1.9 * ss)))
            d.rounded_rectangle([P(1.6, 6.3), P(6.4, 13.5)], radius=int(1.8 * ss), fill=(0, 0, 0, 0), outline=RGBA_YEL, width=max(2, int(1.25 * ss)))
            # Thin black crisp inner hole edge so cyan gap reads sharply
            d.rounded_rectangle([P(2.4, 1.4), P(5.6, 6.7)], radius=int(1.0 * ss), fill=(0, 0, 0, 0), outline=RGBA_INK, width=w)
            d.rounded_rectangle([P(2.4, 7.3), P(5.6, 12.6)], radius=int(1.0 * ss), fill=(0, 0, 0, 0), outline=RGBA_INK, width=w)
        return aa_vector_canvas(grid_hw, fn)

    return None


def roundtrip_quantize_4x(hi_img: Image.Image) -> Image.Image:
    """
    Simulate reducing resolution by 4x and quantizing to 4 BBC colours.
    """
    w4 = max(1, hi_img.width // 4)
    h4 = max(1, hi_img.height // 4)
    small = hi_img.resize((w4, h4), Image.Resampling.BOX)
    arr = np.array(small)
    q = np.zeros_like(arr)
    pal = np.array([[255, 0, 255], [255, 255, 0], [0, 0, 0]], dtype=np.float32)
    fg = arr[..., 3] >= 96
    pts = arr[fg, :3].astype(np.float32)
    if len(pts) > 0:
        d = ((pts[:, None, :] - pal[None, :, :]) ** 2).sum(axis=-1)
        idx = np.argmin(d, axis=-1)
        q[fg, :3] = pal[idx].astype(np.uint8)
        q[fg, 3] = 255
    return Image.fromarray(q, mode="RGBA")


def build_sprite_specs(ext: SpriteExtractor) -> dict[str, tuple[np.ndarray, int | None]]:
    specs: dict[str, tuple[np.ndarray, int | None]] = {}

    def add_id(key: str, sid: int):
        specs[key] = (sprite_to_label_grid(ext, sid), sid)

    for i, sid in enumerate([0x34, 0x35, 0x36, 0x37]):
        add_id(f"troggWalkR{i}", sid)
    for i, sid in enumerate([0x38, 0x39, 0x3A, 0x3B]):
        add_id(f"troggWalkL{i}", sid)
    add_id("troggThrowR", 0x3C)
    add_id("troggThrowL", 0x3D)
    add_id("troggClimb0", 0x13)
    add_id("troggClimb1", 0x14)

    add_id("yoyo0", 0x0D)
    add_id("yoyo1", 0x0E)

    add_id("scrubbly", 0x12)
    add_id("hooter", 0x1D)
    add_id("poglet", 0x1E)

    add_id("key", 0x17)
    add_id("gem", 0x16)
    add_id("lightBulb", 0x23)
    add_id("balloon", 0x27)
    add_id("dagger0", 0x25)
    add_id("dagger1", 0x26)
    add_id("frakBubble", 0x22)

    add_id("tileStone", 0x11)
    add_id("ladderWood", 0x24)
    specs["tileLogLeft"] = (np.hstack([sprite_to_label_grid(ext, 0x18), sprite_to_label_grid(ext, 0x1A)]), None)
    add_id("tileLogMid0", 0x1A)
    add_id("tileLogMid1", 0x1B)
    add_id("tileLogMid2", 0x1C)
    specs["tileLogRight"] = (np.hstack([sprite_to_label_grid(ext, 0x1A), sprite_to_label_grid(ext, 0x19)]), None)
    add_id("tileLog", 0x49)
    for sid in [0x44, 0x45, 0x46, 0x47, 0x48, 0x49]:
        add_id(f"log{sid:02X}", sid)
    add_id("ladderRope", 0x00)
    add_id("tileGirder", 0x15)
    add_id("ladderChainTop", 0x21)
    add_id("ladderChainMid", 0x20)
    add_id("ladderChainBot", 0x1F)
    return specs


def main() -> None:
    ram = bytearray(RAM_PATH.read_bytes())
    ext = SpriteExtractor(ram)
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    specs = build_sprite_specs(ext)
    hires_pngs: dict[str, bytes] = {}
    rendered_pairs: list[tuple[str, Image.Image, Image.Image, Image.Image]] = []
    trogg_3d = load_3d_trogg_sprites()
    world_3d = load_3d_world_sprites()

    for key, (grid, _) in specs.items():
        g_pad = np.pad(grid, 1, mode="constant", constant_values=0)
        orig_1x_arr = np.zeros((g_pad.shape[0], g_pad.shape[1], 4), dtype=np.uint8)
        for cid, rgba in BBC_RGBA.items():
            orig_1x_arr[g_pad == cid] = rgba
        orig_1x = Image.fromarray(orig_1x_arr, mode="RGBA")

        if key in trogg_3d:
            hi = trogg_3d[key]
        elif key in world_3d:
            hi = world_3d[key]
        elif key.startswith("trogg"):
            hi = render_trogg_sprite(key)
        else:
            hi = draw_vector_sprite(key, grid.shape)
            if hi is None:
                hi = render_organic_hires(grid, key, scale=SCALE)
        rt = roundtrip_quantize_4x(hi)

        hi.save(OUT_DIR / f"{key}.png")
        buf = io.BytesIO()
        hi.save(buf, format="PNG", optimize=True)
        hires_pngs[key] = buf.getvalue()
        rendered_pairs.append((key, orig_1x, hi, rt))

    # Emit extra HD-only 3D Trogg walk frames (4..7), idles, and HUD troggHead
    for key, hi in trogg_3d.items():
        if key in hires_pngs:
            continue
        hi.save(OUT_DIR / f"{key}.png")
        buf = io.BytesIO()
        hi.save(buf, format="PNG", optimize=True)
        hires_pngs[key] = buf.getvalue()

    showcase_keys = [
        "troggWalkR1", "troggWalkL0", "troggThrowR", "troggClimb0",
        "scrubbly", "hooter", "poglet", "frakBubble",
        "key", "gem", "lightBulb", "balloon", "dagger0", "yoyo0",
        "tileStone", "ladderWood", "tileLog", "ladderRope", "tileGirder", "ladderChainMid",
    ]
    by_key = {k: (o, h, r) for k, o, h, r in rendered_pairs}
    row_h = 156
    col_w = 190
    pad_l = 125
    rows_per_col_group = 10
    groups = 2
    sheet_w = (pad_l + col_w * 3 + 24) * groups
    sheet_h = 44 + rows_per_col_group * row_h
    sheet = Image.new("RGBA", (sheet_w, sheet_h), (24, 28, 36, 255))
    draw = ImageDraw.Draw(sheet)
    draw.text((14, 12), "FRAK! Original 1984 (8-Bit)   vs   New Hi-Res Thin-Ink HD   vs   4x Downsampled 4-Colour Check", fill=(255, 255, 0, 255))

    for g_idx in range(groups):
        gx = g_idx * (pad_l + col_w * 3 + 24)
        for ci, title in enumerate(["1984 8-Bit", "Hi-Res Thin Ink", "4x + 4-Col Check"]):
            draw.text((gx + pad_l + ci * col_w + 30, 30), title, fill=(180, 225, 255, 255))

    sky = (0, 255, 255, 255)
    for idx, key in enumerate(showcase_keys):
        g_idx = idx // rows_per_col_group
        r_idx = idx % rows_per_col_group
        gx = g_idx * (pad_l + col_w * 3 + 24)
        gy = 46 + r_idx * row_h
        draw.text((gx + 10, gy + row_h // 2 - 6), key, fill=(235, 240, 248, 255))
        o, h, rt = by_key[key]
        for ci, (im, is_nearest) in enumerate([(o, True), (h, False), (rt, True)]):
            bx = gx + pad_l + ci * col_w
            draw.rectangle([bx + 4, gy + 4, bx + col_w - 6, gy + row_h - 6], fill=sky, outline=(70, 82, 102, 255))
            max_w, max_h = col_w - 20, row_h - 20
            scale_f = min(max_w / im.width, max_h / im.height)
            tw = max(1, int(round(im.width * scale_f)))
            th = max(1, int(round(im.height * scale_f)))
            resamp = Image.Resampling.NEAREST if is_nearest else Image.Resampling.LANCZOS
            im_s = im.resize((tw, th), resamp)
            sheet.paste(im_s, (bx + (col_w - tw) // 2, gy + (row_h - th) // 2), im_s)

    comp_path = OUT_DIR / "comparison_sheet.png"
    sheet.save(comp_path)

    bank_b64 = base64.b64encode(BANK_PATH.read_bytes()).decode("ascii")
    lines = [
        "// Auto-generated by reference/generate_hires_sprites.py — do not edit manually.",
        "import Foundation",
        "",
        "enum SpriteBankData {",
        f'    static let originalSpriteBankBase64 = "{bank_b64}"',
        "",
        "    static let hiResSpritesPNG: [String: String] = [",
    ]
    for key in sorted(hires_pngs):
        if key.startswith("troggClimb"):
            continue  # the climb comes from trogg_climb_3d/pack_climb.py
        b64 = base64.b64encode(hires_pngs[key]).decode("ascii")
        lines.append(f'        "{key}": "{b64}",')
    lines.append("    ]")
    lines.append("}")
    SWIFT_OUT.write_text("\n".join(lines) + "\n")

    print(f"Generated {len(hires_pngs)} Hi-Res sprites in {OUT_DIR}")
    print(f"Saved comparison sheet: {comp_path}")


if __name__ == "__main__":
    main()
