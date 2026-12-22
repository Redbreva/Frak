#!/usr/bin/env python3
"""
Normalize the 6 image-generator 3D sprites and procedurally render matching
2x-supersampled 3D Pixar-studio-lit pickups, hazards, speech bubble, platforms,
and climbables (ZERO black ink outlines) into Frak/reference/sprites_hires/.
"""

from __future__ import annotations

import math
from pathlib import Path
import sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont
from scipy.ndimage import distance_transform_edt, gaussian_filter

ROOT = Path(__file__).resolve().parent.parent
SRC_DIR = ROOT / "reference" / "world_3d_source"
CUT_DIR = SRC_DIR / "cutouts"
OUT_DIR = ROOT / "reference" / "sprites_hires"

sys.path.insert(0, str(ROOT / "reference"))
from process_3d_trogg import clean_cutout, repair_cutout_holes, tight_bbox  # noqa: E402


# ---------------------------------------------------------------------------
# Shared 3D Pixar Studio PBR / Heightfield Shading Kernel
# ---------------------------------------------------------------------------

KEY_DIR = np.array([-0.48, -0.58, 0.66], dtype=np.float32)
KEY_DIR /= np.linalg.norm(KEY_DIR)
FILL_DIR = np.array([0.58, 0.34, 0.74], dtype=np.float32)
FILL_DIR /= np.linalg.norm(FILL_DIR)
VIEW_DIR = np.array([0.0, 0.0, 1.0], dtype=np.float32)
HALF_KEY = KEY_DIR + VIEW_DIR
HALF_KEY /= np.linalg.norm(HALF_KEY)

MAG_COLOR = np.array([232.0, 38.0, 168.0], dtype=np.float32)
GOLD_COLOR = np.array([248.0, 196.0, 26.0], dtype=np.float32)
DARK_METAL = np.array([48.0, 50.0, 58.0], dtype=np.float32)


def shade_heightfield(
    z: np.ndarray,
    albedo: np.ndarray,
    roughness: np.ndarray | float = 0.30,
    spec_strength: np.ndarray | float = 0.55,
    ao: np.ndarray | float = 1.0,
    rim_strength: np.ndarray | float = 0.35,
    emissive: np.ndarray | float = 0.0,
    normal_scale: float = 1.0,
) -> np.ndarray:
    """Shade 2D heightfield + albedo with 3-point warm Pixar studio lighting."""
    gy, gx = np.gradient(z)
    nx = -gx * normal_scale
    ny = -gy * normal_scale
    nz = np.ones_like(z)
    inv_len = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz + 1e-8)
    nx *= inv_len
    ny *= inv_len
    nz *= inv_len

    # Key diffuse (wrap lighting for warm Pixar subsurface softness)
    ndotl_k = nx * KEY_DIR[0] + ny * KEY_DIR[1] + nz * KEY_DIR[2]
    wrap_k = np.clip((ndotl_k + 0.32) / 1.32, 0.0, 1.0) ** 1.15

    # Cool sky / ground bounce fill
    ndotl_f = np.clip(nx * FILL_DIR[0] + ny * FILL_DIR[1] + nz * FILL_DIR[2], 0.0, 1.0)
    up_fill = np.clip(0.5 - 0.5 * ny, 0.0, 1.0)

    # Blinn-Phong specular from key light + broad studio softbox sheen
    ndoth = np.clip(nx * HALF_KEY[0] + ny * HALF_KEY[1] + nz * HALF_KEY[2], 0.0, 1.0)
    shininess = 18.0 + (1.0 - np.clip(roughness, 0.05, 0.95)) * 90.0
    spec_sharp = (ndoth ** shininess) * spec_strength
    spec_broad = (ndoth ** (shininess * 0.25)) * (spec_strength * 0.28)

    # Warm Fresnel rim highlight along rounded 3D silhouettes
    fresnel = (1.0 - np.clip(nz, 0.0, 1.0)) ** 2.4 * rim_strength

    # Compose lighting in linear-ish studio space
    key_col = np.array([1.08, 1.03, 0.96], dtype=np.float32)
    fill_col = np.array([0.46, 0.50, 0.62], dtype=np.float32)
    rim_col = np.array([1.05, 0.92, 0.85], dtype=np.float32)

    ao_arr = np.broadcast_to(np.asarray(ao, dtype=np.float32), z.shape)[..., None]

    light = (
        0.26 * ao_arr
        + wrap_k[..., None] * ao_arr * key_col[None, None, :] * 0.86
        + (0.35 * ndotl_f + 0.25 * up_fill)[..., None] * ao_arr * fill_col[None, None, :]
    )
    rgb = albedo * light
    rgb += (spec_sharp + spec_broad)[..., None] * 255.0 * key_col[None, None, :] * ao_arr
    rgb += fresnel[..., None] * (0.45 * albedo + 0.55 * 255.0) * rim_col[None, None, :]
    rgb += emissive
    return np.clip(rgb, 0.0, 255.0).astype(np.uint8)


def mask_to_aa_alpha(mask: np.ndarray, blur_px: float = 0.7) -> np.ndarray:
    """Convert hard SS boolean mask to clean anti-aliased alpha before downsampling."""
    m = gaussian_filter(mask.astype(np.float32), sigma=blur_px)
    return np.clip(m * 255.0, 0.0, 255.0).astype(np.uint8)


def downsample_ss(rgba: np.ndarray, target_size: tuple[int, int]) -> Image.Image:
    im = Image.fromarray(rgba, mode="RGBA")
    return im.resize(target_size, Image.Resampling.LANCZOS)


def fit_cutout_to_canvas(
    im: Image.Image,
    canvas_size: tuple[int, int],
    foot_y: int | None = None,
    margin_x: int = 8,
    margin_y: int = 6,
) -> Image.Image:
    bbox = tight_bbox(im)
    crop = im.crop(bbox)
    cw, ch = canvas_size
    max_w = cw - 2 * margin_x
    max_h = (foot_y - margin_y) if foot_y is not None else (ch - 2 * margin_y)
    scale = min(max_w / crop.width, max_h / crop.height)
    nw = max(1, int(round(crop.width * scale)))
    nh = max(1, int(round(crop.height * scale)))
    resized = crop.resize((nw, nh), Image.Resampling.LANCZOS)
    px = (cw - nw) // 2
    py = (foot_y - nh) if foot_y is not None else ((ch - nh) // 2)
    out = Image.new("RGBA", canvas_size, (0, 0, 0, 0))
    out.alpha_composite(resized, (px, py))
    return out


# ---------------------------------------------------------------------------
# Procedural 3D Renderers (2x Supersampled, Zero Black Outlines)
# ---------------------------------------------------------------------------

def render_light_bulb() -> Image.Image:
    """112x136 3D glowing pear glass light bulb with dark ribbed metal screw cap at TOP."""
    W, H = 224, 272
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    cx = W * 0.5

    # Pear bulb glass radius profile vs normalized vertical coordinate t in [0, 1] (top->bottom)
    g_top, g_bot = 52.0, 258.0
    t = np.clip((yy - g_top) / (g_bot - g_top), 0.0, 1.0)
    # Smooth pear silhouette: slim neck near t=0 transitioning smoothly into circular sphere at t=0.62..1.0
    sphere_cy = 172.0
    sphere_r = 86.0
    dy_s = yy - sphere_cy
    r_sphere = np.sqrt(np.maximum(0.0, sphere_r ** 2 - dy_s ** 2))
    # Above sphere equator, blend smoothly from neck radius (29 px at g_top) to tangent of sphere
    neck_t = np.clip((yy - g_top) / (sphere_cy - g_top), 0.0, 1.0)
    smooth_s = neck_t * neck_t * (3.0 - 2.0 * neck_t)
    r_upper = 29.0 + (sphere_r - 29.0) * (smooth_s ** 0.85)
    r_prof = np.where(yy >= sphere_cy, r_sphere, r_upper)
    r_prof = np.where((yy >= g_top) & (yy <= sphere_cy + sphere_r), r_prof, -1.0)

    dx_g = np.abs(xx - cx)
    glass_mask = (r_prof > 0.5) & (dx_g <= r_prof)
    z_glass = np.sqrt(np.maximum(0.0, r_prof ** 2 - dx_g ** 2)) * 0.90
    z_glass = np.where(glass_mask, z_glass, 0.0)

    # Gunmetal screw cap at TOP (y = 14..60)
    cap_top, cap_bot = 14.0, 62.0
    cap_half = np.where(yy < 24.0, 22.0 + 7.0 * np.sin((yy - 14.0) / 10.0 * np.pi * 0.5), 30.0)
    # Add 3 horizontal screw threads
    thread = np.where((yy > 26.0) & (yy < 56.0), 2.5 * np.sin((yy - 26.0) / 30.0 * 3.0 * 2.0 * np.pi), 0.0)
    cap_r = cap_half + thread
    cap_mask = (yy >= cap_top) & (yy <= cap_bot) & (dx_g <= cap_r)
    z_cap = np.sqrt(np.maximum(0.0, cap_r ** 2 - dx_g ** 2)) * 0.92
    z_cap = np.where(cap_mask, z_cap, 0.0)

    # Top contact dome
    collar_mask = (yy >= 54.0) & (yy <= 64.0) & (dx_g <= 32.0)
    z_collar = np.where(collar_mask, np.sqrt(np.maximum(0.0, 32.0 ** 2 - dx_g ** 2)) * 0.85, 0.0)

    full_mask = glass_mask | cap_mask | collar_mask
    z = np.maximum(z_glass, np.maximum(z_cap, z_collar))
    z = gaussian_filter(z, sigma=0.6)

    albedo = np.zeros((H, W, 3), dtype=np.float32)
    albedo[glass_mask] = np.array([255.0, 218.0, 32.0], dtype=np.float32)
    albedo[cap_mask] = np.array([58.0, 62.0, 72.0], dtype=np.float32)
    albedo[collar_mask] = np.array([42.0, 44.0, 52.0], dtype=np.float32)

    # Warm inner glow core inside the bottom globe
    glow_dist = np.sqrt(((xx - cx) / 56.0) ** 2 + ((yy - 172.0) / 60.0) ** 2)
    core_glow = np.clip(1.0 - glow_dist, 0.0, 1.0) ** 1.6
    emissive = np.zeros((H, W, 3), dtype=np.float32)
    emissive[glass_mask] = (core_glow[glass_mask, None] * np.array([58.0, 54.0, 22.0], dtype=np.float32))

    # AO shadow right beneath cap & rim
    ao = np.ones((H, W), dtype=np.float32)
    ao[(yy >= 60.0) & (yy <= 74.0) & glass_mask] = 0.72 + 0.28 * ((yy[(yy >= 60.0) & (yy <= 74.0) & glass_mask] - 60.0) / 14.0)

    roughness = np.where(glass_mask, 0.12, 0.32)
    spec = np.where(glass_mask, 0.92, 0.68)

    rgb = shade_heightfield(z, albedo, roughness=roughness, spec_strength=spec, ao=ao, rim_strength=0.45, emissive=emissive, normal_scale=0.55)
    alpha = mask_to_aa_alpha(full_mask, blur_px=0.8)
    rgba = np.dstack([rgb, alpha])
    return downsample_ss(rgba, (112, 136))


def render_dagger() -> tuple[Image.Image, Image.Image]:
    """140x130 3D golden diagonal fantasy dagger (sharp tip DOWN-LEFT, dark hilt UP-RIGHT)."""
    W, H = 280, 260
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    cx, cy = W * 0.5, H * 0.52

    # Local coordinates along axis pointing DOWN-LEFT (-1, +1)/sqrt(2)
    inv_s2 = 1.0 / math.sqrt(2.0)
    u = ((xx - cx) * (-1.0) + (yy - cy) * (1.0)) * inv_s2  # +u -> blade tip (down-left)
    v = ((xx - cx) * (-1.0) + (yy - cy) * (-1.0)) * inv_s2  # perpendicular axis

    # Blade: u in [-8, +126], sharp triangular profile tapering smoothly
    blade_u = (u + 8.0) / 134.0
    blade_half_w = np.where((u >= -8.0) & (u <= 126.0), 27.0 * (1.0 - np.clip(blade_u, 0.0, 1.0) ** 1.12), -1.0)
    blade_mask = (blade_half_w > 0.2) & (np.abs(v) <= blade_half_w)
    # Crisp 3D diamond cross-section ridge down the center of the blade!
    z_blade = np.where(blade_mask, np.maximum(0.0, 1.0 - np.abs(v) / np.maximum(blade_half_w, 1e-3)) * 18.0, 0.0)

    # Sculpted curved crossguard around u in [-22, -6]
    guard_curve = -12.0 - 0.004 * (v * v)
    guard_mask = (np.abs(u - guard_curve) <= 8.5) & (np.abs(v) <= 44.0)
    gd_u = np.clip((u - guard_curve) / 8.5, -1.0, 1.0)
    gd_v = np.clip(v / 44.0, -1.0, 1.0)
    z_guard = np.where(guard_mask, np.sqrt(np.maximum(0.0, 1.0 - 0.85 * gd_u * gd_u)) * (1.0 - 0.35 * gd_v * gd_v) * 19.0, 0.0)

    # Dark wrapped grip u in [-86, -18]
    grip_w = 13.0 + 1.5 * np.sin((u + 86.0) / 10.0 * np.pi * 2.0)
    grip_mask = (u >= -86.0) & (u <= -18.0) & (np.abs(v) <= grip_w)
    z_grip = np.where(grip_mask, np.sqrt(np.maximum(0.0, grip_w ** 2 - v ** 2)) * 1.15, 0.0)

    # Chunky rounded spherical/oval pommel at u = -94
    pom_dist2 = ((u + 96.0) / 19.0) ** 2 + (v / 21.0) ** 2
    pom_mask = pom_dist2 <= 1.0
    z_pom = np.where(pom_mask, np.sqrt(np.maximum(0.0, 1.0 - pom_dist2)) * 22.0, 0.0)

    full_mask = blade_mask | guard_mask | grip_mask | pom_mask
    z = np.maximum(np.maximum(z_blade, z_guard), np.maximum(z_grip, z_pom))

    albedo = np.zeros((H, W, 3), dtype=np.float32)
    albedo[blade_mask] = GOLD_COLOR
    albedo[grip_mask] = np.array([50.0, 52.0, 62.0], dtype=np.float32)
    albedo[guard_mask] = np.array([62.0, 66.0, 78.0], dtype=np.float32)
    albedo[pom_mask] = np.array([242.0, 186.0, 28.0], dtype=np.float32)

    roughness = np.where(blade_mask | pom_mask, 0.16, 0.32)
    spec = np.where(blade_mask, 0.95, 0.65)
    rgb = shade_heightfield(z, albedo, roughness=roughness, spec_strength=spec, ao=1.0, rim_strength=0.42, normal_scale=0.9)
    alpha = mask_to_aa_alpha(full_mask, blur_px=0.8)
    d0 = downsample_ss(np.dstack([rgb, alpha]), (140, 130))
    d1 = d0.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
    return d0, d1


def render_frak_bubble() -> Image.Image:
    """360x138 3D puffed glossy golden-yellow comic speech bubble with bold 'FRAK!'."""
    W, H = 720, 276
    body_mask_im = Image.new("L", (W, H), 0)
    d = ImageDraw.Draw(body_mask_im)
    # Main rounded pill body
    d.rounded_rectangle([24, 14, W - 24, H - 56], radius=98, fill=255)
    # Smooth comic speech tail pointing bottom-left
    d.polygon([(118, H - 72), (62, H - 14), (176, H - 58)], fill=255)
    mask_arr = np.array(body_mask_im) > 128

    # Smooth domed heightfield from EDT inside bubble
    edt = distance_transform_edt(mask_arr).astype(np.float32)
    max_edt = max(1.0, float(edt.max()))
    norm_d = np.clip(edt / 34.0, 0.0, 1.0)
    # Puffed cushion curve (rounded bevel edges, gentle plump center)
    z = (1.0 - (1.0 - norm_d) ** 2.3) * 28.0 + (edt / max_edt) * 10.0
    z = gaussian_filter(np.where(mask_arr, z, 0.0), sigma=1.2)

    albedo = np.zeros((H, W, 3), dtype=np.float32)
    # Subtle golden warm gradient across puffed bubble instead of flat fill
    yy, _ = np.mgrid[0:H, 0:W].astype(np.float32)
    t_v = np.clip(yy / H, 0.0, 1.0)
    albedo[..., 0] = 255.0
    albedo[..., 1] = 232.0 - 44.0 * t_v
    albedo[..., 2] = 52.0 - 30.0 * t_v

    # Soft beveled rim darkening along very outer 5px for 3D comic pop (no harsh black line!)
    rim_ao = np.where(mask_arr, 0.62 + 0.38 * np.clip(edt / 7.0, 0.0, 1.0), 1.0)
    rgb = shade_heightfield(z, albedo, roughness=0.22, spec_strength=0.60, ao=rim_ao, rim_strength=0.35, normal_scale=0.65)

    # Render bold crisp dark charcoal 'FRAK!' lettering embossed inside
    text_layer = Image.new("L", (W, H), 0)
    td = ImageDraw.Draw(text_layer)
    font = None
    for fp in [
        "/System/Library/Fonts/Supplemental/Arial Black.ttf",
        "/System/Library/Fonts/Supplemental/Impact.ttf",
        "/System/Library/Fonts/HelveticaNeue.ttc",
    ]:
        if Path(fp).exists():
            font = ImageFont.truetype(fp, 128)
            break
    if font is None:
        font = ImageFont.load_default()
    txt = "FRAK!"
    bx0, by0, bx1, by1 = td.textbbox((0, 0), txt, font=font)
    tw, th = bx1 - bx0, by1 - by0
    tx = (W - tw) // 2 - bx0
    ty = ((H - 42) - th) // 2 - by0
    td.text((tx, ty), txt, fill=255, font=font)
    t_arr = np.array(text_layer).astype(np.float32) / 255.0

    # Subtle 3D letterpress bevel under 'FRAK!'
    highlight_shift = np.roll(t_arr, shift=(3, 3), axis=(0, 1))
    rgb_f = rgb.astype(np.float32)
    rgb_f = rgb_f * (1.0 - 0.35 * highlight_shift[..., None]) + np.array([255.0, 245.0, 175.0]) * (0.35 * highlight_shift[..., None])
    ink_col = np.array([32.0, 28.0, 38.0], dtype=np.float32)
    rgb_f = rgb_f * (1.0 - t_arr[..., None]) + ink_col[None, None, :] * t_arr[..., None]

    alpha = mask_to_aa_alpha(mask_arr, blur_px=1.0)
    rgba = np.dstack([np.clip(rgb_f, 0, 255).astype(np.uint8), alpha])
    return downsample_ss(rgba, (360, 138))


def render_tile_stone() -> Image.Image:
    """144x128 3D prehistoric block: continuous vibrant magenta cap on tapered carved gold rock base."""
    W, H = 288, 256
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    nx_u = xx / W

    # Top lush magenta rock/moss ledge spanning full x=[4, W-4] so tiled blocks join seamlessly!
    cap_top = 10.0 + 3.0 * np.sin(nx_u * np.pi * 4.0)
    cap_bot = 82.0 + 7.0 * np.sin(nx_u * np.pi * 6.0 + 0.8) + 4.0 * np.cos(nx_u * np.pi * 2.0)
    cap_mask = (xx >= 4.0) & (xx <= W - 4.0) & (yy >= cap_top) & (yy <= cap_bot)
    cap_edt = distance_transform_edt(cap_mask).astype(np.float32)
    z_cap = np.where(cap_mask, 22.0 * np.clip(cap_edt / 18.0, 0.0, 1.0) ** 0.55 + 2.5 * np.sin(nx_u * 25.0) * np.cos(yy * 0.14), 0.0)

    # Golden carved sandstone pedestal beneath (tapered inward toward bottom + two chunky teeth)
    ped_t = np.clip((yy - 72.0) / 172.0, 0.0, 1.0)
    left_edge = 14.0 + 26.0 * ped_t
    right_edge = (W - 14.0) - 26.0 * ped_t
    # Twin rock arch / notch along bottom edge (like classic 1984 Frak! dual rock feet)
    bot_profile = (
        244.0
        - 20.0 * np.exp(-((nx_u - 0.50) / 0.11) ** 2)
        - 10.0 * np.exp(-((nx_u - 0.18) / 0.07) ** 2)
        - 10.0 * np.exp(-((nx_u - 0.82) / 0.07) ** 2)
    )
    ped_mask = (yy >= 72.0) & (yy <= bot_profile) & (xx >= left_edge) & (xx <= right_edge)
    ped_edt = distance_transform_edt(ped_mask).astype(np.float32)
    # Sculpted 3D diamond/chiseled stone facet ribs on golden sandstone (no black ink!)
    diag_a = np.abs(np.sin((xx * 0.055 + yy * 0.055) * np.pi * 0.55))
    diag_b = np.abs(np.sin((xx * 0.055 - yy * 0.055) * np.pi * 0.55))
    chisel = (np.minimum(diag_a, diag_b) ** 0.7) * 7.5
    z_ped = np.where(ped_mask, 16.0 * np.clip(ped_edt / 20.0, 0.0, 1.0) ** 0.6 + chisel, 0.0)

    full_mask = cap_mask | ped_mask
    z = np.where(cap_mask, np.maximum(z_cap + 6.0, z_ped), z_ped)
    z = gaussian_filter(z, sigma=0.7)

    albedo = np.zeros((H, W, 3), dtype=np.float32)
    albedo[ped_mask] = GOLD_COLOR * (0.88 + 0.12 * (np.minimum(diag_a[ped_mask], diag_b[ped_mask])[..., None]))
    albedo[cap_mask] = MAG_COLOR

    # Contact AO shadow where magenta overhang meets golden stone
    ao = np.ones((H, W), dtype=np.float32)
    overhang = ped_mask & (~cap_mask) & (yy < cap_bot + 16.0)
    ao[overhang] = 0.45 + 0.55 * np.clip((yy[overhang] - cap_bot[overhang]) / 16.0, 0.0, 1.0)

    rgb = shade_heightfield(z, albedo, roughness=0.45, spec_strength=0.35, ao=ao, rim_strength=0.30, normal_scale=0.9)
    alpha = mask_to_aa_alpha(full_mask, blur_px=0.8)
    return downsample_ss(np.dstack([rgb, alpha]), (144, 128))


def render_ladder_wood() -> Image.Image:
    """112x128 3D golden-yellow wooden/bamboo ladder (rails tile 100% seamlessly top-to-bottom)."""
    W, H = 224, 256
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)

    # Two parallel cylindrical vertical rails spanning FULL y=0..H for zero vertical seam!
    rail_centers = (72.0, 152.0)
    rail_r = 14.5
    rail_mask = np.zeros((H, W), dtype=bool)
    z_rail = np.zeros((H, W), dtype=np.float32)
    grain = 0.6 * np.sin(xx * 0.65) + 0.4 * np.cos(yy * 0.09)
    for rcx in rail_centers:
        dx = np.abs(xx - rcx)
        m = dx <= rail_r
        zr = np.where(m, np.sqrt(np.maximum(0.0, rail_r ** 2 - dx ** 2)) + 0.8 * grain, 0.0)
        rail_mask |= m
        z_rail = np.maximum(z_rail, zr)

    # Two horizontal cylindrical rungs projecting slightly beyond rails (classic '#' silhouette)
    # 14 world units apart (112 px here), also from one piece to the next, so Trogg's climbing hands land on them
    rung_ys = (72.0, 184.0)
    rung_r = 12.5
    rung_mask = np.zeros((H, W), dtype=bool)
    z_rung = np.zeros((H, W), dtype=np.float32)
    lash_mask = np.zeros((H, W), dtype=bool)
    for ry in rung_ys:
        dy = np.abs(yy - ry)
        inside_x = (xx >= 20.0) & (xx <= W - 20.0)
        # Round pill caps at left & right rung tips
        dist_cap = np.sqrt(np.maximum(0.0, dy) ** 2 + np.maximum(0.0, np.abs(xx - W * 0.5) - (W * 0.5 - 24.0)) ** 2)
        m = dist_cap <= rung_r
        zr = np.where(m, np.sqrt(np.maximum(0.0, rung_r ** 2 - dist_cap ** 2)) + 1.5, 0.0)
        rung_mask |= m
        z_rung = np.maximum(z_rung, zr)
        for rcx in rail_centers:
            lash_mask |= (np.abs(xx - rcx) <= rail_r + 1.5) & (dy <= rung_r + 1.5) & (np.abs(xx - rcx) + dy < rail_r + rung_r - 2.0)

    full_mask = rail_mask | rung_mask
    z = np.maximum(z_rail, z_rung)
    z = gaussian_filter(z, sigma=0.5)

    albedo = np.zeros((H, W, 3), dtype=np.float32)
    albedo[full_mask] = GOLD_COLOR * (0.94 + 0.06 * grain[full_mask, None])
    albedo[lash_mask] = np.array([156.0, 96.0, 26.0], dtype=np.float32)  # warm bamboo cord lashing

    ao = np.ones((H, W), dtype=np.float32)
    for ry in rung_ys:
        near_rung = rail_mask & (~rung_mask) & (np.abs(yy - ry) < rung_r + 10.0)
        ao[near_rung] *= 0.60 + 0.40 * np.clip((np.abs(yy[near_rung] - ry) - rung_r) / 10.0, 0.0, 1.0)

    rgb = shade_heightfield(z, albedo, roughness=0.40, spec_strength=0.42, ao=ao, rim_strength=0.30, normal_scale=0.9)
    alpha = mask_to_aa_alpha(full_mask, blur_px=0.7)
    return downsample_ss(np.dstack([rgb, alpha]), (112, 128))


def render_jungle_log(target_w: int, target_h: int, seed: float = 0.0, add_knots: bool = True) -> Image.Image:
    """Native 3D sculpted vibrant-magenta cylindrical jungle log matching exact stage 2 dimensions."""
    W, H = target_w * 2, target_h * 2
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)

    # Walkable top at ~y=14 (7 px at 1x) inside 112/136 heights so Trogg's feet rest on top rim!
    cyl_top = 14.0
    cyl_bot = min(float(H) - 18.0, cyl_top + 196.0)
    cy = 0.5 * (cyl_top + cyl_bot)
    rad = 0.5 * (cyl_bot - cyl_top)

    end_rx = min(44.0, W * 0.14)
    left_cap_cx = end_rx + 8.0
    right_cap_cx = W - end_rx - 8.0

    # Slightly organic cylindrical wave along bark length
    wave = 2.0 * np.sin(xx * 0.028 + seed) + 1.4 * np.cos(xx * 0.061 - seed * 0.7)
    dy = yy - (cy + wave * 0.45)

    # End cap ellipse on right (shows cut wood rings) & rounded bark cap on left
    in_mid = (xx >= left_cap_cx) & (xx <= right_cap_cx) & (np.abs(dy) <= rad)
    d_left = ((xx - left_cap_cx) / end_rx) ** 2 + (dy / rad) ** 2
    d_right = ((xx - right_cap_cx) / end_rx) ** 2 + (dy / rad) ** 2
    in_left = (xx < left_cap_cx) & (d_left <= 1.0)
    in_right = (xx > right_cap_cx) & (d_right <= 1.0)

    # Small underside carved bark branch nub(s) on longer logs (signature Stage 2 look)
    nub_mask = np.zeros((H, W), dtype=bool)
    z_nub = np.zeros((H, W), dtype=np.float32)
    if add_knots and target_w >= 260:
        kn_xs = [W * 0.24, W * 0.78] if target_w >= 540 else [W * 0.68]
        for kidx, kx in enumerate(kn_xs):
            kd = ((xx - kx) / 20.0) ** 2 + ((yy - (cyl_bot - 6.0)) / 18.0) ** 2
            km = (kd <= 1.0) & (yy >= cy + rad * 0.55)
            nub_mask |= km
            z_nub = np.maximum(z_nub, np.where(km, np.sqrt(np.maximum(0.0, 1.0 - kd)) * 18.0, 0.0))

    full_mask = in_mid | in_left | in_right | nub_mask

    # Cylinder Z depth + organic 3D longitudinal bark grooves
    norm_y = np.clip(dy / rad, -1.0, 1.0)
    z_cyl = np.sqrt(np.maximum(0.0, 1.0 - norm_y ** 2)) * 34.0
    bark_grooves = (
        2.4 * np.sin(dy * 0.24 + 2.2 * np.sin(xx * 0.025 + seed))
        + 1.3 * np.sin(dy * 0.52 - 1.5 * np.cos(xx * 0.055 + seed))
    )
    z_cap_r = np.where(in_right, np.sqrt(np.maximum(0.0, 1.0 - d_right)) * 22.0 + 10.0, 0.0)
    z_cap_l = np.where(in_left, np.sqrt(np.maximum(0.0, 1.0 - d_left)) * 34.0, 0.0)

    cap_blend = np.clip((xx - (right_cap_cx - 12.0)) / 14.0, 0.0, 1.0)
    z_mid = np.where(in_left, z_cap_l + bark_grooves * 0.4, z_cyl + bark_grooves)
    z = (1.0 - cap_blend) * z_mid + cap_blend * np.maximum(z_mid, z_cap_r)
    z = np.maximum(z, z_nub)
    z = gaussian_filter(np.where(full_mask, z, 0.0), sigma=0.7)

    albedo = np.zeros((H, W, 3), dtype=np.float32)
    bark_shade = 0.86 + 0.14 * np.tanh(bark_grooves * 0.4)
    albedo[full_mask] = MAG_COLOR * bark_shade[full_mask, None]

    # Pale warm pink/cream concentric cut-wood rings on the right end cap
    ring_r = np.sqrt(np.clip(d_right, 0.0, 1.0))
    rings = 0.5 + 0.5 * np.sin(ring_r * 22.0)
    cut_wood = np.array([252.0, 178.0, 224.0], dtype=np.float32) * (0.86 + 0.14 * rings[..., None])
    cap_interior = in_right & (ring_r < 0.84)
    albedo[cap_interior] = cut_wood[cap_interior]

    rgb = shade_heightfield(z, albedo, roughness=0.42, spec_strength=0.38, ao=1.0, rim_strength=0.34, normal_scale=0.85)
    alpha = mask_to_aa_alpha(full_mask, blur_px=0.8)
    return downsample_ss(np.dstack([rgb, alpha]), (target_w, target_h))


def render_ladder_rope() -> Image.Image:
    """56x224 3D braided golden-yellow S-wave jungle rope (exact 1-period tileable vertically)."""
    W, H = 112, 448
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    cx = W * 0.5
    # Exact 1-period vertical S-wave so consecutive segments align cleanly!
    rope_x = cx + 10.5 * np.sin(2.0 * np.pi * yy / H)
    rope_r = 13.0
    dx = xx - rope_x
    mask = np.abs(dx) <= rope_r

    # Diagonal helical braid pattern (also periodic in H)
    braid = np.sin(2.0 * np.pi * (yy * 10.0 / H + dx * 0.025))
    braid2 = np.sin(2.0 * np.pi * (yy * 10.0 / H - dx * 0.025))
    twist = 1.8 * np.maximum(braid, braid2)
    z = np.where(mask, np.sqrt(np.maximum(0.0, rope_r ** 2 - dx ** 2)) + twist, 0.0)
    z = gaussian_filter(z, sigma=0.5)

    albedo = np.zeros((H, W, 3), dtype=np.float32)
    albedo[mask] = GOLD_COLOR * (0.86 + 0.14 * twist[mask, None] / 1.8)
    ao = np.where(mask, 0.78 + 0.22 * np.clip((twist + 1.8) / 3.6, 0.0, 1.0), 1.0)

    rgb = shade_heightfield(z, albedo, roughness=0.45, spec_strength=0.36, ao=ao, rim_strength=0.32, normal_scale=1.0)
    alpha = mask_to_aa_alpha(mask, blur_px=0.7)
    return downsample_ss(np.dstack([rgb, alpha]), (56, 224))


def render_tile_girder() -> Image.Image:
    """112x128 3D sculpted metallic golden industrial hourglass/X-truss girder."""
    W, H = 224, 256
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)

    # Flat walkable top beam (y=8..36) & bottom beam (y=220..248) spanning full width x=4..W-4
    top_flange = (xx >= 4.0) & (xx <= W - 4.0) & (yy >= 8.0) & (yy <= 36.0)
    bot_flange = (xx >= 4.0) & (xx <= W - 4.0) & (yy >= H - 36.0) & (yy <= H - 8.0)

    # Diagonal metallic X-braces connecting top flange corners to bottom flange corners
    p1, p2 = np.array([26.0, 28.0]), np.array([W - 26.0, H - 28.0])
    q1, q2 = np.array([W - 26.0, 28.0]), np.array([26.0, H - 28.0])

    def seg_dist(a: np.ndarray, b: np.ndarray) -> np.ndarray:
        ab = b - a
        ab2 = float(np.dot(ab, ab))
        t = np.clip(((xx - a[0]) * ab[0] + (yy - a[1]) * ab[1]) / ab2, 0.0, 1.0)
        return np.sqrt((xx - (a[0] + t * ab[0])) ** 2 + (yy - (a[1] + t * ab[1])) ** 2)

    d_a = seg_dist(p1, p2)
    d_b = seg_dist(q1, q2)
    brace_r = 14.0
    brace_mask = (d_a <= brace_r) | (d_b <= brace_r)

    full_mask = top_flange | bot_flange | brace_mask
    z_top = np.where(top_flange, np.sin(np.clip((yy - 8.0) / 28.0, 0.0, 1.0) * np.pi) * 14.0 + 4.0, 0.0)
    z_bot = np.where(bot_flange, np.sin(np.clip((yy - (H - 36.0)) / 28.0, 0.0, 1.0) * np.pi) * 14.0 + 4.0, 0.0)
    z_a = np.where(d_a <= brace_r, np.sqrt(np.maximum(0.0, brace_r ** 2 - d_a ** 2)) * 0.9, 0.0)
    z_b = np.where(d_b <= brace_r, np.sqrt(np.maximum(0.0, brace_r ** 2 - d_b ** 2)) * 0.9, 0.0)

    # 3D raised rivet domes at corners + center X junction
    rivets = [(30.0, 22.0), (W - 30.0, 22.0), (30.0, H - 22.0), (W - 30.0, H - 22.0), (W * 0.5, H * 0.5)]
    z_rivet = np.zeros((H, W), dtype=np.float32)
    for rx, ry in rivets:
        rd = np.sqrt((xx - rx) ** 2 + (yy - ry) ** 2)
        rm = rd <= 8.5
        z_rivet = np.maximum(z_rivet, np.where(rm, 15.0 + np.sqrt(np.maximum(0.0, 8.5 ** 2 - rd ** 2)) * 0.7, 0.0))

    z = np.maximum(np.maximum(z_top, z_bot), np.maximum(np.maximum(z_a, z_b), z_rivet))
    z = gaussian_filter(z, sigma=0.5)

    albedo = np.zeros((H, W, 3), dtype=np.float32)
    albedo[full_mask] = GOLD_COLOR
    albedo[z_rivet > 15.0] = np.array([255.0, 224.0, 75.0], dtype=np.float32)

    rgb = shade_heightfield(z, albedo, roughness=0.20, spec_strength=0.82, ao=1.0, rim_strength=0.40, normal_scale=0.9)
    alpha = mask_to_aa_alpha(full_mask, blur_px=0.7)
    return downsample_ss(np.dstack([rgb, alpha]), (112, 128))


def _chain_torus_link(
    xx: np.ndarray,
    yy: np.ndarray,
    cx: float,
    cy: float,
    rx: float,
    ry: float,
    tube_r: float,
    is_front: bool,
) -> tuple[np.ndarray, np.ndarray]:
    """Signed 3D stadium-loop link depth buffer."""
    # Straight vertical sides length 2*half_v, circular caps radius rx
    half_v = max(1.0, ry - rx)
    dy_clamped = np.clip(yy - cy, -half_v, half_v)
    loop_d = np.sqrt((xx - cx) ** 2 + ((yy - cy) - dy_clamped) ** 2)
    dist_tube = np.abs(loop_d - rx)
    mask = dist_tube <= tube_r
    z_local = np.where(mask, np.sqrt(np.maximum(0.0, tube_r ** 2 - dist_tube ** 2)), 0.0)
    z = np.where(mask, z_local + (tube_r * 1.15 if is_front else 0.0), 0.0)
    return mask, z


def render_chains() -> dict[str, Image.Image]:
    """Render seamless Top (80x128), Mid (80x128), Bot (80x64) alternating magenta/gold 3D chains."""
    W = 160
    # Pieces sit 28 world units (224 px here) apart but are 256 px tall, so each also draws the links it shares with
    # its neighbours. Links are 14 units (112 px) apart throughout, matching the ladder's rungs and Trogg's grip.
    cx = W * 0.5
    link_rx, link_ry, tube_r = 22.0, 42.0, 12.0

    def render_segment(h_ss: int, link_specs: list[tuple[float, np.ndarray, bool]]) -> Image.Image:
        yy, xx = np.mgrid[0:h_ss, 0:W].astype(np.float32)
        full_mask = np.zeros((h_ss, W), dtype=bool)
        z_best = np.zeros((h_ss, W), dtype=np.float32)
        albedo = np.zeros((h_ss, W, 3), dtype=np.float32)
        for cy_l, col, is_front in link_specs:
            if not is_front:
                # Edge-on connecting link centered vertically at cy_l
                ly = np.abs(yy - cy_l)
                inside = (ly <= link_ry * 0.82) & (np.abs(xx - cx) <= tube_r * 1.08)
                dz = np.sqrt(np.maximum(0.0, (tube_r * 1.08) ** 2 - (xx - cx) ** 2)) * 0.85
                better = inside & (dz > z_best)
                full_mask |= inside
                z_best[better] = dz[better]
                albedo[better] = col
            else:
                m, z_l = _chain_torus_link(xx, yy, cx, cy_l, link_rx, link_ry, tube_r, is_front=True)
                better = m & (z_l > z_best)
                full_mask |= m
                z_best[better] = z_l[better]
                albedo[better] = col
        z_s = gaussian_filter(z_best, sigma=0.5)
        rgb = shade_heightfield(z_s, albedo, roughness=0.20, spec_strength=0.85, ao=1.0, rim_strength=0.45, normal_scale=0.9)
        alpha = mask_to_aa_alpha(full_mask, blur_px=0.7)
        return downsample_ss(np.dstack([rgb, alpha]), (W // 2, h_ss // 2))

    mid_specs = [
        (16.0, GOLD_COLOR, False),
        (128.0, GOLD_COLOR, False),
        (240.0, GOLD_COLOR, False),
        (-40.0, MAG_COLOR, True),
        (72.0, MAG_COLOR, True),
        (184.0, MAG_COLOR, True),
        (296.0, MAG_COLOR, True),
    ]
    mid_img = render_segment(256, mid_specs)

    # Top tile (160x256 -> 80x128): gold top mount ring + magenta link connecting smoothly to Mid @ y=256
    top_specs = [
        (128.0, GOLD_COLOR, False),
        (240.0, GOLD_COLOR, False),
        (72.0, GOLD_COLOR, True),
        (184.0, MAG_COLOR, True),
        (296.0, MAG_COLOR, True),
    ]
    top_img = render_segment(256, top_specs)

    # Bot tile (160x128 -> 80x64): connects cleanly from Mid bottom @ y=0 and ends with solid rounded gold clasp
    bot_specs = [
        (16.0, GOLD_COLOR, False),
        (-40.0, MAG_COLOR, True),
        (72.0, MAG_COLOR, True),
    ]
    bot_img = render_segment(128, bot_specs)

    return {
        "ladderChainTop": top_img,
        "ladderChainMid": mid_img,
        "ladderChainBot": bot_img,
    }


def build_3d_world_sprites() -> dict[str, Image.Image]:
    out: dict[str, Image.Image] = {}

    # Part A: 6 Vision-cutout 3D assets
    specs_cutout = [
        ("scrubbly", (280, 324), 316, 300_000),
        ("poglet", (208, 288), 280, 300),
        ("hooter", (176, 200), 192, 300_000),
        ("key", (208, 96), None, 300),
        ("gem", (140, 110), None, 300_000),
        ("balloon", (140, 120), None, 300_000),
    ]
    for name, canvas_sz, foot_y, max_hole in specs_cutout:
        im = Image.open(CUT_DIR / f"{name}.png")
        im = repair_cutout_holes(im, SRC_DIR / f"{name}.jpg", max_hole_area=max_hole)
        im = clean_cutout(im)
        out[name] = fit_cutout_to_canvas(im, canvas_sz, foot_y=foot_y)

    # Part B: 2x SS 3D studio-lit geometric assets (zero black ink outlines)
    out["lightBulb"] = render_light_bulb()
    out["dagger0"], out["dagger1"] = render_dagger()
    out["frakBubble"] = render_frak_bubble()
    out["tileStone"] = render_tile_stone()
    out["ladderWood"] = render_ladder_wood()
    out["ladderRope"] = render_ladder_rope()
    out["tileGirder"] = render_tile_girder()
    out.update(render_chains())

    # All exact Jungle Logs + modular segments in stage 2
    out["log44"] = render_jungle_log(560, 136, seed=1.1, add_knots=True)
    out["log45"] = render_jungle_log(752, 136, seed=2.4, add_knots=True)
    out["log46"] = render_jungle_log(752, 136, seed=4.7, add_knots=True)
    out["log47"] = render_jungle_log(1136, 136, seed=6.2, add_knots=True)
    out["log48"] = render_jungle_log(272, 136, seed=0.5, add_knots=True)
    out["log49"] = render_jungle_log(176, 112, seed=3.3, add_knots=False)
    out["tileLog"] = out["log49"].copy()
    out["tileLogLeft"] = render_jungle_log(144, 112, seed=1.9, add_knots=False)
    out["tileLogMid0"] = render_jungle_log(112, 112, seed=2.9, add_knots=False)
    out["tileLogMid1"] = render_jungle_log(112, 136, seed=3.9, add_knots=True)
    out["tileLogMid2"] = render_jungle_log(112, 112, seed=4.9, add_knots=False)
    out["tileLogRight"] = render_jungle_log(144, 112, seed=5.9, add_knots=False)

    return out


def load_3d_world_sprites() -> dict[str, Image.Image]:
    return build_3d_world_sprites()


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    sprites = build_3d_world_sprites()
    for name, im in sprites.items():
        im.save(OUT_DIR / f"{name}.png")

    order = [
        "scrubbly", "poglet", "hooter", "key", "gem", "lightBulb",
        "balloon", "dagger0", "dagger1", "frakBubble", "tileStone", "ladderWood",
        "log49", "log48", "log44", "ladderRope", "tileGirder", "ladderChainMid",
        "ladderChainTop", "ladderChainBot", "log45", "log46", "log47", "tileLogLeft",
    ]
    cols = 6
    cell_w, cell_h = 180, 170
    rows = (len(order) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * cell_w + 20, rows * cell_h + 44), (20, 26, 34))
    draw = ImageDraw.Draw(sheet)
    draw.text((16, 12), "3D World Assets Check (Enemies, Pickups, Hazards, Speech Bubble, Platforms & Ladders)", fill=(255, 255, 100))

    cyan = (0, 235, 245, 255)
    for idx, key in enumerate(order):
        r, c = divmod(idx, cols)
        x0 = 10 + c * cell_w
        y0 = 40 + r * cell_h
        im = sprites[key]
        box_w, box_h = cell_w - 14, cell_h - 26
        sc = min(box_w / im.width, box_h / im.height)
        nw = max(1, int(round(im.width * sc)))
        nh = max(1, int(round(im.height * sc)))
        bg = Image.new("RGBA", (nw, nh), cyan)
        bg.alpha_composite(im.resize((nw, nh), Image.Resampling.LANCZOS))
        sheet.paste(bg.convert("RGB"), (x0 + (cell_w - nw) // 2, y0 + (box_h - nh) // 2))
        draw.text((x0 + 8, y0 + box_h + 4), key, fill=(220, 230, 240))

    sheet_path = OUT_DIR / "world_3d_sheet.png"
    sheet.save(sheet_path)
    print(f"Saved {len(sprites)} 3D world sprites to {OUT_DIR}")
    print(f"Saved contact sheet: {sheet_path}")


if __name__ == "__main__":
    main()
