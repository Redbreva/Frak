#!/usr/bin/env python3
"""
Hand-traced Hi-Res Trogg sprite renderer using BIG_TROGG.png as the style guide:
- Pure flat BBC colours (#FF00FF Magenta, #FFFF00 Yellow, #000000 Black)
- Sleek, smooth cubic Bezier contours with uniform ~0.58 BBC-px black ink lines
- Explicit corner vertices (zero Catmull-Rom overshoot horns!)
- 4x supersampled rasterization (32 px/unit) -> LANCZOS downsample to 8x HD (8 px/unit)
"""

from __future__ import annotations
from pathlib import Path
import sys

import cv2
import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
RAM_PATH = ROOT / "reference" / "decoded_ssd" / "Frak_runtime_ram_0000_5fff.bin"
OUT_DIR = ROOT / "reference" / "sprites_hires"

sys.path.insert(0, str(ROOT / "reference"))
from decode_ssd_and_extract_sprites import SpriteExtractor  # noqa: E402

SCALE = 8
SS = 4  # 4x supersampling (32 subpixels per 1 BBC pixel)
PX_PER_BBC = SCALE * SS

INK_BGRA = (0, 0, 0, 255)
BLK_BGRA = (0, 0, 0, 255)
MAG_BGRA = (255, 0, 255, 255)
YEL_BGRA = (0, 255, 255, 255)


def cubic_bezier(p0, p1, p2, p3, steps=24):
    t = np.linspace(0.0, 1.0, steps)[:, None]
    u = 1.0 - t
    return (
        (u ** 3) * np.array(p0)
        + 3.0 * (u ** 2) * t * np.array(p1)
        + 3.0 * u * (t ** 2) * np.array(p2)
        + (t ** 3) * np.array(p3)
    )


def smooth_closed_spline(
    pts: list[tuple[float, float]],
    corners: set[int] | None = None,
    tension: float = 0.23,
    samples_per_seg: int = 20,
) -> np.ndarray:
    """
    Build a smooth C1 cubic Bezier closed loop. Indices listed in `corners` keep sharp crisp vertices
    without overshoot loops or degenerate duplicate points.
    """
    arr = np.asarray(pts, dtype=np.float64)
    n = len(arr)
    corners = corners or set()
    out = []
    for i in range(n):
        j = (i + 1) % n
        p_prev = arr[(i - 1) % n]
        p0 = arr[i]
        p1 = arr[j]
        p_next = arr[(j + 1) % n]

        t0 = np.zeros(2) if i in corners else (p1 - p_prev) * tension
        t1 = np.zeros(2) if j in corners else (p_next - p0) * tension
        # Gently tame tangents across very unequal adjacent edge lengths
        seg_len = max(1e-6, float(np.linalg.norm(p1 - p0)))
        for tang in (t0, t1):
            ln = float(np.linalg.norm(tang))
            if ln > seg_len * 0.45:
                tang *= (seg_len * 0.45) / ln
        seg = cubic_bezier(p0, p0 + t0, p1 - t1, p1, steps=samples_per_seg)
        out.append(seg[:-1])
    return np.vstack(out)


def smooth_open_spline(
    pts: list[tuple[float, float]],
    corners: set[int] | None = None,
    tension: float = 0.23,
    samples_per_seg: int = 20,
) -> np.ndarray:
    arr = np.asarray(pts, dtype=np.float64)
    n = len(arr)
    if n < 2:
        return arr
    corners = corners or set()
    out = []
    for i in range(n - 1):
        j = i + 1
        p_prev = arr[i] if i == 0 else arr[i - 1]
        p0 = arr[i]
        p1 = arr[j]
        p_next = arr[j] if j + 1 >= n else arr[j + 1]

        t0 = np.zeros(2) if (i == 0 or i in corners) else (p1 - p_prev) * tension
        t1 = np.zeros(2) if (j == n - 1 or j in corners) else (p_next - p0) * tension
        seg_len = max(1e-6, float(np.linalg.norm(p1 - p0)))
        for tang in (t0, t1):
            ln = float(np.linalg.norm(tang))
            if ln > seg_len * 0.45:
                tang *= (seg_len * 0.45) / ln
        seg = cubic_bezier(p0, p0 + t0, p1 - t1, p1, steps=samples_per_seg)
        out.append(seg[:-1] if j < n - 1 else seg)
    return np.vstack(out)


class VectorCanvas:
    def __init__(self, w_bbc: int, h_bbc: int, pad_bbc: int = 1):
        self.w_bbc = w_bbc
        self.h_bbc = h_bbc
        self.pad_bbc = pad_bbc
        self.W = (w_bbc + 2 * pad_bbc) * PX_PER_BBC
        self.H = (h_bbc + 2 * pad_bbc) * PX_PER_BBC
        self.img = np.zeros((self.H, self.W, 4), dtype=np.uint8)
        self.default_stroke_bbc = 0.60  # matches BIG_TROGG.png ink-to-height proportion cleanly

    def _to_px(self, curve: np.ndarray) -> np.ndarray:
        shifted = (curve + self.pad_bbc) * PX_PER_BBC
        return np.rint(shifted).astype(np.int32).reshape(-1, 1, 2)

    def fill_only(self, pts: list[tuple[float, float]], fill_bgra: tuple[int, int, int, int],
                  corners: set[int] | None = None, tension: float = 0.23):
        curve = smooth_closed_spline(pts, corners=corners, tension=tension)
        poly = self._to_px(curve)
        cv2.fillPoly(self.img, [poly], fill_bgra, lineType=cv2.LINE_AA)

    def fill_stroke(self, pts: list[tuple[float, float]], fill_bgra: tuple[int, int, int, int],
                    corners: set[int] | None = None, tension: float = 0.23,
                    stroke: bool = True, stroke_w: float | None = None):
        curve = smooth_closed_spline(pts, corners=corners, tension=tension)
        poly = self._to_px(curve)
        cv2.fillPoly(self.img, [poly], fill_bgra, lineType=cv2.LINE_AA)
        if stroke:
            t = max(2, int(round((stroke_w if stroke_w is not None else self.default_stroke_bbc) * PX_PER_BBC)))
            cv2.polylines(self.img, [poly], isClosed=True, color=INK_BGRA, thickness=t, lineType=cv2.LINE_AA)

    def open_stroke(self, pts: list[tuple[float, float]], corners: set[int] | None = None,
                    tension: float = 0.23, stroke_w: float | None = None, color=INK_BGRA):
        curve = smooth_open_spline(pts, corners=corners, tension=tension)
        poly = self._to_px(curve)
        t = max(2, int(round((stroke_w if stroke_w is not None else self.default_stroke_bbc) * PX_PER_BBC)))
        cv2.polylines(self.img, [poly], isClosed=False, color=color, thickness=t, lineType=cv2.LINE_AA)
        r = max(1, t // 2)
        for end in (curve[0], curve[-1]):
            cx = int(round((end[0] + self.pad_bbc) * PX_PER_BBC))
            cy = int(round((end[1] + self.pad_bbc) * PX_PER_BBC))
            cv2.circle(self.img, (cx, cy), r, color, -1, lineType=cv2.LINE_AA)

    def finish(self) -> Image.Image:
        rgba = cv2.cvtColor(self.img, cv2.COLOR_BGRA2RGBA)
        pil_ss = Image.fromarray(rgba, mode="RGBA")
        out_w = (self.w_bbc + 2 * self.pad_bbc) * SCALE
        out_h = (self.h_bbc + 2 * self.pad_bbc) * SCALE
        return pil_ss.resize((out_w, out_h), Image.Resampling.LANCZOS)


def mirror_pts(pts: list[tuple[float, float]], w_bbc: float) -> list[tuple[float, float]]:
    return [(w_bbc - x, y) for (x, y) in pts]


# ---------------------------------------------------------------------------
# Legs ($01..$04) with crisp heel/sole corners matching BIG_TROGG.png
# ---------------------------------------------------------------------------

def right_walk_legs(frame_idx: int) -> list[tuple[list[tuple[float, float]], set[int], float]]:
    if frame_idx == 0:
        # WalkR0 ($34) — exact BIG_TROGG.png stride
        back_leg = [
            (9.8, 22.8), (8.2, 27.6), (4.6, 33.1), (9.9, 33.1), (9.7, 30.8), (11.8, 26.8), (13.0, 22.8),
        ]
        front_leg = [
            (9.6, 22.8), (12.0, 27.4), (12.8, 33.1), (18.8, 33.1), (19.6, 31.8), (18.8, 30.7),
            (16.4, 31.2), (15.5, 25.4), (15.2, 22.6),
        ]
        return [(back_leg, {2, 3}, 0.22), (front_leg, {2}, 0.22)]
    if frame_idx == 1:
        # WalkR1 ($35) — standing leg + bent rear calf
        rear_calf = [
            (10.6, 24.8), (8.4, 27.8), (7.6, 30.4), (9.5, 32.8), (11.7, 31.2), (11.2, 26.8),
        ]
        main_leg = [
            (10.0, 22.8), (10.4, 29.0), (10.2, 33.2), (16.3, 33.2), (16.9, 32.0), (16.2, 31.0),
            (14.4, 31.3), (14.8, 22.8),
        ]
        return [(rear_calf, set(), 0.24), (main_leg, {2}, 0.22)]
    if frame_idx == 2:
        # WalkR2 ($36) — rear leg planting + front swinging leg
        rear_leg = [
            (9.6, 22.8), (9.2, 28.4), (9.0, 33.2), (14.0, 33.2), (13.6, 28.2), (13.8, 22.8),
        ]
        front_leg = [
            (12.2, 22.8), (13.8, 28.0), (14.6, 32.6), (18.5, 32.8), (19.6, 31.1), (19.1, 29.2),
            (17.5, 29.8), (16.4, 23.0),
        ]
        return [(rear_leg, {2, 3}, 0.22), (front_leg, {2}, 0.22)]
    # WalkR3 ($37) — wide trailing back leg + upright front leg
    back_leg = [
        (10.2, 23.0), (8.2, 26.8), (4.0, 28.6), (5.4, 30.8), (8.4, 30.6), (11.4, 26.8), (13.2, 23.0),
    ]
    front_leg = [
        (11.6, 22.8), (11.8, 28.6), (11.6, 33.2), (16.5, 33.2), (17.0, 32.0), (16.2, 31.1),
        (14.9, 31.3), (15.4, 22.8),
    ]
    return [(back_leg, {2}, 0.22), (front_leg, {2}, 0.22)]


def draw_right_trogg(vc: VectorCanvas, leg_idx: int, throwing: bool = False):
    """Exact BIG_TROGG.png-style Right-facing Trogg (walkR0..3 & throwR)."""
    if throwing:
        # ThrowR ($3C) wide lunging stride
        back_l = [(9.2, 22.8), (7.0, 27.8), (3.4, 33.1), (7.8, 33.1), (8.8, 29.8), (11.2, 26.5), (12.6, 22.8)]
        front_l = [(10.8, 22.8), (12.2, 28.4), (12.0, 33.1), (17.2, 33.1), (17.7, 31.8), (16.9, 31.0), (15.1, 31.3), (15.4, 22.8)]
        vc.fill_stroke(back_l, MAG_BGRA, corners={2, 3}, tension=0.22)
        vc.fill_stroke(front_l, MAG_BGRA, corners={2}, tension=0.22)
    else:
        for poly, crn, tens in right_walk_legs(leg_idx):
            vc.fill_stroke(poly, MAG_BGRA, corners=crn, tension=tens)

    sx = -1.7 if throwing else 0.0

    # Continuous magenta body silhouette (neck flows organically from head into chest/back like BIG_TROGG.png!)
    if throwing:
        body = [
            (7.4, 9.6), (13.2, 8.6), (14.8, 4.4), (17.6, 2.5), (20.4, 3.2),
            (21.4, 5.1), (25.2 + sx, 5.3), (25.9 + sx, 6.2), (25.2 + sx, 7.2),
            (20.8 + sx, 7.2), (21.0 + sx, 8.4), (19.6 + sx, 9.5), (17.4 + sx, 9.6),
            (19.0, 12.6), (19.2, 17.5), (17.8, 21.8), (14.4, 24.0), (8.6, 24.0),
            (4.6, 20.6), (4.6, 13.6),
        ]
        # Clean aligned head coords
        body = [
            (7.4, 9.8), (12.0, 8.8), (13.2, 4.4), (16.0, 2.5), (18.8, 3.2),
            (19.8, 5.1), (23.6, 5.3), (24.3, 6.2), (23.6, 7.2),
            (19.2, 7.2), (19.4, 8.4), (17.9, 9.5), (15.6, 9.6),
            (17.6, 12.6), (18.4, 16.8), (17.7, 21.8), (14.4, 24.0), (8.6, 24.0),
            (4.6, 20.6), (4.6, 13.6),
        ]
    else:
        body = [
            (7.8, 9.8), (13.6, 8.6), (14.8, 4.4), (17.6, 2.5), (20.4, 3.2),
            (21.4, 5.1), (25.2, 5.3), (25.9, 6.2), (25.2, 7.2),
            (20.8, 7.2), (21.0, 8.4), (19.6, 9.5), (16.8, 9.6),
            (19.0, 12.8), (19.6, 17.2), (19.4, 20.8), (16.8, 23.8), (9.4, 24.0),
            (4.8, 21.0), (4.6, 14.0),
        ]
    vc.fill_stroke(body, MAG_BGRA, tension=0.23)

    if throwing:
        # Sweeping yellow tunic across lower chest/belly + shoulder strap
        tunic_y = [
            (4.8, 17.4), (8.6, 16.4), (10.3, 10.6), (12.4, 9.5), (12.0, 14.2),
            (14.5, 16.8), (18.2, 16.9), (17.7, 21.6), (14.5, 23.8), (8.5, 23.9), (4.8, 20.7),
        ]
        vc.fill_stroke(tunic_y, YEL_BGRA, tension=0.23)
        # Arm reaching forward-down to throw yo-yo
        arm = [
            (9.8, 10.2), (14.0, 11.4), (18.4, 16.0), (22.8, 19.6),
            (23.1, 21.6), (20.4, 21.6), (16.4, 18.4), (12.2, 15.2), (8.8, 13.4),
        ]
        vc.fill_stroke(arm, MAG_BGRA, tension=0.22)
    else:
        # Iconic one-shoulder curved yellow singlet wrapping Trogg's chest & belly seamlessly!
        singlet = [
            (4.8, 18.4), (9.4, 17.4), (12.2, 13.5), (11.5, 9.5), (13.8, 9.1),
            (14.6, 13.8), (16.8, 16.2), (19.5, 16.7), (19.4, 20.8),
            (16.8, 23.8), (9.4, 24.0), (5.0, 21.2),
        ]
        vc.fill_stroke(singlet, YEL_BGRA, corners={3, 4}, tension=0.23)

        # Re-stroke clean chest outer arc on right so shoulder-to-singlet boundary meets smoothly
        vc.open_stroke([(16.8, 9.6), (19.0, 12.8), (19.6, 17.2), (19.4, 20.8), (16.8, 23.8)], tension=0.23)

        # Held Yo-Yo tucked under rear hand + crescent highlight (exact BIG_TROGG.png)
        yoyo = [(1.0, 21.8), (3.8, 20.5), (6.8, 21.8), (6.7, 25.4), (3.8, 26.4), (1.0, 25.2)]
        vc.fill_stroke(yoyo, BLK_BGRA, tension=0.26, stroke_w=0.45)
        yoyo_crescent = [(1.4, 23.8), (2.4, 21.6), (5.6, 21.6), (6.4, 22.3), (4.2, 22.5), (2.2, 24.4)]
        vc.fill_only(yoyo_crescent, YEL_BGRA, tension=0.24)

        # Smooth muscular bare back arm gripping top of Yo-yo
        arm = [
            (10.6, 9.9), (6.0, 10.6), (3.1, 13.6), (1.8, 17.8),
            (1.4, 20.2), (3.4, 21.0), (5.8, 20.4), (5.2, 18.2),
            (6.8, 14.2), (10.8, 12.8),
        ]
        vc.fill_stroke(arm, MAG_BGRA, tension=0.24)

    # Chin/jawline + mouth (open ink curve just like BIG_TROGG.png — no neck collar!)
    vc.open_stroke([(17.6 + sx, 8.0), (20.4 + sx, 7.9)], tension=0.1, stroke_w=0.55)
    vc.open_stroke([(15.2 + sx, 9.7), (19.6 + sx, 9.5), (21.0 + sx, 8.4)], tension=0.2, stroke_w=0.60)

    # Eye (yellow oval + sleek D-shaped pupil on right edge, matching BIG_TROGG.png!)
    eye = [(16.0 + sx, 5.1), (17.8 + sx, 3.6), (19.5 + sx, 5.1), (17.8 + sx, 6.7)]
    vc.fill_stroke(eye, YEL_BGRA, tension=0.28, stroke_w=0.48)
    pupil = [(18.4 + sx, 3.9), (19.4 + sx, 5.1), (18.4 + sx, 6.4), (18.1 + sx, 5.1)]
    vc.fill_only(pupil, BLK_BGRA, tension=0.26)

    # Sleek jet-black swept caveman hair tapering cleanly to a sharp back point (corner at idx 4)
    hair = [
        (20.6 + sx, 3.4), (18.9 + sx, 1.5), (15.3 + sx, 1.8), (11.5 + sx, 4.5),
        (8.0 + sx, 8.1), (11.8 + sx, 8.0), (14.4 + sx, 7.1),
        (15.9 + sx, 4.5), (18.1 + sx, 3.3),
    ]
    vc.fill_stroke(hair, BLK_BGRA, corners={4}, tension=0.23, stroke_w=0.40)


def draw_left_trogg(vc: VectorCanvas, leg_idx: int, throwing: bool = False):
    w = float(vc.w_bbc)  # 26 walk, 24 throw
    if throwing:
        # ThrowL ($3D) is exact horizontal mirror of ThrowR (matching $3D 8-bit silhouette cleanly!)
        vc_r = VectorCanvas(24, 34, pad_bbc=vc.pad_bbc)
        draw_right_trogg(vc_r, 3, throwing=True)
        vc.img = cv2.flip(vc_r.img, 1)
        return

    # WalkL ($38..$3B) — exact $09 Left-facing asymmetry (bare shoulder + bent arm + front strap peek + rear Yo-yo)
    for poly, crn, tens in right_walk_legs(leg_idx):
        mp = mirror_pts(poly, w)
        vc.fill_stroke(mp, MAG_BGRA, corners=crn, tension=tens)

    # Continuous left-facing head/neck/torso silhouette
    body = [
        (17.8, 9.8), (12.2, 8.8), (10.8, 4.4), (8.2, 2.5), (5.4, 3.2),
        (4.4, 5.1), (0.8, 5.3), (0.1, 6.2), (0.8, 7.2),
        (5.2, 7.2), (5.0, 8.4), (6.5, 9.5), (9.2, 9.6),
        (7.2, 12.8), (6.6, 17.2), (6.8, 20.8), (9.2, 23.8), (16.6, 24.0),
        (21.2, 20.8), (21.4, 14.0),
    ]
    vc.fill_stroke(body, MAG_BGRA, tension=0.23)

    # Yellow tunic belly + peeking front strap (hugs front chest curve cleanly just like $09)
    belly_tunic = [
        (6.7, 18.2), (12.8, 18.7), (21.2, 18.2), (21.0, 21.0),
        (16.4, 24.0), (9.2, 23.8), (6.7, 20.6),
    ]
    vc.fill_stroke(belly_tunic, YEL_BGRA, tension=0.23)
    front_strap = [(7.9, 11.4), (9.4, 12.2), (9.2, 15.6), (6.7, 15.8), (6.8, 13.0)]
    vc.fill_stroke(front_strap, YEL_BGRA, tension=0.22, stroke_w=0.45)
    vc.open_stroke([(9.2, 9.6), (7.2, 12.8), (6.6, 17.2), (6.8, 20.8)], tension=0.23)

    # Trailing black/yellow Yo-Yo tucked under rear hand
    yoyo = mirror_pts([(1.0, 21.8), (3.8, 20.5), (6.8, 21.8), (6.7, 25.4), (3.8, 26.4), (1.0, 25.2)], w)
    vc.fill_stroke(yoyo, BLK_BGRA, tension=0.26, stroke_w=0.45)
    yoyo_c = mirror_pts([(1.4, 23.8), (2.4, 21.6), (5.6, 21.6), (6.4, 22.3), (4.2, 22.5), (2.2, 24.4)], w)
    vc.fill_only(yoyo_c, YEL_BGRA, tension=0.24)

    rear_arm = mirror_pts([
        (10.6, 9.9), (6.0, 10.6), (3.1, 13.6), (1.8, 17.8),
        (1.4, 20.2), (3.4, 21.0), (5.8, 20.4), (5.2, 18.2),
        (6.8, 14.2), (10.8, 12.8),
    ], w)
    vc.fill_stroke(rear_arm, MAG_BGRA, tension=0.24)

    # Sleek bent foreground left arm sweeping forward across torso
    fg_arm = [
        (16.6, 12.0), (18.4, 14.8), (16.8, 17.8), (11.2, 17.5),
        (9.5, 15.7), (11.6, 14.7), (14.8, 15.5), (14.2, 12.6),
    ]
    vc.fill_stroke(fg_arm, MAG_BGRA, tension=0.23)

    # Open chin & mouth line
    vc.open_stroke([(8.4, 8.0), (5.4, 7.9)], tension=0.1, stroke_w=0.55)
    vc.open_stroke([(10.6, 9.7), (6.5, 9.5), (5.0, 8.4)], tension=0.2, stroke_w=0.60)

    # Left-facing yellow eye + sleek black pupil on left edge
    eye = mirror_pts([(16.0, 5.1), (17.8, 3.6), (19.5, 5.1), (17.8, 6.7)], w)
    vc.fill_stroke(eye, YEL_BGRA, tension=0.28, stroke_w=0.48)
    pupil = mirror_pts([(18.4, 3.9), (19.4, 5.1), (18.4, 6.4), (18.1, 5.1)], w)
    vc.fill_only(pupil, BLK_BGRA, tension=0.26)

    # Swept hair dome back-right
    hair = mirror_pts([
        (20.6, 3.4), (18.9, 1.5), (15.3, 1.8), (11.5, 4.5),
        (8.0, 8.1), (11.8, 8.0), (14.4, 7.1), (15.9, 4.5), (18.1, 3.3),
    ], w)
    vc.fill_stroke(hair, BLK_BGRA, corners={4}, tension=0.23, stroke_w=0.40)


def draw_climb_trogg(vc: VectorCanvas, frame_idx: int):
    """Exact hand-traced back-view climbing poses $13 (frame 0) and $14 (frame 1)."""
    w = 20.0
    l_straight = [(5.2, 23.0), (5.0, 28.4), (4.6, 33.2), (9.4, 33.2), (9.2, 28.0), (9.8, 23.0)]
    r_bent = [(10.6, 23.0), (11.6, 26.8), (12.4, 29.8), (15.0, 29.5), (15.0, 25.4), (14.2, 22.8)]
    if frame_idx == 1:
        l_leg, r_leg = mirror_pts(r_bent, w), mirror_pts(l_straight, w)
        l_crn, r_crn = set(), {2, 3}
    else:
        l_leg, r_leg = l_straight, r_bent
        l_crn, r_crn = {2, 3}, set()
    vc.fill_stroke(l_leg, MAG_BGRA, corners=l_crn, tension=0.22)
    vc.fill_stroke(r_leg, MAG_BGRA, corners=r_crn, tension=0.22)

    torso = [(5.5, 9.0), (14.5, 9.0), (15.2, 15.5), (14.6, 23.2), (10.0, 24.4), (5.4, 23.2), (4.8, 15.5)]
    vc.fill_stroke(torso, MAG_BGRA, tension=0.24)

    tunic = [
        (5.4, 15.4), (9.8, 13.8), (12.4, 8.8), (14.6, 9.0), (15.0, 15.5),
        (14.5, 23.0), (10.0, 24.3), (5.5, 23.0),
    ]
    if frame_idx == 1:
        tunic = mirror_pts(tunic, w)
    vc.fill_stroke(tunic, YEL_BGRA, tension=0.24)

    # Climbing arms reaching cleanly upward/sideways onto rungs
    arm_up = [(6.5, 10.6), (3.8, 6.2), (1.8, 7.6), (1.6, 11.4), (4.6, 14.8), (7.5, 13.4)]
    arm_dn = [(13.5, 10.6), (17.0, 11.2), (18.2, 14.2), (16.4, 16.4), (14.2, 15.0), (12.8, 12.8)]
    if frame_idx == 1:
        arm_l, arm_r = mirror_pts(arm_dn, w), mirror_pts(arm_up, w)
    else:
        arm_l, arm_r = arm_up, arm_dn
    vc.fill_stroke(arm_l, MAG_BGRA, tension=0.24)
    vc.fill_stroke(arm_r, MAG_BGRA, tension=0.24)

    # Shaggy jet-black caveman hair dome with swept nape contour
    hair = [
        (4.8, 7.8), (6.0, 2.6), (10.0, 1.3), (14.0, 2.6),
        (15.2, 7.8), (13.4, 9.6), (10.0, 9.8), (6.6, 9.6),
    ]
    vc.fill_stroke(hair, BLK_BGRA, tension=0.26, stroke_w=0.45)


def render_trogg_sprite(key: str) -> Image.Image:
    if key.startswith("troggWalkR"):
        vc = VectorCanvas(26, 34, pad_bbc=1)
        draw_right_trogg(vc, int(key[-1]), throwing=False)
        return vc.finish()
    if key.startswith("troggWalkL"):
        vc = VectorCanvas(26, 34, pad_bbc=1)
        draw_left_trogg(vc, int(key[-1]), throwing=False)
        return vc.finish()
    if key == "troggThrowR":
        vc = VectorCanvas(24, 34, pad_bbc=1)
        draw_right_trogg(vc, 3, throwing=True)
        return vc.finish()
    if key == "troggThrowL":
        vc = VectorCanvas(24, 34, pad_bbc=1)
        draw_left_trogg(vc, 3, throwing=True)
        return vc.finish()
    if key.startswith("troggClimb"):
        vc = VectorCanvas(20, 34, pad_bbc=1)
        draw_climb_trogg(vc, int(key[-1]))
        return vc.finish()
    raise ValueError(f"Unknown Trogg key: {key}")


def roundtrip_quantize_4x(hi_img: Image.Image) -> Image.Image:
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


def main() -> None:
    ram = bytearray(RAM_PATH.read_bytes())
    ext = SpriteExtractor(ram)
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    frames = [
        ("troggWalkR0", 0x34), ("troggWalkR1", 0x35), ("troggWalkR2", 0x36), ("troggWalkR3", 0x37),
        ("troggWalkL0", 0x38), ("troggWalkL1", 0x39), ("troggWalkL2", 0x3A), ("troggWalkL3", 0x3B),
        ("troggThrowR", 0x3C), ("troggThrowL", 0x3D), ("troggClimb0", 0x13), ("troggClimb1", 0x14),
    ]

    row_h, col_w, pad_l, groups, rows_per = 200, 180, 120, 2, 6
    sheet = Image.new("RGBA", ((pad_l + col_w * 3 + 20) * groups, 46 + rows_per * row_h), (24, 28, 36, 255))
    draw = ImageDraw.Draw(sheet)
    draw.text((14, 12), "Hand-Traced Trogg (BIG_TROGG.png Style) vs 1984 8-Bit vs 4x+4-Col Check", fill=(255, 255, 0, 255))

    sky = (0, 255, 255, 255)
    for idx, (key, sid) in enumerate(frames):
        hi = render_trogg_sprite(key)
        hi.save(OUT_DIR / f"{key}.png")
        orig = ext.render_sprite(sid, pad=1)
        rt = roundtrip_quantize_4x(hi)

        g_idx, r_idx = divmod(idx, rows_per)
        gx, gy = g_idx * (pad_l + col_w * 3 + 20), 46 + r_idx * row_h
        draw.text((gx + 10, gy + row_h // 2 - 6), key, fill=(235, 240, 248, 255))
        for ci, (im, nearest) in enumerate([(orig, True), (hi, False), (rt, True)]):
            bx = gx + pad_l + ci * col_w
            draw.rectangle([bx + 4, gy + 4, bx + col_w - 6, gy + row_h - 6], fill=sky, outline=(70, 82, 102, 255))
            sf = min((col_w - 16) / im.width, (row_h - 16) / im.height)
            tw, th = max(1, int(round(im.width * sf))), max(1, int(round(im.height * sf)))
            im_s = im.resize((tw, th), Image.Resampling.NEAREST if nearest else Image.Resampling.LANCZOS)
            sheet.paste(im_s, (bx + (col_w - tw) // 2, gy + (row_h - th) // 2), im_s)

    sheet.save(OUT_DIR / "trogg_comparison_sheet.png")
    print("Regenerated all 12 refined hand-traced Trogg sprites + sheet")


if __name__ == "__main__":
    main()
