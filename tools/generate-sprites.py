#!/usr/bin/env python3
"""Generate unified Factorio faux-45-degree assets for Compact Fluid Handling.

Architecture:
  - Canvas: 128x128 HR px @ scale = 0.5 (64 HR px/tile, tile bounds [32..96]).
  - Single identical bolted cast-iron vault plate footprint across ALL entities
    (GTU, UTU, UG Pump, UG Valve), centered at (CX, CY) = (64.0, 74.5) on the
    ground plane directly beneath Factorio's pipe-to-ground sockets:
      top face x in [34..94] (60 px), y in [53.0..96.0] (43 px), 6 px chamfer,
      plus 3 px south-facing 3D skirt down to y = 99.0.
  - Shared pit window (UTU, UG Pump, UG Valve):
      x in [45..83] (38 px), y in [61.5..87.5] (26 px), showing cropped real
      Factorio/Nullius/Reskins pipe or animated pump hardware sunken underground.
  - Strictly aligned faux-45-degree directional chevrons centered on the 4 rims
    of that shared plate across ALL entities:
      N: (64.0, 57.0)   S: (64.0, 92.0)   W: (40.0, 74.5)   E: (88.0, 74.5)
    Derived from a single 3D raised ground-plane chevron projected through
    Factorio's 45-degree orthographic camera (foreshortened Y = 0.707, visible
    3D south-facing thickness wall), clear of Alt-Mode fluid icons
    (scale = 0.28; UTU/FC: 10.5/64, GTU-N: 6.5/64, GTU-ESW: 13.5/64).
"""

import argparse
import os
import time
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
GFX = ROOT / "graphics"
ENTITY_DIR = GFX / "entity"
ICON_DIR = GFX / "icons"
TECH_DIR = GFX / "technology"

for d in (ENTITY_DIR, ICON_DIR, TECH_DIR):
    d.mkdir(parents=True, exist_ok=True)

TILE = 64.0
SQRT2 = float(np.sqrt(2.0))
INV_SQRT2 = 1.0 / SQRT2

# Measured Factorio pipe light direction & view geometry
_L_RAW = np.array([-0.46, -0.22, 0.86], dtype=np.float32)
LIGHT_DIR = _L_RAW / np.linalg.norm(_L_RAW)
VIEW_DIR = np.array([0.0, INV_SQRT2, INV_SQRT2], dtype=np.float32)
HALF_VEC = (LIGHT_DIR + VIEW_DIR) / np.linalg.norm(LIGHT_DIR + VIEW_DIR)

# Single identical plate / uniform chevron coordinates shared across ALL entities (GTU, UTU, Pump, Valve)
CX, CY = 64.0, 74.5
HATCH_HX, HATCH_HY = 31.5, 24.0      # x in [32.5..95.5], y in [50.5..98.5] (48px tall)
PLATE_CHAMFER = 6.0
SKIRT_H = 3.0                          # 3px south-facing 3D depth skirt down to y = 101.5
PIT_HX, PIT_HY = 19.0, 13.0           # x in [45..83], y in [61.5..87.5]
PIT_COVER_HX, PIT_COVER_HY = 22.5, 16.0  # x in [41.5..86.5], y in [58.5..90.5]
GTU_SOCKET_RX, GTU_SOCKET_RY = 26.0, 18.8  # faux-45-deg elliptical socket for 51x37 pipe-to-ground collar

ARROW_POS = {
    "n": (64.0, 58.0),
    "e": (86.0, 74.5),
    "s": (64.0, 91.0),
    "w": (42.0, 74.5),
}

BOLTS_SHARED = [
    (CX - 23.0, CY - 16.5),
    (CX + 23.0, CY - 16.5),
    (CX - 23.0, CY + 16.5),
    (CX + 23.0, CY + 16.5),
]


# ---------------------------------------------------------------------------
# Multi-scale Procedural Metallic Noise & Helper Utilities
# ---------------------------------------------------------------------------

def _make_noise_tile(size=256, octaves=(4, 8, 16, 32, 64), seed=101):
    rng = np.random.default_rng(seed)
    acc = np.zeros((size, size), dtype=np.float32)
    amp = 1.0
    amp_sum = 0.0
    for oct_res in octaves:
        g = rng.random((oct_res, oct_res), dtype=np.float32)
        gp = np.pad(g, ((0, 1), (0, 1)), mode="wrap")
        up = Image.fromarray((gp * 255.0).astype(np.uint8), mode="L").resize(
            (size + 1, size + 1), Image.Resampling.BICUBIC
        )
        arr = np.asarray(up, dtype=np.float32)[:size, :size] / 255.0
        acc += arr * amp
        amp_sum += amp
        amp *= 0.56
    return np.clip(acc / amp_sum, 0.0, 1.0)


_NOISE_COARSE = _make_noise_tile(256, octaves=(4, 8, 16), seed=411)
_NOISE_FINE = _make_noise_tile(256, octaves=(12, 24, 48), seed=823)
_NOISE_GRIT = _make_noise_tile(256, octaves=(24, 48, 96, 160), seed=1237)


def sample_noise(tile, u, v):
    h, w = tile.shape
    fx = np.mod(u * w, w)
    fy = np.mod(v * h, h)
    x0 = np.floor(fx).astype(np.int32)
    y0 = np.floor(fy).astype(np.int32)
    dx = fx - x0
    dy = fy - y0
    x1 = (x0 + 1) % w
    y1 = (y0 + 1) % h
    return (
        (tile[y0, x0] * (1.0 - dx) + tile[y0, x1] * dx) * (1.0 - dy)
        + (tile[y1, x0] * (1.0 - dx) + tile[y1, x1] * dx) * dy
    )


def save_downsampled(rgba_arr, path, target_size):
    img = Image.fromarray(np.clip(rgba_arr, 0, 255).astype(np.uint8), mode="RGBA")
    if img.size != (target_size, target_size):
        img = img.resize((target_size, target_size), Image.Resampling.LANCZOS)
    img.save(path, "PNG")


def alpha_over(dst, src):
    sa = src[..., 3:4] / 255.0
    da = dst[..., 3:4] / 255.0
    out_a = sa + da * (1.0 - sa)
    safe_a = np.maximum(out_a, 1e-6)
    out_rgb = (src[..., :3] * sa + dst[..., :3] * da * (1.0 - sa)) / safe_a
    out = np.zeros_like(dst)
    out[..., :3] = np.where(out_a > 1e-4, out_rgb, 0.0)
    out[..., 3:4] = out_a * 255.0
    return out


# ---------------------------------------------------------------------------
# 2D Signed Distance Primitives (used in 4x supersampled space for crispness)
# ---------------------------------------------------------------------------

def sd_chamfer_rect(px, py, cx, cy, hx, hy, ch):
    ax = np.abs(px - cx)
    ay = np.abs(py - cy)
    d_box = np.maximum(ax - hx, ay - hy)
    d_diag = ((ax - (hx - ch)) + (ay - hy)) * INV_SQRT2
    return np.maximum(d_box, d_diag)


def sd_rounded_rect(px, py, cx, cy, hx, hy, r):
    qx = np.abs(px - cx) - (hx - r)
    qy = np.abs(py - cy) - (hy - r)
    return np.hypot(np.maximum(qx, 0.0), np.maximum(qy, 0.0)) + np.minimum(np.maximum(qx, qy), 0.0) - r


def sd_polygon(px, py, pts):
    """Exact signed distance to a convex/concave 2D closed polygon (negative inside)."""
    n = len(pts)
    d2 = np.full_like(px, 1e12, dtype=np.float32)
    s = np.ones_like(px, dtype=np.float32)
    for i in range(n):
        ax, ay = pts[i]
        bx, by = pts[(i - 1) % n]
        ex, ey = bx - ax, by - ay
        wx, wy = px - ax, py - ay
        proj = np.clip((wx * ex + wy * ey) / (ex * ex + ey * ey + 1e-12), 0.0, 1.0)
        dx, dy = wx - ex * proj, wy - ey * proj
        d2 = np.minimum(d2, dx * dx + dy * dy)
        c0 = py >= ay
        c1 = py < by
        c2 = (ex * wy) > (ey * wx)
        flip = (c0 & c1 & c2) | ((~c0) & (~c1) & (~c2))
        s = np.where(flip, -s, s)
    return s * np.sqrt(d2)


def heightfield_normals(height, scale_px=1.0):
    gy, gx = np.gradient(height)
    nx = -gx * scale_px
    ny = -gy * scale_px
    nz = np.ones_like(height)
    ln = np.sqrt(nx * nx + ny * ny + nz * nz) + 1e-8
    return nx / ln, ny / ln, nz / ln


# ---------------------------------------------------------------------------
# Vault / Hatch Builders (GTU Baseplate + UTU/Pump/Valve Open Hatch)
# ---------------------------------------------------------------------------

def render_vault_layers(has_pit, ss=4, cx=CX, cy=CY, hx=HATCH_HX, hy=HATCH_HY, bolts=BOLTS_SHARED, scale_geom=1.0, closed_hatch=False):
    """Render vault shadow, pit floor, base, wear, glass, and trim in HR-aligned ss resolution."""
    res = int(round(128 * ss))
    yy, xx = np.mgrid[0:res, 0:res].astype(np.float32)
    px = (xx + 0.5) / ss
    py = (yy + 0.5) / ss

    hx = hx * scale_geom
    hy = hy * scale_geom
    ch = PLATE_CHAMFER * scale_geom
    sk = SKIRT_H * scale_geom
    phx = PIT_HX * scale_geom
    phy = PIT_HY * scale_geom

    # Outer deck top-face SDF & full footprint including 3px south skirt
    d_top = sd_chamfer_rect(px, py, cx, cy, hx, hy, ch)
    d_sk = sd_chamfer_rect(px, py, cx, cy + sk, hx, hy, ch)
    d_outer = np.minimum(d_top, d_sk)

    # Pit opening SDF (centered at cx, cy)
    d_pit = sd_rounded_rect(px, py, cx, cy, phx, phy, 2.0 * scale_geom) if has_pit else np.full_like(px, 1e6)

    # Plate metal mask
    if has_pit:
        d_metal = np.maximum(d_outer, -d_pit)
    else:
        d_metal = d_outer

    # Soft ground shadow aligned with light (-0.46, -0.22, 0.86)
    sh_dx, sh_dy = 4.2 * scale_geom, 4.0 * scale_geom
    d_sh = sd_chamfer_rect(px - sh_dx, py - sh_dy, cx, cy + 0.5 * sk, hx + 0.6, hy + 0.6, ch)
    sh_alpha = np.clip(1.0 - d_sh / (3.2 * scale_geom), 0.0, 1.0)
    sh_alpha = (sh_alpha ** 1.65) * 0.62
    # Clear directly underneath solid opaque exterior pixels except soft fringe
    sh_alpha = np.where(d_outer < -0.5, 0.0, sh_alpha)
    shadow = np.zeros((res, res, 4), dtype=np.float32)
    shadow[..., 3] = np.clip(sh_alpha * 255.0, 0.0, 255.0)

    # 3D bevel heightfield for rolled-steel vault plate
    z = np.zeros_like(px)
    # Top deck plateau height
    z_plateau = np.where(d_top <= 0.0, 3.2 * scale_geom, 0.0)
    # Outer 2.0px chamfer bevel tapering cleanly into deck & south skirt
    outer_bevel = np.clip(-d_top / (1.8 * scale_geom), 0.0, 1.0)
    z_top = np.where(d_top <= 0.0, 1.8 * scale_geom + 1.4 * scale_geom * outer_bevel, 0.0)
    # South skirt sloped side wall
    in_skirt = (d_top > 0.0) & (d_sk <= 0.0)
    sk_t = np.clip((cy + hy + sk - py) / (sk + 0.6), 0.0, 1.0)
    z_skirt = np.where(in_skirt, 1.6 * scale_geom * sk_t, 0.0)
    z = np.maximum(z_top, z_skirt)

    if has_pit:
        # 2.5px dark inner pit rim chamfer around pit aperture
        pit_bevel = np.clip(d_pit / (2.4 * scale_geom), 0.0, 1.0)
        z = np.where(d_pit > 0.0, z * (0.55 + 0.45 * pit_bevel), 0.0)
    elif closed_hatch:
        # Solid UTU inspection cover: crisp recessed bolted deck panel without pipe-saddle depression
        d_cradle = sd_rounded_rect(px, py, cx, cy, phx + 1.5 * scale_geom, phy + 1.5 * scale_geom, 2.5 * scale_geom)
        cradle_t = np.clip(-d_cradle / (1.4 * scale_geom), 0.0, 1.0)
        z -= 0.70 * scale_geom * cradle_t
    else:
        # GTU faux-45-degree elliptical socket matching vanilla pipe-to-ground ground flange (51x37 px)
        r_ell = np.hypot((px - cx) / (GTU_SOCKET_RX * scale_geom), (py - cy) / (GTU_SOCKET_RY * scale_geom))
        d_socket = (r_ell - 1.0) * (22.0 * scale_geom)
        socket_t = np.clip(-d_socket / (1.8 * scale_geom), 0.0, 1.0)
        z -= 1.15 * scale_geom * socket_t

    # Triplanar-style noise sampling in world tile coords
    u = (px - cx) / TILE + 0.5
    v = (py - cy) * SQRT2 / TILE + 0.5
    n_coarse = sample_noise(_NOISE_COARSE, u * 0.72, v * 0.72)
    n_fine = sample_noise(_NOISE_FINE, u * 1.45, v * 1.45)
    n_grit = sample_noise(_NOISE_GRIT, u * 2.1, v * 2.1)

    # Subtle micro-relief bump from brushed steel texture
    z_bumped = z + (n_fine - 0.5) * 0.09 + (n_grit - 0.5) * 0.05
    nx, ny, nz = heightfield_normals(z_bumped, scale_px=1.05 * ss)
    # Noticeable dark vertical side-wall normal for the south skirt
    ny = np.where(in_skirt, np.maximum(ny, 0.72), ny)
    nz = np.where(in_skirt, np.minimum(nz, 0.55), nz)
    ln = np.sqrt(nx * nx + ny * ny + nz * nz) + 1e-8
    nx, ny, nz = nx / ln, ny / ln, nz / ln

    ndotl = np.clip(nx * LIGHT_DIR[0] + ny * LIGHT_DIR[1] + nz * LIGHT_DIR[2], 0.0, 1.0)
    ndoth = np.clip(nx * HALF_VEC[0] + ny * HALF_VEC[1] + nz * HALF_VEC[2], 0.0, 1.0)

    # Ambient occlusion: dark perimeter crevice, outer/inner rim edges, and GTU central pipe cradle shadow
    ao = np.ones_like(px)
    ao *= np.clip(0.68 + 0.32 * (-d_outer / 2.2), 0.52, 1.0)
    if has_pit:
        # Dark interior rim bevel where metal dips into the pit
        ao *= np.where((d_pit > 0.0) & (d_pit < 2.2 * scale_geom), 0.62 + 0.38 * (d_pit / (2.2 * scale_geom)), 1.0)
    elif closed_hatch:
        # Closed UTU inspection plate: crisp perimeter seam without circular pipe-saddle shadow
        seam = np.exp(-((np.abs(d_cradle) / (0.65 * scale_geom)) ** 2))
        ao *= (1.0 - 0.38 * seam)
        ao *= np.where(d_cradle < 0.0, 0.90, 1.0)
    else:
        # GTU elliptical socket AO shadow underneath pipe-to-ground collar + recessed seat lip seam
        ao *= np.clip(0.38 + 0.62 * r_ell, 0.38, 1.0)
        seam = np.exp(-((np.abs(d_socket) / (0.65 * scale_geom)) ** 2))
        ao *= (1.0 - 0.38 * seam)
    ao *= np.where(in_skirt, 0.46 + 0.25 * sk_t, 1.0)

    # Specular modulated by metal grit (matched to vanilla Factorio luminance range p5=24, p50=88, p95=205)
    rough = 0.28 + 0.42 * n_grit
    spec = ((ndoth ** (28.0 - 16.0 * rough)) * 0.48 + (ndoth ** 6.0) * 0.14) * (0.65 + 0.55 * n_grit)
    base_lum = (0.14 + 0.54 * ndotl) * ao * (0.86 + 0.28 * n_fine) + spec * ao * 0.52
    # Crisp 1px top-left edge catchlight bevel
    top_left_catch = np.exp(-((np.abs(d_top + 1.0 * scale_geom) / (0.65 * scale_geom)) ** 2)) * np.clip(-(nx + ny) * 0.7 + 0.25, 0.0, 1.0)
    base_lum += top_left_catch * 0.22
    base_lum = np.clip(base_lum * 228.0 + 14.0, 20.0, 232.0)

    cov_metal = np.clip(0.5 - d_metal * 1.15, 0.0, 1.0)
    base_rgba = np.zeros((res, res, 4), dtype=np.float32)
    # Neutral steel-silver base so Lua `plate_tint` produces authentic Factorio tones
    base_rgba[..., 0] = base_lum * 0.99
    base_rgba[..., 1] = base_lum * 0.99
    base_rgba[..., 2] = base_lum * 0.96
    base_rgba[..., 3] = cov_metal * 255.0

    # Weathering, rust patina, crevice grime & machined steel perimeter bolts (`*-wear.png`)
    wear = np.zeros((res, res, 4), dtype=np.float32)
    rust_mottle = np.clip((n_coarse * 0.65 + n_fine * 0.35 - 0.48) * 2.15, 0.0, 0.62)
    rust_crevice = np.clip((0.86 - ao) * 1.45, 0.0, 0.72)
    rust_a = np.clip(np.maximum(rust_mottle * (0.6 + 0.4 * n_grit), rust_crevice * (0.45 + 0.55 * n_coarse)), 0.0, 0.65)
    grime_a = np.clip((0.72 - ao) * 1.55, 0.0, 0.76)

    # Compose rust + grime on metal frame
    wr = np.zeros_like(px)
    wg = np.zeros_like(px)
    wb = np.zeros_like(px)
    wa = np.zeros_like(px)

    def add_wear_layer(sr, sg, sb, sa):
        nonlocal wr, wg, wb, wa
        wr = sr * sa + wr * (1.0 - sa)
        wg = sg * sa + wg * (1.0 - sa)
        wb = sb * sa + wb * (1.0 - sa)
        wa = sa + wa * (1.0 - sa)

    add_wear_layer(106.0, 58.0, 22.0, rust_a * cov_metal)
    add_wear_layer(18.0, 17.0, 15.0, grime_a * cov_metal)

    # Machined steel hex/domed bolts (8 around perimeter, with dark socket & warm rust halo)
    for bx_raw, by_raw in bolts:
        bx = cx + (bx_raw - cx) * scale_geom
        by = cy + (by_raw - cy) * scale_geom
        br = np.hypot(px - bx, (py - by) * SQRT2)
        d_bolt = br - 1.55 * scale_geom
        # Rust/oil ring around bolt socket
        halo = np.exp(-(((br - 2.1 * scale_geom) / (1.0 * scale_geom)) ** 2)) * 0.62
        add_wear_layer(88.0, 48.0, 18.0, halo * cov_metal)
        # Dark recessed socket border
        sock = np.clip(1.0 - np.abs(d_bolt) / (0.65 * scale_geom), 0.0, 1.0)
        add_wear_layer(22.0, 20.0, 18.0, sock * 0.90)
        # Lit domed metallic bolt head
        in_b = np.clip(0.5 - d_bolt * 1.4, 0.0, 1.0)
        dome_nx = (px - bx) / (1.7 * scale_geom)
        dome_ny = ((py - by) * SQRT2) / (1.7 * scale_geom)
        dome_nz = np.sqrt(np.maximum(0.05, 1.0 - dome_nx * dome_nx - dome_ny * dome_ny))
        bl = np.clip(dome_nx * LIGHT_DIR[0] + dome_ny * LIGHT_DIR[1] + dome_nz * LIGHT_DIR[2], 0.15, 1.0)
        bh = np.clip(dome_nx * HALF_VEC[0] + dome_ny * HALF_VEC[1] + dome_nz * HALF_VEC[2], 0.0, 1.0) ** 18.0
        bm = np.clip(45.0 + 165.0 * bl + 110.0 * bh, 25.0, 240.0)
        add_wear_layer(bm, bm * 0.98, bm * 0.91, in_b)

    if has_pit:
        # Dark pit inner shadow cast onto cropped pipe/pump inside pit aperture (`d_pit <= 0`)
        in_pit = np.clip(0.5 - d_pit * 1.15, 0.0, 1.0)
        # Top + left inner overhang drop shadow (3.8 px top, 3.2 px left)
        d_top_sh = py - (cy - phy)
        d_left_sh = px - (cx - phx)
        pit_sh = np.maximum(
            np.clip(1.0 - d_top_sh / (4.5 * scale_geom), 0.0, 1.0),
            np.clip(1.0 - d_left_sh / (3.8 * scale_geom), 0.0, 1.0) * 0.85,
        )
        # Subtle inner vignette around all 4 pit walls
        wall_vign = np.clip(1.0 - (-d_pit) / (2.5 * scale_geom), 0.0, 1.0) * 0.55
        pit_shadow_a = np.maximum(pit_sh * 0.56, wall_vign * 0.82) * in_pit
        add_wear_layer(10.0, 11.0, 12.0, pit_shadow_a)

        # Crisp dark beveled pit edge rim around `[cx+-phx, cy+-phy]`
        rim_mask = np.clip(1.0 - np.abs(d_pit) / (0.8 * scale_geom), 0.0, 1.0)
        bottom_right_lip = np.where((px > cx - phx + 2) & ((py > cy + phy - 1.2) | (px > cx + phx - 1.2)), 1.0, 0.0)
        add_wear_layer(30.0, 29.0, 26.0, rim_mask * (1.0 - bottom_right_lip) * 0.75)
        add_wear_layer(175.0, 170.0, 155.0, rim_mask * bottom_right_lip * 0.42)

    safe_wa = np.maximum(wa, 1e-5)
    wear[..., 0] = np.where(wa > 1e-4, wr / safe_wa, 0.0)
    wear[..., 1] = np.where(wa > 1e-4, wg / safe_wa, 0.0)
    wear[..., 2] = np.where(wa > 1e-4, wb / safe_wa, 0.0)
    wear[..., 3] = np.clip(wa * 255.0, 0.0, 255.0)

    # Pit floor & scratched glass & subtle corner tier trim (`hatch-pit`, `hatch-glass`, `hatch-trim`)
    pit_bg = np.zeros((res, res, 4), dtype=np.float32)
    glass = np.zeros((res, res, 4), dtype=np.float32)
    if has_pit:
        d_pit_fill = sd_rounded_rect(px, py, cx, cy, phx + 1.8 * scale_geom, phy + 1.8 * scale_geom, 2.0 * scale_geom)
        in_fill = np.clip(0.5 - d_pit_fill * 1.15, 0.0, 1.0)
        grate = 0.85 + 0.15 * np.sin((px + py * 0.4) * (1.4 / scale_geom))
        trench_lum = np.clip((18.0 + 16.0 * grate * (0.7 + 0.6 * n_fine)) * (0.75 + 0.25 * n_coarse), 12.0, 46.0)
        pit_bg[..., 0] = trench_lum * 0.96
        pit_bg[..., 1] = trench_lum * 1.00
        pit_bg[..., 2] = trench_lum * 1.04
        pit_bg[..., 3] = in_fill * 255.0

        in_pit = np.clip(0.5 - d_pit * 1.15, 0.0, 1.0)
        diag1 = np.exp(-(((px - cx) * 0.68 + (py - cy) + 8.0 * scale_geom) / (3.2 * scale_geom)) ** 2)
        diag2 = np.exp(-(((px - cx) * 0.68 + (py - cy) - 7.5 * scale_geom) / (1.8 * scale_geom)) ** 2)
        glint = np.clip(diag1 * 0.14 + diag2 * 0.10 + (n_grit - 0.5) * 0.03, 0.0, 0.20)
        glass[..., 0] = 205.0
        glass[..., 1] = 225.0
        glass[..., 2] = 235.0
        glass[..., 3] = glint * in_pit * 255.0

    # Sleek corner accent brackets (`hatch-trim`) sitting cleanly on chamfered corners away from bolts/arrows
    trim = np.zeros((res, res, 4), dtype=np.float32)
    ax = np.abs(px - cx)
    ay = np.abs(py - cy)
    # 4 corner trim bars on the chamfered flats
    on_chamfer = ((ax + ay) > (hx + hy - ch * 1.48)) & ((ax + ay) < (hx + hy - ch * 0.98)) & (d_top < -0.9 * scale_geom)
    # Keep strictly away from bolts and arrow centers
    trim_mask = on_chamfer.astype(np.float32) * cov_metal * (0.78 + 0.22 * ndotl)
    trim[..., 0] = 225.0
    trim[..., 1] = 225.0
    trim[..., 2] = 225.0
    trim[..., 3] = np.clip(trim_mask * 240.0, 0.0, 240.0)

    out = {
        "shadow": shadow,
        "pit": pit_bg,
        "base": base_rgba,
        "wear": wear,
        "glass": glass,
        "trim": trim,
    }

    if has_pit:
        d_cov_outer = sd_rounded_rect(px, py, cx, cy, PIT_COVER_HX * scale_geom, PIT_COVER_HY * scale_geom, 2.5 * scale_geom)
        d_cov_metal = np.maximum(d_cov_outer, -d_pit)
        cov_cover = np.clip(0.5 - d_cov_metal * 1.15, 0.0, 1.0)
        in_pit = np.clip(0.5 - d_pit * 1.15, 0.0, 1.0)

        cov_base = base_rgba.copy()
        cov_base[..., 3] = cov_cover * 255.0

        cov_wear = wear.copy()
        cov_wear[..., 3] = np.minimum(wear[..., 3], np.maximum(cov_cover, in_pit) * 255.0)

        out["cover_base"] = cov_base
        out["cover_wear"] = cov_wear
    elif closed_hatch:
        d_center = sd_rounded_rect(px, py, cx, cy, (phx + 1.5) * scale_geom, (phy + 1.5) * scale_geom, 2.5 * scale_geom)
        cov_center = np.clip(0.5 - d_center * 1.15, 0.0, 1.0)

        c_base = base_rgba.copy()
        c_base[..., 3] = cov_center * 255.0

        c_wear = wear.copy()
        c_wear[..., 3] = np.minimum(wear[..., 3], cov_center * 255.0)

        out["center_base"] = c_base
        out["center_wear"] = c_wear

    return out


# ---------------------------------------------------------------------------
# Faux-45-Degree Projected 3D Chevrons & Stop-Bars (4x supersampled)
# ---------------------------------------------------------------------------

def _chevron_ground_poly(cx, cy, point_dir, scale=1.0, extra_offset=0.0):
    """Build exact Factorio faux-45-degree projected chevron polygon in screen coordinates.

    In horizontal ground coords `(v = pointing axis, u = lateral wing axis)`:
      tip = +5.0 * s, wings = (-3.4 * s, +-7.8 * s), notch = -0.9 * s.
    Then orthographic 45-deg camera scales Y by `INV_SQRT2`:
      - Pointing N or S: width = 15.6*s, height = 8.4 * 0.707 * s = 5.94*s (wide & foreshortened)
      - Pointing E or W: width = 8.4*s, height = 15.6 * 0.707 * s = 11.03*s (narrower & taller)
    Returns `(top_poly_pts, thick_z_scr)` where `thick_z_scr` is vertical drop for 3D south edge.
    """
    tip = 5.0 * scale
    wing_b = -3.4 * scale
    notch = -0.9 * scale
    wing_w = 7.8 * scale

    # Center visual bounds slightly upward to account for 3D south thickness extrusion (~1.6px)
    z_drop = 1.7 * scale
    yc = cy - 0.45 * z_drop

    # Local vertices in (u, v): center around mean of tip & wing_b = +0.8*s so geometric box centers cleanly
    v_mid = 0.5 * (tip + wing_b)
    tip -= v_mid
    wing_b -= v_mid
    notch -= v_mid

    if point_dir == "n":
        pts = [
            (cx, yc - tip * INV_SQRT2 - extra_offset),
            (cx + wing_w, yc - wing_b * INV_SQRT2 - extra_offset),
            (cx, yc - notch * INV_SQRT2 - extra_offset),
            (cx - wing_w, yc - wing_b * INV_SQRT2 - extra_offset),
        ]
    elif point_dir == "s":
        pts = [
            (cx, yc + tip * INV_SQRT2 + extra_offset),
            (cx - wing_w, yc + wing_b * INV_SQRT2 + extra_offset),
            (cx, yc + notch * INV_SQRT2 + extra_offset),
            (cx + wing_w, yc + wing_b * INV_SQRT2 + extra_offset),
        ]
    elif point_dir == "e":
        pts = [
            (cx + tip + extra_offset, yc),
            (cx + wing_b + extra_offset, yc + wing_w * INV_SQRT2),
            (cx + notch + extra_offset, yc),
            (cx + wing_b + extra_offset, yc - wing_w * INV_SQRT2),
        ]
    else:  # "w"
        pts = [
            (cx - tip - extra_offset, yc),
            (cx - wing_b - extra_offset, yc - wing_w * INV_SQRT2),
            (cx - notch - extra_offset, yc),
            (cx - wing_b - extra_offset, yc + wing_w * INV_SQRT2),
        ]
    return pts, z_drop


def _stopbar_poly(cx, cy, point_dir, scale=1.0, offset=3.2):
    """Perpendicular check-valve stop bar strictly inside hatch rim ahead of chevron tip."""
    z_drop = 1.4 * scale
    yc = cy - 0.45 * z_drop
    if point_dir in ("n", "s"):
        hw = 7.2 * scale
        hh = 0.95 * scale
        off = -offset * scale if point_dir == "n" else offset * scale
        cy_b = yc + off
        return [(cx - hw, cy_b - hh), (cx + hw, cy_b - hh), (cx + hw, cy_b + hh), (cx - hw, cy_b + hh)], z_drop
    else:
        hw = 0.95 * scale
        hh = 5.2 * scale
        off = offset * scale if point_dir == "e" else -offset * scale
        cx_b = cx + off
        return [(cx_b - hw, yc - hh), (cx_b + hw, yc - hh), (cx_b + hw, yc + hh), (cx_b - hw, yc + hh)], z_drop


def render_chevron_pair(shapes, ss=4):
    """Render `(frame_rgba, fill_rgba)` at `128*ss` for a list of `((pts, z_drop))` elements.

    Each element draws:
      - Dark cast-iron beveled socket bezel in `frame_rgba` (untinted, crisp dark rim + outer catchlight)
      - 3D raised chevron top face + darker south-facing 3D thickness skirt in `fill_rgba` (tinted `arrow_tint`)
    """
    res = int(round(128 * ss))
    yy, xx = np.mgrid[0:res, 0:res].astype(np.float32)
    px = (xx + 0.5) / ss
    py = (yy + 0.5) / ss

    d_top_all = np.full_like(px, 1e6)
    d_bot_all = np.full_like(px, 1e6)
    for pts, z_drop in shapes:
        d_t = sd_polygon(px, py, pts)
        # Extruded south-facing bottom edge in Y (+z_drop)
        pts_bot = [(x, y + z_drop) for (x, y) in pts]
        d_b = sd_polygon(px, py, pts_bot)
        # Union across sweep step for smooth 3D side wall
        pts_mid = [(x, y + 0.5 * z_drop) for (x, y) in pts]
        d_m = sd_polygon(px, py, pts_mid)
        d_shape = np.minimum(d_t, np.minimum(d_m, d_b))
        d_top_all = np.minimum(d_top_all, d_t)
        d_bot_all = np.minimum(d_bot_all, d_shape)

    # Tight crisp dark outline / drop-shadow around chevron icon (no chunky mounting box)
    frame = np.zeros((res, res, 4), dtype=np.float32)
    d_outline = d_bot_all - 1.15
    in_outline = np.clip(0.5 - d_outline * 1.35, 0.0, 1.0)
    frame[..., 0] = 18.0
    frame[..., 1] = 17.0
    frame[..., 2] = 15.0
    frame[..., 3] = in_outline * 235.0

    # Fill chevron (neutral bright top face + darkened 3D south thickness wall so tint stays vivid)
    in_top = np.clip(0.5 - d_top_all * 1.35, 0.0, 1.0)
    in_wall = np.clip(0.5 - d_bot_all * 1.35, 0.0, 1.0) * (1.0 - in_top)

    # Top face subtly shaded from top-left bright highlight to bottom-right midtone
    bevel = np.clip(-d_top_all / 1.4, 0.0, 1.0)
    top_lum = np.clip(218.0 + 34.0 * bevel - (px + py - 127.0) * 0.14, 190.0, 252.0)
    wall_lum = 104.0  # dark 3D vertical front/bottom thickness wall

    cov_fill = np.clip(in_top + in_wall, 0.0, 1.0)
    safe_cov = np.maximum(cov_fill, 1e-5)
    fill_lum = (top_lum * in_top + wall_lum * in_wall) / safe_cov

    fill = np.zeros((res, res, 4), dtype=np.float32)
    fill[..., 0] = fill_lum
    fill[..., 1] = fill_lum * 0.99
    fill[..., 2] = fill_lum * 0.96
    fill[..., 3] = cov_fill * 255.0

    return frame, fill


# ---------------------------------------------------------------------------
# Compact Valve Check-Gate (sits inside center of straight pipe in pit)
# ---------------------------------------------------------------------------

def render_valve_gate(orient, ss=4, cx=CX, cy=CY):
    """Machined brass/iron check-valve flange + top bonnet cap across straight pipe in pit."""
    res = int(round(128 * ss))
    yy, xx = np.mgrid[0:res, 0:res].astype(np.float32)
    px = (xx + 0.5) / ss
    py = (yy + 0.5) / ss

    if orient == "ns":
        hx, hy = 15.0, 4.0
    else:
        hx, hy = 4.0, 12.0
    d_bar = sd_rounded_rect(px, py, cx, cy - 0.5, hx, hy, 1.2)
    d_sk = sd_rounded_rect(px, py, cx, cy + 1.3, hx, hy, 1.2)
    d_flange = np.minimum(d_bar, d_sk)
    r_cap = np.hypot(px - cx, (py - (cy - 1.5)) * SQRT2) - 4.8

    u = (px - cx) / TILE + 0.5
    v = (py - cy) * SQRT2 / TILE + 0.5
    n_fine = sample_noise(_NOISE_FINE, u * 2.0, v * 2.0)

    z = np.clip(-d_bar / 1.5, 0.0, 1.0) * 1.4
    z = np.where((d_bar > 0) & (d_sk <= 0), 0.5, z)
    cap_t = np.clip(-r_cap / 2.2, 0.0, 1.0)
    z = np.where(r_cap <= 0, np.maximum(z, 1.6 + 1.2 * cap_t), z)

    nx, ny, nz = heightfield_normals(z, scale_px=1.1 * ss)
    ndotl = np.clip(nx * LIGHT_DIR[0] + ny * LIGHT_DIR[1] + nz * LIGHT_DIR[2], 0.12, 1.0)
    ndoth = np.clip(nx * HALF_VEC[0] + ny * HALF_VEC[1] + nz * HALF_VEC[2], 0.0, 1.0)

    cov = np.clip(0.5 - np.minimum(d_flange, r_cap) * 1.3, 0.0, 1.0)
    in_cap = np.clip(0.5 - r_cap * 1.3, 0.0, 1.0)
    lum = (55.0 + 130.0 * ndotl + (ndoth ** 20.0) * 80.0) * (0.86 + 0.24 * n_fine)

    out = np.zeros((res, res, 4), dtype=np.float32)
    # Dark wrought iron collar + warm machined bronze check bonnet
    out[..., 0] = np.clip(lum * (0.72 * (1 - in_cap) + 1.05 * in_cap), 18, 240)
    out[..., 1] = np.clip(lum * (0.70 * (1 - in_cap) + 0.80 * in_cap), 16, 205)
    out[..., 2] = np.clip(lum * (0.66 * (1 - in_cap) + 0.42 * in_cap), 14, 150)
    out[..., 3] = cov * 255.0
    return out


# ---------------------------------------------------------------------------
# Generate All Entity Assets
# ---------------------------------------------------------------------------

def clean_old_entity_pngs():
    removed = 0
    for p in ENTITY_DIR.glob("*.png"):
        p.unlink()
        removed += 1
    if removed:
        print(f"Cleaned {removed} old entity PNGs from {ENTITY_DIR.relative_to(ROOT)}")


def gen_all_entities():
    target = 128
    ss = 4

    # 1. Identical shared GTU baseplate (`gtu-plate-{shadow,base,wear}.png`)
    t0 = time.time()
    gp = render_vault_layers(has_pit=False, ss=ss, cy=CY, hy=HATCH_HY, bolts=BOLTS_SHARED)
    save_downsampled(gp["shadow"], ENTITY_DIR / "gtu-plate-shadow.png", target)
    save_downsampled(gp["base"],   ENTITY_DIR / "gtu-plate-base.png", target)
    save_downsampled(gp["wear"],   ENTITY_DIR / "gtu-plate-wear.png", target)
    print(f"  gtu-plate done ({time.time() - t0:.2f}s)")

    # 2. Identical shared recessed floor hatch (`hatch-{shadow,pit,frame-base,frame-wear,glass,trim}`)
    t0 = time.time()
    hp = render_vault_layers(has_pit=True, ss=ss, cy=CY, hy=HATCH_HY, bolts=BOLTS_SHARED)
    save_downsampled(hp["shadow"], ENTITY_DIR / "hatch-shadow.png", target)
    save_downsampled(hp["pit"],    ENTITY_DIR / "hatch-pit.png", target)
    save_downsampled(hp["base"],   ENTITY_DIR / "hatch-frame-base.png", target)
    save_downsampled(hp["wear"],   ENTITY_DIR / "hatch-frame-wear.png", target)
    save_downsampled(hp["glass"],  ENTITY_DIR / "hatch-glass.png", target)
    save_downsampled(hp["trim"],   ENTITY_DIR / "hatch-trim.png", target)

    # 2b. Identical solid closed UTU inspection plate for 0-connection state (`utu-closed-{shadow,base,wear,trim}`)
    cp = render_vault_layers(has_pit=False, ss=ss, cy=CY, hy=HATCH_HY, bolts=BOLTS_SHARED, closed_hatch=True)
    save_downsampled(cp["shadow"], ENTITY_DIR / "utu-closed-shadow.png", target)
    save_downsampled(cp["base"],   ENTITY_DIR / "utu-closed-base.png", target)
    save_downsampled(cp["wear"],   ENTITY_DIR / "utu-closed-wear.png", target)
    save_downsampled(cp["trim"],   ENTITY_DIR / "utu-closed-trim.png", target)
    print(f"  hatch & utu-closed done ({time.time() - t0:.2f}s)")

    # 3. Single uniform cardinal underground chevrons (`arrow-frame-{n,e,s,w}`, `arrow-{n,e,s,w}`)
    t0 = time.time()
    for d in ("n", "e", "s", "w"):
        ax, ay = ARROW_POS[d]
        frame, fill = render_chevron_pair([_chevron_ground_poly(ax, ay, d, scale=0.94)], ss=ss)
        save_downsampled(frame, ENTITY_DIR / f"arrow-frame-{d}.png", target)
        save_downsampled(fill,  ENTITY_DIR / f"arrow-{d}.png", target)

    # 4. In-line flow arrows for UG Pump (`flow-frame-{n,e,s,w}`, `flow-arrow-{n,e,s,w}`)
    flow_slots = {
        "n": ("s", "n"),
        "s": ("n", "s"),
        "e": ("w", "e"),
        "w": ("e", "w"),
    }
    for d, (in_slot, out_slot) in flow_slots.items():
        shapes = [
            _chevron_ground_poly(*ARROW_POS[in_slot], d, scale=0.92),
            _chevron_ground_poly(*ARROW_POS[out_slot], d, scale=0.92),
        ]
        frame, fill = render_chevron_pair(shapes, ss=ss)
        save_downsampled(frame, ENTITY_DIR / f"flow-frame-{d}.png", target)
        save_downsampled(fill,  ENTITY_DIR / f"flow-arrow-{d}.png", target)

    # 5. In-line check-valve arrows (`valve-frame-{n,e,s,w}`, `valve-arrow-{n,e,s,w}`) & gates
    for d, (in_slot, out_slot) in flow_slots.items():
        # Pull outlet chevron toward pit rim so BOTH chevron and stop-bar fit strictly inside [34..94]x[53.0..96.0]
        ox, oy = ARROW_POS[out_slot]
        shapes = [
            _chevron_ground_poly(*ARROW_POS[in_slot], d, scale=0.90),
            _chevron_ground_poly(ox, oy, d, scale=0.74, extra_offset=-1.6),
            _stopbar_poly(ox, oy, d, scale=0.78, offset=1.95),
        ]
        frame, fill = render_chevron_pair(shapes, ss=ss)
        save_downsampled(frame, ENTITY_DIR / f"valve-frame-{d}.png", target)
        save_downsampled(fill,  ENTITY_DIR / f"valve-arrow-{d}.png", target)

    for orient in ("ns", "ew"):
        save_downsampled(render_valve_gate(orient, ss=ss), ENTITY_DIR / f"valve-gate-{orient}.png", target)

    # 6. Inner pit cover layers (`pit-cover-{base,wear}`) & closed UTU center panel (`utu-closed-center-{base,wear}`)
    save_downsampled(hp["cover_base"], ENTITY_DIR / "pit-cover-base.png", target)
    save_downsampled(hp["cover_wear"], ENTITY_DIR / "pit-cover-wear.png", target)
    save_downsampled(cp["center_base"], ENTITY_DIR / "utu-closed-center-base.png", target)
    save_downsampled(cp["center_wear"], ENTITY_DIR / "utu-closed-center-wear.png", target)

    print(f"  arrows, flow, valve, & pit-cover layers done ({time.time() - t0:.2f}s)")


# ---------------------------------------------------------------------------
# Matching 64x64 Icons & 256x256 Technology Icon
# ---------------------------------------------------------------------------

def _render_icon_base_plate(has_pit, ss=4, cx=32.0, cy=32.0, sc=0.92):
    """64x64 icon vault plate reusing exact vault shader at icon coordinates."""
    res = int(round(64 * ss))
    yy, xx = np.mgrid[0:res, 0:res].astype(np.float32)
    px = (xx + 0.5) / ss
    py = (yy + 0.5) / ss

    hx, hy, ch, sk = 26.0 * sc, 22.0 * sc, 5.5 * sc, 2.8 * sc
    phx, phy = 16.5 * sc, 13.0 * sc

    d_top = sd_chamfer_rect(px, py, cx, cy, hx, hy, ch)
    d_sk = sd_chamfer_rect(px, py, cx, cy + sk, hx, hy, ch)
    d_outer = np.minimum(d_top, d_sk)
    d_pit = sd_rounded_rect(px, py, cx, cy, phx, phy, 2.0 * sc) if has_pit else np.full_like(px, 1e6)
    d_metal = np.maximum(d_outer, -d_pit) if has_pit else d_outer

    u = (px - cx) / 56.0 + 0.5
    v = (py - cy) * SQRT2 / 56.0 + 0.5
    n_fine = sample_noise(_NOISE_FINE, u * 1.4, v * 1.4)
    n_coarse = sample_noise(_NOISE_COARSE, u * 0.8, v * 0.8)

    in_sk = (d_top > 0) & (d_sk <= 0)
    z = np.where(d_top <= 0, 1.5 + 1.3 * np.clip(-d_top / 1.8, 0.0, 1.0), 0.0)
    z = np.where(in_sk, 1.3 * np.clip((cy + hy + sk - py) / (sk + 0.5), 0.0, 1.0), z)
    if has_pit:
        z = np.where(d_pit > 0, z * (0.55 + 0.45 * np.clip(d_pit / 2.2, 0.0, 1.0)), 0.0)
    nx, ny, nz = heightfield_normals(z, scale_px=1.0 * ss)
    ny = np.where(in_sk, np.maximum(ny, 0.72), ny)
    ln = np.sqrt(nx * nx + ny * ny + nz * nz) + 1e-8
    nx, ny, nz = nx / ln, ny / ln, nz / ln

    ndotl = np.clip(nx * LIGHT_DIR[0] + ny * LIGHT_DIR[1] + nz * LIGHT_DIR[2], 0.1, 1.0)
    ndoth = np.clip(nx * HALF_VEC[0] + ny * HALF_VEC[1] + nz * HALF_VEC[2], 0.0, 1.0)
    lum = np.clip((0.18 + 0.54 * ndotl + (ndoth ** 18.0) * 0.25) * (0.88 + 0.24 * n_fine) * 230.0 + 18.0, 22, 232)
    lum = np.where(in_sk, lum * 0.48, lum)

    cov = np.clip(0.5 - d_metal * 1.25, 0.0, 1.0)
    base = np.zeros((res, res, 4), dtype=np.float32)
    base[..., :3] = lum[..., None]
    base[..., 3] = cov * 255.0

    # Rim wear + 4 bolts + pit trench
    wear = np.zeros((res, res, 4), dtype=np.float32)
    rust = np.clip((n_coarse - 0.50) * 1.8, 0.0, 0.52) * cov
    wear[..., 0] = 104.0
    wear[..., 1] = 56.0
    wear[..., 2] = 22.0
    wear[..., 3] = rust * 255.0

    if has_pit:
        in_pit = np.clip(0.5 - d_pit * 1.2, 0.0, 1.0)
        pit_c = np.zeros((res, res, 4), dtype=np.float32)
        pit_c[..., 0], pit_c[..., 1], pit_c[..., 2] = 20.0, 22.0, 25.0
        pit_c[..., 3] = in_pit * 245.0
        wear = alpha_over(wear, pit_c)

    # Trim at chamfer corners
    trim = np.zeros((res, res, 4), dtype=np.float32)
    ax, ay = np.abs(px - cx), np.abs(py - cy)
    on_c = ((ax + ay) > (hx + hy - ch * 1.48)) & ((ax + ay) < (hx + hy - ch * 0.92)) & (d_top < -0.7)
    trim[..., :3] = 225.0
    trim[..., 3] = on_c.astype(np.float32) * cov * 240.0

    return px, py, base, trim, wear


def gen_icons():
    data_dir = os.environ.get(
        "FACTORIO_DATA_DIR",
        str(Path.home() / ".local/share/Steam/steamapps/common/Factorio/data"),
    )
    ptg_path = Path(data_dir) / "base/graphics/entity/pipe-to-ground/pipe-to-ground-right.png"
    pipe_path = Path(data_dir) / "base/graphics/entity/pipe/pipe-cross.png"
    pipe_v_path = Path(data_dir) / "base/graphics/entity/pipe/pipe-straight-vertical.png"

    # GTU icon (64x64): bolted plate + cropped native PTG elbow + crisp E/S chevrons
    _, _, g_base, g_trim, g_wear = _render_icon_base_plate(has_pit=False, ss=4, sc=0.94)
    if ptg_path.exists():
        ptg = Image.open(ptg_path).convert("RGBA").crop((28, 28, 100, 100)).resize((42, 42), Image.Resampling.LANCZOS)
        ptg_canv = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
        ptg_canv.alpha_composite(ptg, (9, 8))
        g_wear = alpha_over(
            g_wear,
            np.asarray(ptg_canv.resize((256, 256), Image.Resampling.BILINEAR), dtype=np.float32),
        )
    # 128-coord arrows map at 0.5x onto 64x64 icon space (`cx=64->32`, `cy=64->32`)
    g_arr_shapes = [
        _chevron_ground_poly(100.0, 64.0, "e", scale=1.65),
        _chevron_ground_poly(64.0, 96.0, "s", scale=1.65),
    ]
    fr_g, fl_g = render_chevron_pair(g_arr_shapes, ss=2)
    g_wear = alpha_over(g_wear, fr_g)
    save_downsampled(g_base, ICON_DIR / "gtu-base.png", 64)
    save_downsampled(g_trim, ICON_DIR / "gtu-trim.png", 64)
    save_downsampled(g_wear, ICON_DIR / "gtu-wear.png", 64)
    save_downsampled(fl_g,   ICON_DIR / "gtu-arrows.png", 64)

    # UTU icon (64x64): bolted pit + miniature pipe-cross + 4 aligned N/E/S/W chevrons
    _, _, u_base, u_trim, u_wear = _render_icon_base_plate(has_pit=True, ss=4, sc=0.94)
    if pipe_path.exists():
        pc = Image.open(pipe_path).convert("RGBA").crop((34, 34, 94, 94)).resize((120, 112), Image.Resampling.LANCZOS)
        pit_layer = Image.new("RGBA", (256, 256), (0, 0, 0, 0))
        pit_layer.alpha_composite(pc, (68, 72))
        u_wear = alpha_over(u_wear, np.asarray(pit_layer, dtype=np.float32))
    u_shapes = [
        _chevron_ground_poly(64.0, 28.0, "n", scale=1.45),
        _chevron_ground_poly(100.0, 64.0, "e", scale=1.45),
        _chevron_ground_poly(64.0, 100.0, "s", scale=1.45),
        _chevron_ground_poly(28.0, 64.0, "w", scale=1.45),
    ]
    fr_u, fl_u = render_chevron_pair(u_shapes, ss=2)
    u_wear = alpha_over(u_wear, fr_u)
    save_downsampled(u_base, ICON_DIR / "utu-base.png", 64)
    save_downsampled(u_trim, ICON_DIR / "utu-trim.png", 64)
    save_downsampled(u_wear, ICON_DIR / "utu-wear.png", 64)
    save_downsampled(fl_u,   ICON_DIR / "utu-arrows.png", 64)

    # UG Pump icon (64x64): bolted pit + miniature pump + N/N flow chevrons
    _, _, p_base, _, p_wear = _render_icon_base_plate(has_pit=True, ss=4, sc=0.94)
    pump_f0_path = Path(data_dir) / "base/graphics/entity/pump/pump-north.png"
    if pump_f0_path.exists():
        pf0 = Image.open(pump_f0_path).convert("RGBA").crop((0, 0, 103, 164)).resize((76, 120), Image.Resampling.LANCZOS)
        p_canv = Image.new("RGBA", (256, 256), (0, 0, 0, 0))
        p_canv.alpha_composite(pf0, (104, 68))
        p_wear = alpha_over(p_wear, np.asarray(p_canv, dtype=np.float32))
    p_shapes = [
        _chevron_ground_poly(64.0, 99.0, "n", scale=1.40),
        _chevron_ground_poly(64.0, 29.0, "n", scale=1.40),
    ]
    fr_p, fl_p = render_chevron_pair(p_shapes, ss=2)
    p_wear = alpha_over(p_wear, fr_p)
    save_downsampled(p_base, ICON_DIR / "pump-base.png", 64)
    save_downsampled(fl_p,   ICON_DIR / "pump-trim.png", 64)
    save_downsampled(p_wear, ICON_DIR / "pump-wear.png", 64)

    # UG Valve icon (64x64): bolted pit + vertical pipe + brass check gate + N check arrow
    _, _, v_base, _, v_wear = _render_icon_base_plate(has_pit=True, ss=4, sc=0.94)
    if pipe_v_path.exists():
        pv = Image.open(pipe_v_path).convert("RGBA").crop((34, 34, 94, 94)).resize((120, 112), Image.Resampling.LANCZOS)
        v_canv = Image.new("RGBA", (256, 256), (0, 0, 0, 0))
        v_canv.alpha_composite(pv, (68, 72))
        v_wear = alpha_over(v_wear, np.asarray(v_canv, dtype=np.float32))
    gate_ns = np.asarray(
        Image.fromarray(render_valve_gate("ns", ss=2, cx=64.0, cy=64.0).astype(np.uint8)).resize((256, 256), Image.Resampling.LANCZOS),
        dtype=np.float32,
    )
    v_wear = alpha_over(v_wear, gate_ns)
    v_shapes = [
        _chevron_ground_poly(64.0, 99.0, "n", scale=1.35),
        _chevron_ground_poly(64.0, 29.0, "n", scale=1.22, extra_offset=-2.6),
        _stopbar_poly(64.0, 29.0, "n", scale=1.30, offset=3.2),
    ]
    fr_v, fl_v = render_chevron_pair(v_shapes, ss=2)
    v_wear = alpha_over(v_wear, fr_v)
    save_downsampled(v_base, ICON_DIR / "valve-base.png", 64)
    save_downsampled(fl_v,   ICON_DIR / "valve-trim.png", 64)
    save_downsampled(v_wear, ICON_DIR / "valve-wear.png", 64)


def gen_tech_icon():
    """256x256 technology icon featuring cohesive GTU + dotted underground flow + UTU."""
    # Compose clean 256x256 showcase from actual generated entity sprites + dashed underground trace
    g_base = Image.open(ENTITY_DIR / "gtu-plate-base.png").convert("RGBA")
    g_wear = Image.open(ENTITY_DIR / "gtu-plate-wear.png").convert("RGBA")
    g_sh   = Image.open(ENTITY_DIR / "gtu-plate-shadow.png").convert("RGBA")

    h_sh   = Image.open(ENTITY_DIR / "hatch-shadow.png").convert("RGBA")
    h_pit  = Image.open(ENTITY_DIR / "hatch-pit.png").convert("RGBA")
    h_base = Image.open(ENTITY_DIR / "hatch-frame-base.png").convert("RGBA")
    h_trim = Image.open(ENTITY_DIR / "hatch-trim.png").convert("RGBA")
    h_wear = Image.open(ENTITY_DIR / "hatch-frame-wear.png").convert("RGBA")

    data_dir = os.environ.get(
        "FACTORIO_DATA_DIR",
        str(Path.home() / ".local/share/Steam/steamapps/common/Factorio/data"),
    )
    ptg_r = Path(data_dir) / "base/graphics/entity/pipe-to-ground/pipe-to-ground-right.png"
    pipe_x = Path(data_dir) / "base/graphics/entity/pipe/pipe-cross.png"

    base_out = Image.new("RGBA", (256, 256), (0, 0, 0, 0))
    trim_out = Image.new("RGBA", (256, 256), (0, 0, 0, 0))
    wear_out = Image.new("RGBA", (256, 256), (0, 0, 0, 0))
    arr_out  = Image.new("RGBA", (256, 256), (0, 0, 0, 0))

    # Left: GTU centered at (64, 118) at 1.45x; Right: UTU centered at (192, 118) at 1.45x
    def paste_scaled(dst, im, cx, cy, sc=1.45):
        nw, nh = int(round(im.width * sc)), int(round(im.height * sc))
        rim = im.resize((nw, nh), Image.Resampling.LANCZOS)
        dst.alpha_composite(rim, (int(round(cx - nw / 2)), int(round(cy - nh / 2))))

    gtu_cy = 118 + round(3.5 * 1.45)
    paste_scaled(base_out, g_base, 64, gtu_cy)
    paste_scaled(wear_out, g_sh, 64, gtu_cy)
    paste_scaled(wear_out, g_wear, 64, gtu_cy)
    if ptg_r.exists():
        paste_scaled(wear_out, Image.open(ptg_r).convert("RGBA"), 64, 118)

    paste_scaled(base_out, h_base, 192, 118)
    paste_scaled(trim_out, h_trim, 192, 118)
    paste_scaled(wear_out, h_sh, 192, 118)
    paste_scaled(wear_out, h_pit, 192, 118)
    if pipe_x.exists():
        pc = Image.open(pipe_x).convert("RGBA").crop((37, 40, 91, 84))
        nw, nh = int(round(54 * 0.44 * 2 * 1.45)), int(round(44 * 0.44 * 2 * 1.45))
        wear_out.alpha_composite(pc.resize((nw, nh), Image.Resampling.LANCZOS), (int(round(192 - nw / 2)), int(round(133 - nh / 2))))
    paste_scaled(wear_out, h_wear, 192, 118)

    # Arrows on GTU (E pointing toward UTU) and UTU (N, E, S, W) + dashed link at plate CY y=74.5 (~133)
    for d in ("e",):
        paste_scaled(wear_out, Image.open(ENTITY_DIR / f"arrow-frame-{d}.png").convert("RGBA"), 64, gtu_cy)
        paste_scaled(arr_out,  Image.open(ENTITY_DIR / f"arrow-{d}.png").convert("RGBA"), 64, gtu_cy)
    for d in ("n", "e", "s", "w"):
        paste_scaled(wear_out, Image.open(ENTITY_DIR / f"arrow-frame-{d}.png").convert("RGBA"), 192, 118)
        paste_scaled(arr_out,  Image.open(ENTITY_DIR / f"arrow-{d}.png").convert("RGBA"), 192, 118)

    da = ImageDraw.Draw(arr_out)
    for x0 in (119, 129, 139):
        da.rectangle([x0 - 3, 130, x0 + 3, 135], fill=(240, 240, 232, 240))

    base_out.save(TECH_DIR / "cfh-tech-base.png", "PNG")
    trim_out.save(TECH_DIR / "cfh-tech-trim.png", "PNG")
    wear_out.save(TECH_DIR / "cfh-tech-wear.png", "PNG")
    arr_out.save(TECH_DIR / "cfh-tech-arrows.png", "PNG")


def _resolve_factorio_data_dir():
    env = os.environ.get("FACTORIO_DATA_DIR")
    if env:
        return Path(env)
    ws_data = ROOT.parent.parent / "runtime" / "current" / "data"
    if ws_data.exists():
        return ws_data
    return Path.home() / ".local/share/Steam/steamapps/common/Factorio/data"


def _tint_rgba(im, rgb, alpha_scale=1.0):
    """Multiply RGB channels of an RGBA PIL Image (matching Factorio tinting)."""
    arr = np.asarray(im.convert("RGBA"), dtype=np.float32)
    arr[..., 0] = np.clip(arr[..., 0] * rgb[0], 0.0, 255.0)
    arr[..., 1] = np.clip(arr[..., 1] * rgb[1], 0.0, 255.0)
    arr[..., 2] = np.clip(arr[..., 2] * rgb[2], 0.0, 255.0)
    if alpha_scale != 1.0:
        arr[..., 3] = np.clip(arr[..., 3] * alpha_scale, 0.0, 255.0)
    return Image.fromarray(arr.astype(np.uint8), mode="RGBA")


def _load_fluid_icon(path):
    """Load a Factorio mipmapped fluid icon and extract its crisp 64x64 top level."""
    im = Image.open(path)
    if im.mode == "LA":
        im = im.convert("RGBA")
    else:
        im = im.convert("RGBA")
    if im.width >= 64 and im.height >= 64:
        im = im.crop((0, 0, 64, 64))
    return im


def gen_thumbnail():
    """Generate a high-legibility 288x288 mod portal thumbnail (2x SS -> Lanczos)."""
    OUT_SIZE = 288
    SS = 2
    S = OUT_SIZE * SS  # 576x576 working canvas
    TILE_PX = S // 3   # 192 px per tile (96 px at 288x288)
    ENT_SC = 2.10      # ~67x52 px plate at 288x288, bold with generous dash & border breathing room

    data_dir = _resolve_factorio_data_dir()
    base_gfx = data_dir / "base" / "graphics"

    # 1. Background: darkened Factorio refined concrete with crisp 3x3 tile seams
    concrete_path = base_gfx / "terrain" / "concrete" / "refined-concrete.png"
    if concrete_path.exists():
        c_sheet = Image.open(concrete_path).convert("RGB")
        # Crop a clean 288x288 patch of tiles, upscale smoothly to 576x576
        patch = c_sheet.crop((0, 0, 288, 288)).resize((S, S), Image.Resampling.BICUBIC)
        bg_arr = np.asarray(patch, dtype=np.float32)
        # Cool dark slate toning so warm amber & cyan connectors pop strongly
        bg_arr[..., 0] = np.clip(bg_arr[..., 0] * 0.40 + 4.0, 0.0, 255.0)
        bg_arr[..., 1] = np.clip(bg_arr[..., 1] * 0.43 + 6.0, 0.0, 255.0)
        bg_arr[..., 2] = np.clip(bg_arr[..., 2] * 0.48 + 10.0, 0.0, 255.0)
        canvas = Image.fromarray(bg_arr.astype(np.uint8), mode="RGB").convert("RGBA")
    else:
        canvas = Image.new("RGBA", (S, S), (38, 43, 50, 255))

    # Subtle radial vignette to focus attention on the center crossing
    yy, xx = np.mgrid[0:S, 0:S].astype(np.float32)
    nx = (xx - S * 0.5) / (S * 0.5)
    ny = (yy - S * 0.5) / (S * 0.5)
    r2 = np.clip(nx * nx + ny * ny, 0.0, 2.0)
    vig = np.clip(1.06 - 0.24 * r2, 0.68, 1.04)
    c_arr = np.asarray(canvas, dtype=np.float32)
    c_arr[..., :3] = np.clip(c_arr[..., :3] * vig[..., None], 0.0, 255.0)
    canvas = Image.fromarray(c_arr.astype(np.uint8), mode="RGBA")

    # Crisp 3x3 tile grid seams so 1x1 connector footprint is unmistakable
    grid_layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    gd = ImageDraw.Draw(grid_layer)
    for k in (1, 2):
        pos = k * TILE_PX
        gd.line([(pos, 0), (pos, S)], fill=(12, 16, 20, 150), width=4)
        gd.line([(pos + 2, 0), (pos + 2, S)], fill=(110, 125, 145, 55), width=2)
        gd.line([(0, pos), (S, pos)], fill=(12, 16, 20, 150), width=4)
        gd.line([(0, pos + 2), (S, pos + 2)], fill=(110, 125, 145, 55), width=2)
    canvas = Image.alpha_composite(canvas, grid_layer)

    # Tile center helper (cols 0..2, rows 0..2), nudged slightly inward for clean border margins
    def tile_center(col, row):
        xs = (TILE_PX * 0.54, TILE_PX * 1.50, TILE_PX * 2.46)
        ys = (TILE_PX * 0.58, TILE_PX * 1.52, TILE_PX * 2.44)
        return (xs[col], ys[row])

    # Load CFH entity layers
    g_sh   = Image.open(ENTITY_DIR / "gtu-plate-shadow.png").convert("RGBA")
    g_base = Image.open(ENTITY_DIR / "gtu-plate-base.png").convert("RGBA")
    g_wear = Image.open(ENTITY_DIR / "gtu-plate-wear.png").convert("RGBA")

    h_sh   = Image.open(ENTITY_DIR / "hatch-shadow.png").convert("RGBA")
    h_pit  = Image.open(ENTITY_DIR / "hatch-pit.png").convert("RGBA")
    h_base = Image.open(ENTITY_DIR / "hatch-frame-base.png").convert("RGBA")
    h_wear = Image.open(ENTITY_DIR / "hatch-frame-wear.png").convert("RGBA")
    h_trim = Image.open(ENTITY_DIR / "hatch-trim.png").convert("RGBA")

    arrow_frames = {
        d: Image.open(ENTITY_DIR / f"arrow-frame-{d}.png").convert("RGBA")
        for d in ("n", "e", "s", "w")
    }
    arrows = {
        d: Image.open(ENTITY_DIR / f"arrow-{d}.png").convert("RGBA")
        for d in ("n", "e", "s", "w")
    }

    # Tier tint palettes from compat/packs/vanilla.lua (slightly boosted arrow glow for thumb pop)
    T1 = {
        "plate": (0.74, 0.75, 0.69),
        "trim":  (0.92, 0.56, 0.20),
        "arrow": (1.00, 0.85, 0.28),
        "pipe":  None,
        "pit":   (0.86, 0.88, 0.90),
        "dash":  (255, 206, 62),
        "glow":  (255, 168, 30),
    }
    T2 = {
        "plate": (0.46, 0.57, 0.72),
        "trim":  (0.20, 0.80, 0.98),
        "arrow": (0.44, 0.97, 1.00),
        "pipe":  (0.68, 0.80, 0.98),
        "pit":   (0.62, 0.74, 0.92),
        "dash":  (74, 234, 255),
        "glow":  (24, 180, 235),
    }

    # Helper to paste a 128x128 entity sprite so its plate center (CX, CY) lands on (cx, cy)
    def paste_entity_layer(dst, im, cx, cy, sc=ENT_SC, dx_hr=0.0, dy_hr=0.0):
        nw = int(round(im.width * sc))
        nh = int(round(im.height * sc))
        rim = im.resize((nw, nh), Image.Resampling.LANCZOS)
        ox = int(round(cx - (CX - dx_hr) * sc))
        oy = int(round(cy - (CY - dy_hr) * sc))
        dst.alpha_composite(rim, (ox, oy))

    # 2. Glowing dashed underground connection traces (drawn beneath plates)
    def draw_dashed_link(glow_dst, line_dst, p0, p1, color_rgb, glow_rgb, dash_len=20, gap_len=14, width=9):
        x0, y0 = p0
        x1, y1 = p1
        dx, dy = x1 - x0, y1 - y0
        dist = float(np.hypot(dx, dy))
        if dist < 1e-3:
            return
        ux, uy = dx / dist, dy / dist
        gdraw = ImageDraw.Draw(glow_dst)
        ldraw = ImageDraw.Draw(line_dst)
        t = 0.0
        while t < dist:
            t_end = min(t + dash_len, dist)
            a = (x0 + ux * t, y0 + uy * t)
            b = (x0 + ux * t_end, y0 + uy * t_end)
            # Soft wide glow
            gdraw.line([a, b], fill=glow_rgb + (120,), width=width + 10)
            # Dark crisp backing outline for readability over concrete & crossings
            ldraw.line([a, b], fill=(10, 14, 18, 235), width=width + 6)
            # Solid clean core dash (no thin split highlight stripe)
            ldraw.line([a, b], fill=color_rgb + (255,), width=width)
            t += dash_len + gap_len

    glow_layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    dash_layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))

    c00 = tile_center(0, 0)
    c10 = tile_center(1, 0)
    c20 = tile_center(2, 0)
    c01 = tile_center(0, 1)
    c21 = tile_center(2, 1)
    c12 = tile_center(1, 2)
    c22 = tile_center(2, 2)

    # Cyan network underneath (with an intentional underpass gap at the amber X-crossing)
    draw_dashed_link(glow_layer, dash_layer, (c01[0] + 56, c01[1]), (c10[0] - 20, c01[1]), T2["dash"], T2["glow"], dash_len=19, gap_len=13, width=9)
    draw_dashed_link(glow_layer, dash_layer, (c10[0] + 20, c01[1]), (c21[0] - 56, c21[1]), T2["dash"], T2["glow"], dash_len=19, gap_len=13, width=9)
    draw_dashed_link(glow_layer, dash_layer, (c21[0], c21[1] + 40), (c22[0], c22[1] - 40), T2["dash"], T2["glow"], dash_len=19, gap_len=13, width=9)

    # Amber network on top (passing straight across the center tile without mixing)
    draw_dashed_link(glow_layer, dash_layer, (c00[0] + 58, c10[1]), (c10[0] - 58, c10[1]), T1["dash"], T1["glow"], dash_len=18, gap_len=12, width=9)
    draw_dashed_link(glow_layer, dash_layer, (c10[0] + 58, c10[1]), (c20[0] - 58, c10[1]), T1["dash"], T1["glow"], dash_len=18, gap_len=12, width=9)
    draw_dashed_link(glow_layer, dash_layer, (c10[0], c10[1] + 40), (c12[0], c12[1] - 40), T1["dash"], T1["glow"], dash_len=19, gap_len=13, width=9)

    glow_layer = glow_layer.filter(ImageFilter.GaussianBlur(radius=6.0))
    canvas = Image.alpha_composite(canvas, glow_layer)
    canvas = Image.alpha_composite(canvas, dash_layer)

    # 3. Surface pipe stubs entering/leaving outer edges behind edge GTUs
    pipe_h_path = base_gfx / "entity" / "pipe" / "pipe-straight-horizontal.png"
    pipe_v_path = base_gfx / "entity" / "pipe" / "pipe-straight-vertical.png"
    pipe_h_img = Image.open(pipe_h_path).convert("RGBA") if pipe_h_path.exists() else None
    pipe_v_img = Image.open(pipe_v_path).convert("RGBA") if pipe_v_path.exists() else None

    # GTU plate shift in HR px (exact match to shared.GTU_PLATE_SHIFT)
    GTU_SHIFT_Y = {"n": -4.0, "e": 3.5, "s": 2.5, "w": 3.5}
    PTG_FILE = {
        "n": "pipe-to-ground-up.png",
        "e": "pipe-to-ground-right.png",
        "s": "pipe-to-ground-down.png",
        "w": "pipe-to-ground-left.png",
    }

    def draw_pipe_stub(col, row, side, tier):
        cx, cy = tile_center(col, row)
        if side in ("w", "e") and pipe_h_img is not None:
            im = _tint_rgba(pipe_h_img, tier["pipe"]) if tier["pipe"] else pipe_h_img
            off = -64.0 if side == "w" else 64.0
            paste_entity_layer(canvas, im, cx, cy, dx_hr=off, dy_hr=-GTU_SHIFT_Y[side])
        elif side == "s" and pipe_v_img is not None:
            im = _tint_rgba(pipe_v_img, tier["pipe"]) if tier["pipe"] else pipe_v_img
            paste_entity_layer(canvas, im, cx, cy, dx_hr=0.0, dy_hr=64.0 - GTU_SHIFT_Y["s"])

    def draw_gtu(col, row, facing, arrow_dirs, tier):
        cx, cy = tile_center(col, row)
        pdy = GTU_SHIFT_Y[facing]
        # Plate sits at tile center (cx, cy); source pipe-to-ground shifts by -pdy
        paste_entity_layer(canvas, g_sh, cx, cy)
        paste_entity_layer(canvas, _tint_rgba(g_base, tier["plate"]), cx, cy)
        paste_entity_layer(canvas, g_wear, cx, cy)
        ptg_path = base_gfx / "entity" / "pipe-to-ground" / PTG_FILE[facing]
        if ptg_path.exists():
            ptg = Image.open(ptg_path).convert("RGBA")
            if tier["pipe"]:
                ptg = _tint_rgba(ptg, tier["pipe"])
            paste_entity_layer(canvas, ptg, cx, cy, dy_hr=-pdy)
        for d in arrow_dirs:
            paste_entity_layer(canvas, arrow_frames[d], cx, cy)
            paste_entity_layer(canvas, _tint_rgba(arrows[d], tier["arrow"]), cx, cy)

    def draw_utu(col, row, pipe_file, arrow_dirs, tier):
        cx, cy = tile_center(col, row)
        paste_entity_layer(canvas, h_sh, cx, cy)
        paste_entity_layer(canvas, h_pit, cx, cy)
        pipe_path = base_gfx / "entity" / "pipe" / pipe_file
        if pipe_path.exists():
            # Match sprites.lua pit crop (37, 40, 91, 84) scaled by 0.44 @ (64, 74.5)
            pc = Image.open(pipe_path).convert("RGBA").crop((37, 40, 91, 84))
            pc = _tint_rgba(pc, tier["pit"])
            nw = int(round(54 * 0.44 * 2 * ENT_SC))
            nh = int(round(44 * 0.44 * 2 * ENT_SC))
            pcr = pc.resize((nw, nh), Image.Resampling.LANCZOS)
            canvas.alpha_composite(pcr, (int(round(cx - nw * 0.5)), int(round(cy - nh * 0.5))))
        paste_entity_layer(canvas, _tint_rgba(h_base, tier["plate"]), cx, cy)
        paste_entity_layer(canvas, h_wear, cx, cy)
        paste_entity_layer(canvas, _tint_rgba(h_trim, tier["trim"]), cx, cy)
        for d in arrow_dirs:
            paste_entity_layer(canvas, arrow_frames[d], cx, cy)
            paste_entity_layer(canvas, _tint_rgba(arrows[d], tier["arrow"]), cx, cy)

    # Render back-to-front (row 0, row 1, row 2) for natural 45-degree occlusion
    # Row 0: T1 Amber network (GTU-W -- UTU T-junction -- GTU-E)
    draw_pipe_stub(0, 0, "w", T1)
    draw_pipe_stub(2, 0, "e", T1)
    draw_gtu(0, 0, "w", ("e",), T1)
    draw_utu(1, 0, "pipe-t-down.png", ("w", "e", "s"), T1)
    draw_gtu(2, 0, "e", ("w",), T1)

    # Row 1: T2 Cyan network (GTU-W -- [passes under amber!] -- UTU Corner W+S)
    draw_pipe_stub(0, 1, "w", T2)
    draw_gtu(0, 1, "w", ("e",), T2)
    draw_utu(2, 1, "pipe-corner-down-left.png", ("w", "s"), T2)

    # Row 2: T1 GTU-S (col 1) and T2 GTU-S (col 2); (0, 2) stays open walkable concrete.
    # South vertical pipe stubs render AFTER GTUs to match Factorio's 45-deg occlusion order.
    draw_gtu(1, 2, "s", ("n",), T1)
    draw_gtu(2, 2, "s", ("n",), T2)
    draw_pipe_stub(1, 2, "s", T1)
    draw_pipe_stub(2, 2, "s", T2)

    # 4. Authentic vanilla Alt-mode fluid icons (no circles/rings, subtle silhouette shadow)
    def draw_fluid_icon(icon_path, cx, cy, size=56):
        if not icon_path.exists():
            return
        icon = _load_fluid_icon(icon_path).resize((size, size), Image.Resampling.LANCZOS)
        # Soft dark drop shadow from the icon's own alpha silhouette
        alpha = icon.split()[3]
        shadow = Image.new("RGBA", (size, size), (0, 0, 0, 0))
        shadow.paste((0, 0, 0, 165), (0, 0), mask=alpha)
        pad = 8
        sh_canv = Image.new("RGBA", (size + pad * 2, size + pad * 2), (0, 0, 0, 0))
        sh_canv.alpha_composite(shadow, (pad, pad + 3))
        sh_canv = sh_canv.filter(ImageFilter.GaussianBlur(radius=2.5))
        canvas.alpha_composite(sh_canv, (int(round(cx - size * 0.5 - pad)), int(round(cy - size * 0.5 - pad))))
        canvas.alpha_composite(icon, (int(round(cx - size * 0.5)), int(round(cy - size * 0.5))))

    fluid_dir = base_gfx / "icons" / "fluid"
    # Centered Alt-mode fluid icons on bottom GTUs, clear of north chevrons
    draw_fluid_icon(fluid_dir / "heavy-oil.png", c12[0], c12[1] + 18, size=56)
    draw_fluid_icon(fluid_dir / "water.png",     c22[0], c22[1] + 18, size=56)

    # 5. Subtle dark industrial outer border bevel (reads crisply on both light & dark themes)
    border = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    brd = ImageDraw.Draw(border)
    brd.rectangle([0, 0, S - 1, S - 1], outline=(16, 20, 26, 255), width=6)
    brd.rectangle([4, 4, S - 5, S - 5], outline=(98, 112, 128, 130), width=2)
    canvas = Image.alpha_composite(canvas, border)

    out_path = ROOT / "thumbnail.png"
    thumb = canvas.resize((OUT_SIZE, OUT_SIZE), Image.Resampling.LANCZOS)
    thumb.save(out_path, "PNG")
    print(f"Generated {out_path} ({thumb.size[0]}x{thumb.size[1]} PNG)")


def main():
    parser = argparse.ArgumentParser(description="Generate Compact Fluid Handling sprites and thumbnail.")
    parser.add_argument(
        "--thumbnail-only",
        action="store_true",
        help="Only regenerate root thumbnail.png without touching graphics/ assets.",
    )
    args = parser.parse_args()

    t0 = time.time()
    if args.thumbnail_only:
        gen_thumbnail()
        print(f"Done in {time.time() - t0:.1f}s.")
        return

    clean_old_entity_pngs()
    print("Rendering unified Factorio-native vault plates, hatches & aligned faux-45 chevrons...")
    gen_all_entities()
    print("Rendering 64x64 icons & 256x256 tech icon...")
    gen_icons()
    gen_tech_icon()
    print("Rendering 288x288 mod portal thumbnail...")
    gen_thumbnail()
    files = sorted(p.relative_to(GFX) for p in GFX.rglob("*.png"))
    print(f"\nGenerated {len(files)} PNG files + thumbnail.png in {time.time() - t0:.1f}s.")


if __name__ == "__main__":
    main()
