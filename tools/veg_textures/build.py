#!/usr/bin/env python3
"""Builds the vegetation textures in game/assets/vegetation/ from CC0 scans.

Every committed texture is derived here, reproducibly, from the source files
listed in SOURCES (URL + SHA-256; licences in game/assets/LICENSES.md):

  foliage atlases (1024 x 1024: one branch sprite in a 512 x 1024 cell and two
  twig sprites in 512 x 512 cells, stem base at the bottom of each cell;
  leaves and needles at real size in every sprite):
    spruce_fronds   four branch-end fronds (0.6-0.8 m) composited from four fir
                    sprigs cut from Poly Haven fir_tree_01 (twig maps)
    pine_tufts      four shoot ends with needle tufts composited from the two
                    pine sprigs of Poly Haven pine_tree_01 (twig maps)
    oak_leaves      four ~1 m twig sprays composited from the six scanned oak
                    leaves of ambientCG LeafSet016, leaves at real size (8.5-12.5 cm)
    birch_leaves    four ~0.7 m pendulous sprays from the nine leaves of
                    ambientCG LeafSet024 (4-6 cm; birch)
    beech_leaves    a 1.75 m leafy branch tip and two ~0.7 m DENSE leaf clusters
                    from the six hornbeam/beech-type leaves of ambientCG
                    LeafSet001 (8-11.5 cm; beech, alder, hazel)
    palm_fronds     a 1.85 m pinnate frond and two ~0.95 m frond sections, the
                    leaflets narrowed from the eight leaves of Poly Haven
                    island_tree_01 (leaves map); stored at 512 x 512 (half)
  each as <name>_albedo.dds (DXT5: sRGB colour + alpha) and <name>_normal.dds
  (DXT1, OpenGL convention). The alpha mip chain preserves coverage: every mip
  level's alpha is scaled per cell so that the fraction of texels passing the
  shader's alpha-scissor threshold (0.5) equals that of the full-size level,
  so thin needles and leaves do not thin out with distance. Colour is bled into
  transparent texels (push-pull) so filtered edges keep the leaf colour.
  bark (tileable): oak_bark (512 x 1024 = 1 m x 2 m, Poly Haven
  jolcham_oak_bark_01) and pine_bark (1024 x 1024 = 2 m x 2 m, Poly Haven
  pine_bark), albedo + normal, DXT1 with mips.

  atlases.json: per atlas the sprite cells, stem base, physical length, card
  outline polygon (a convex hexagon around the opaque texels: cards are drawn
  as that polygon, not the full cell, to cut alpha-tested overdraw) and
  coverage; per bark its tile size in metres.

Usage: python3 tools/veg_textures/build.py [--src DIR] [--out DIR] [--keep-png DIR]
  --src   download cache (default: $TMPDIR/ultrareal-veg-src); sources are
          fetched when missing and checked against SHA-256
  --out   output directory (default: game/assets/vegetation)
Needs Python 3.9+, numpy, Pillow and ImageMagick 7 (`magick`, DXT encoder).
Godot loads the .dds files directly (ResourceFormatDDS keeps the mip chain).
Deterministic: fixed seeds, no time-dependent input.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import shutil
import subprocess
import sys
import tempfile
import urllib.request
import zipfile
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
PH = "https://dl.polyhaven.org/file/ph-assets"

# key: (url, sha256 of the file used, zip member or None)
SOURCES = {
    "fir_diff": (f"{PH}/Models/jpg/2k/fir_tree_01/fir_tree_01_twig_diff_2k.jpg", "5504646d484a08649a9cd14402860063e69fd10072238f5afe72214e6bf478be", None),
    "fir_alpha": (f"{PH}/Models/jpg/2k/fir_tree_01/fir_tree_01_twig_alpha_2k.jpg", "69c1a0ab17e57ef3b74913ba883b853e1c7a9409a9a43743cce1dd756a7adfee", None),
    "fir_nor": (f"{PH}/Models/jpg/2k/fir_tree_01/fir_tree_01_twig_nor_gl_2k.jpg", "874596561e6fa69ae6fc381e77180298441bd469b3918bb493436ea829ccd815", None),
    "pine_diff": (f"{PH}/Models/jpg/2k/pine_tree_01/pine_tree_01_twig_diff_2k.jpg", "288f8752514dfcfb78e5d6bc927b585605a13b050a1a79de78044f7c0574c0fc", None),
    "pine_alpha": (f"{PH}/Models/jpg/2k/pine_tree_01/pine_tree_01_twig_alpha_2k.jpg", "f5ed442eb05363114c79901136feddbf500b7c089ae991e7e4b9ff250ea47195", None),
    "pine_nor": (f"{PH}/Models/jpg/2k/pine_tree_01/pine_tree_01_twig_nor_gl_2k.jpg", "d1275b97c77199d22aa523bb408389d1c661517fee1a73961b2f64d0697819c2", None),
    "oakbark_diff": (f"{PH}/Textures/jpg/2k/jolcham_oak_bark_01/jolcham_oak_bark_01_diff_2k.jpg", "2eb8d1e79a64827ad70b20bc80bec2171494a442310099ac88d15970a46e6c5f", None),
    "oakbark_nor": (f"{PH}/Textures/jpg/2k/jolcham_oak_bark_01/jolcham_oak_bark_01_nor_gl_2k.jpg", "f0c17caeafb7aad681e7a376e754ed1593a6bf61acc0bc71a45d9850f29e2ae3", None),
    "pinebark_diff": (f"{PH}/Textures/jpg/2k/pine_bark/pine_bark_diff_2k.jpg", "741f333ab9f8a0996d8a53905b5ac792fab77d7ccb8cac5fbaed8c99b9f6abd5", None),
    "pinebark_nor": (f"{PH}/Textures/jpg/2k/pine_bark/pine_bark_nor_gl_2k.jpg", "e91d024441a698523472ef2001be2eade2f73005d798466c7acd3ec5d585667f", None),
    "oak_color": ("https://ambientcg.com/get?file=LeafSet016_2K-JPG.zip", "3abc7e28cac20179f9b7b537ee1bd0c688da45d65014f77160ae64921d93e40e", "LeafSet016_2K-JPG_Color.jpg"),
    "oak_opacity": ("https://ambientcg.com/get?file=LeafSet016_2K-JPG.zip", "7e01401a45c612d28074535e904729a74f5c3d1a2e3acafc38666bf8c7ca8530", "LeafSet016_2K-JPG_Opacity.jpg"),
    "oak_nor": ("https://ambientcg.com/get?file=LeafSet016_2K-JPG.zip", "5eb3abc00bbd4fea6c6a47ba96a01fe6472a730d4c5c6bc50716f2262d917af2", "LeafSet016_2K-JPG_NormalGL.jpg"),
    "birch_color": ("https://ambientcg.com/get?file=LeafSet024_2K-JPG.zip", "da791cef092ad05f1409e41b5cfd83fc7cfc068ffc656ef775f1b94e2d9f166d", "LeafSet024_2K-JPG_Color.jpg"),
    "birch_opacity": ("https://ambientcg.com/get?file=LeafSet024_2K-JPG.zip", "9b473ec80076da82e1969e3bb898f5fb18643c8c2f9afcddae6f4750b9f098b7", "LeafSet024_2K-JPG_Opacity.jpg"),
    "birch_nor": ("https://ambientcg.com/get?file=LeafSet024_2K-JPG.zip", "db4078cb793e3495c435a9822975e3dc9242e6a832ce74764ce94fe63384842a", "LeafSet024_2K-JPG_NormalGL.jpg"),
    "beech_color": ("https://ambientcg.com/get?file=LeafSet001_2K-JPG.zip", "4b3a05cc9c2de7c8b67086f588b64a9fe907bc37018628f7c3662f7a96eb1132", "LeafSet001_2K-JPG_Color.jpg"),
    "beech_opacity": ("https://ambientcg.com/get?file=LeafSet001_2K-JPG.zip", "dbc7b7a57bf4a2a1f07291371f0fcf8d09ed4d4feb82c574c017eb3e037d5988", "LeafSet001_2K-JPG_Opacity.jpg"),
    "beech_nor": ("https://ambientcg.com/get?file=LeafSet001_2K-JPG.zip", "ef211f991503720988bcc0c9e083ce1cac308d34672f529d076d964895171470", "LeafSet001_2K-JPG_NormalGL.jpg"),
    "isl_color": (f"{PH}/Models/jpg/2k/island_tree_01/island_tree_01_leaves_diff_2k.jpg", "e5c56ca13525aed76572852da5f69ae87cbee9e15abe2e1eff23adf92975f14a", None),
    "isl_opacity": (f"{PH}/Models/jpg/2k/island_tree_01/island_tree_01_leaves_alpha_2k.jpg", "d202ec020ad2dda57a9d36cfd4045e530146f8793bd46ce3ab779e7845fb28f5", None),
    "isl_nor": (f"{PH}/Models/jpg/2k/island_tree_01/island_tree_01_leaves_nor_gl_2k.jpg", "efa74b8b59a7466a295bf210505560002990183817b6c33663f3ec0dd438dd73", None),
}

ATLAS = 1024
CELL = 512
ALPHA_CUT = 0.5
HULL_VERTS = 6


# --- sources -------------------------------------------------------------------------

def sha256(p: Path) -> str:
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()


def fetch(src: Path) -> dict[str, Path]:
    src.mkdir(parents=True, exist_ok=True)
    out: dict[str, Path] = {}
    for key, (url, digest, member) in SOURCES.items():
        if member is None:
            p = src / url.rsplit("/", 1)[1]
            if not p.exists() or sha256(p) != digest:
                _download(url, p)
        else:
            zname = url.rsplit("=", 1)[1]
            p = src / member
            if not p.exists() or sha256(p) != digest:
                z = src / zname
                if not z.exists():
                    _download(url, z)
                with zipfile.ZipFile(z) as zf:
                    with zf.open(member) as fi, open(p, "wb") as fo:
                        shutil.copyfileobj(fi, fo)
        got = sha256(p)
        if got != digest:
            sys.exit(f"{p}: SHA-256 {got} != {digest} (source changed upstream?)")
        out[key] = p
    return out


def _download(url: str, dst: Path) -> None:
    print(f"download {url}")
    req = urllib.request.Request(url, headers={"User-Agent": "ultrareal-veg-textures"})
    with urllib.request.urlopen(req) as r, open(dst, "wb") as f:
        shutil.copyfileobj(r, f)


# --- image helpers (float arrays, colour in sRGB 0..1) ---------------------------------

def load_rgb(p: Path) -> np.ndarray:
    return np.asarray(Image.open(p).convert("RGB"), dtype=np.float32) / 255.0


def load_gray(p: Path) -> np.ndarray:
    return np.asarray(Image.open(p).convert("L"), dtype=np.float32) / 255.0


def srgb_to_lin(c: np.ndarray) -> np.ndarray:
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def lin_to_srgb(c: np.ndarray) -> np.ndarray:
    c = np.clip(c, 0.0, 1.0)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * c ** (1.0 / 2.4) - 0.055)


def resize(a: np.ndarray, w: int, h: int) -> np.ndarray:
    """Lanczos resize of a float array (H, W[, C]) through PIL float images."""
    if a.ndim == 2:
        return np.asarray(Image.fromarray(a).resize((w, h), Image.LANCZOS), dtype=np.float32)
    return np.stack([resize(a[..., i], w, h) for i in range(a.shape[2])], axis=-1)


def rotate(a: np.ndarray, deg: float, scale_x: float = 1.0) -> np.ndarray:
    """Counter-clockwise rotation about the centre with expansion (bicubic)."""
    if a.ndim == 3:
        return np.stack([rotate(a[..., i], deg, scale_x) for i in range(a.shape[2])], axis=-1)
    im = Image.fromarray(a)
    if scale_x != 1.0:
        im = im.resize((max(1, int(round(im.width * scale_x))), im.height), Image.BICUBIC)
    return np.asarray(im.rotate(deg, Image.BICUBIC, expand=True), dtype=np.float32)


def box2(a: np.ndarray) -> np.ndarray:
    h, w = a.shape[:2]
    if h == 1 and w == 1:
        return a
    a = a[: h - h % 2 if h > 1 else 1, : w - w % 2 if w > 1 else 1]
    if h > 1 and w > 1:
        return 0.25 * (a[0::2, 0::2] + a[1::2, 0::2] + a[0::2, 1::2] + a[1::2, 1::2])
    if h > 1:
        return 0.5 * (a[0::2] + a[1::2])
    return 0.5 * (a[:, 0::2] + a[:, 1::2])


def isolate(alpha: np.ndarray, seed: tuple[int, int], thresh: float = 0.45, iters: int = 4000) -> np.ndarray:
    """Mask of the connected opaque region containing [seed] (x, y): geodesic
    dilation of the seed inside alpha > thresh (no scipy needed)."""
    m = alpha > thresh
    cur = np.zeros_like(m)
    x, y = seed
    ys, xs = np.nonzero(m[max(0, y - 6): y + 7, max(0, x - 6): x + 7])
    if len(ys) == 0:
        raise ValueError(f"seed {seed} not on an opaque texel")
    cur[max(0, y - 6) + ys[0], max(0, x - 6) + xs[0]] = True
    for _ in range(iters):
        g = cur.copy()
        g[1:] |= cur[:-1]
        g[:-1] |= cur[1:]
        g[:, 1:] |= cur[:, :-1]
        g[:, :-1] |= cur[:, 1:]
        g[1:, 1:] |= cur[:-1, :-1]
        g[:-1, :-1] |= cur[1:, 1:]
        g[1:, :-1] |= cur[:-1, 1:]
        g[:-1, 1:] |= cur[1:, :-1]
        g &= m
        if np.array_equal(g, cur):
            break
        cur = g
    # Keep the soft edge: grow the region by 2 px into the original alpha.
    for _ in range(2):
        g = cur.copy()
        g[1:] |= cur[:-1]
        g[:-1] |= cur[1:]
        g[:, 1:] |= cur[:, :-1]
        g[:, :-1] |= cur[:, 1:]
        cur = g
    return cur


class Sprite:
    """An RGBA + normal crop with its stem base (x, y) in crop pixels."""

    def __init__(self, rgb: np.ndarray, a: np.ndarray, nrm: np.ndarray, base: tuple[float, float]):
        self.rgb, self.a, self.n, self.base = rgb, a, nrm, base

    @staticmethod
    def cut(rgb, a, nrm, box, seed, base) -> "Sprite":
        x0, y0, x1, y1 = box
        mask = isolate(a[y0:y1, x0:x1], (seed[0] - x0, seed[1] - y0))
        aa = a[y0:y1, x0:x1] * mask
        return Sprite(rgb[y0:y1, x0:x1].copy(), aa, nrm[y0:y1, x0:x1].copy(), (base[0] - x0, base[1] - y0))

    def transformed(self, deg: float, scale: float, scale_x: float = 1.0, mirror: bool = False) -> "Sprite":
        """Rotated counter-clockwise by [deg], scaled, optionally narrowed
        (foreshortening) and mirrored; the normal vectors follow."""
        rgb, a, n = self.rgb, self.a, self.n.copy()
        bx, by = self.base
        h, w = a.shape
        if mirror:
            rgb, a, n = rgb[:, ::-1], a[:, ::-1], n[:, ::-1].copy()
            n[..., 0] = 1.0 - n[..., 0]
            bx = w - 1 - bx
        if scale != 1.0:
            nw, nh = max(2, int(round(w * scale))), max(2, int(round(h * scale)))
            rgb, a, n = resize(rgb, nw, nh), resize(a, nw, nh), resize(n, nw, nh)
            bx, by = bx * nw / w, by * nh / h
            h, w = nh, nw
        # Normal vectors (GL: x right, y up) rotate with the image.
        v = n * 2.0 - 1.0
        if scale_x != 1.0:
            v[..., 0] /= max(scale_x, 0.2)
        t = math.radians(deg)
        c, s = math.cos(t), math.sin(t)
        vx = v[..., 0] * c - v[..., 1] * s
        vy = v[..., 0] * s + v[..., 1] * c
        v = np.stack([vx, vy, np.maximum(v[..., 2], 0.05)], axis=-1)
        v /= np.linalg.norm(v, axis=-1, keepdims=True)
        n = v * 0.5 + 0.5
        # Base position: rotate about the image centre, then the expansion offset.
        cx, cy = (w - 1) / 2.0, (h - 1) / 2.0
        sw = w * scale_x
        dx, dy = (bx - cx) * scale_x, by - cy
        rgb2, a2, n2 = rotate(rgb, deg, scale_x), rotate(a, deg, scale_x), rotate(n, deg, scale_x)
        nh, nw = a2.shape
        # Image y points down: a counter-clockwise visual rotation is
        # (x, y) -> (x c + y s, -x s + y c) in image coordinates.
        rx = dx * c + dy * s
        ry = -dx * s + dy * c
        del sw
        return Sprite(rgb2, np.clip(a2, 0, 1), np.clip(n2, 0, 1), ((nw - 1) / 2.0 + rx, (nh - 1) / 2.0 + ry))


def paste(dst_rgb, dst_a, dst_n, spr: Sprite, at: tuple[float, float], tint: float = 1.0) -> None:
    """Alpha-over of [spr] with its base at [at] (destination pixels)."""
    h, w = spr.a.shape
    ox = int(round(at[0] - spr.base[0]))
    oy = int(round(at[1] - spr.base[1]))
    H, W = dst_a.shape
    x0, y0, x1, y1 = max(0, ox), max(0, oy), min(W, ox + w), min(H, oy + h)
    if x0 >= x1 or y0 >= y1:
        return
    sa = spr.a[y0 - oy: y1 - oy, x0 - ox: x1 - ox][..., None]
    dst_rgb[y0:y1, x0:x1] = spr.rgb[y0 - oy: y1 - oy, x0 - ox: x1 - ox] * tint * sa + dst_rgb[y0:y1, x0:x1] * (1 - sa)
    dst_n[y0:y1, x0:x1] = spr.n[y0 - oy: y1 - oy, x0 - ox: x1 - ox] * sa + dst_n[y0:y1, x0:x1] * (1 - sa)
    dst_a[y0:y1, x0:x1] = sa[..., 0] + dst_a[y0:y1, x0:x1] * (1 - sa[..., 0])


def draw_stem(dst_rgb, dst_a, dst_n, pts: np.ndarray, w0: float, w1: float, col: tuple[float, float, float]) -> None:
    """Tapered round twig along a polyline (pixels), with a cylinder normal."""
    H, W = dst_a.shape
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    total = np.sum(np.linalg.norm(np.diff(pts, axis=0), axis=1))
    acc = 0.0
    for i in range(len(pts) - 1):
        p, q = pts[i], pts[i + 1]
        seg = np.linalg.norm(q - p)
        if seg < 1e-3:
            continue
        x0, x1 = int(max(0, min(p[0], q[0]) - w0 - 2)), int(min(W, max(p[0], q[0]) + w0 + 3))
        y0, y1 = int(max(0, min(p[1], q[1]) - w0 - 2)), int(min(H, max(p[1], q[1]) + w0 + 3))
        if x0 >= x1 or y0 >= y1:
            acc += seg
            continue
        X, Y = xx[y0:y1, x0:x1], yy[y0:y1, x0:x1]
        d = q - p
        t = np.clip(((X - p[0]) * d[0] + (Y - p[1]) * d[1]) / (seg * seg), 0, 1)
        px, py = p[0] + d[0] * t, p[1] + d[1] * t
        dist = np.hypot(X - px, Y - py)
        rad = 0.5 * (w0 + (w1 - w0) * (acc + t * seg) / total)
        cover = np.clip(rad + 0.5 - dist, 0, 1)
        side = ((X - px) * -d[1] + (Y - py) * d[0]) / seg   # signed distance across the twig
        u = np.clip(side / np.maximum(rad, 0.5), -1, 1)
        shade = 0.75 + 0.25 * np.sqrt(1 - u * u)
        nx, ny = u * (-d[1] / seg), u * (d[0] / seg)
        nz = np.sqrt(np.clip(1 - u * u, 0, 1))
        sl = (slice(y0, y1), slice(x0, x1))
        c = cover[..., None]
        dst_rgb[sl] = np.array(col, np.float32) * shade[..., None] * c + dst_rgb[sl] * (1 - c)
        nv = np.stack([nx * 0.5 + 0.5, -ny * 0.5 + 0.5, nz * 0.5 + 0.5], axis=-1)
        dst_n[sl] = nv * c + dst_n[sl] * (1 - c)
        dst_a[sl] = np.maximum(dst_a[sl], cover)
        acc += seg


# --- outlines -------------------------------------------------------------------------

def convex_hull(pts: np.ndarray) -> np.ndarray:
    pts = np.unique(pts, axis=0)
    pts = pts[np.lexsort((pts[:, 1], pts[:, 0]))]

    def cross(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])

    lower, upper = [], []
    for p in pts:
        while len(lower) >= 2 and cross(lower[-2], lower[-1], p) <= 0:
            lower.pop()
        lower.append(tuple(p))
    for p in pts[::-1]:
        while len(upper) >= 2 and cross(upper[-2], upper[-1], p) <= 0:
            upper.pop()
        upper.append(tuple(p))
    return np.array(lower[:-1] + upper[:-1], dtype=np.float64)


def _line_x(p1, p2, p3, p4):
    d1, d2 = p2 - p1, p4 - p3
    den = d1[0] * d2[1] - d1[1] * d2[0]
    if abs(den) < 1e-9:
        return None
    t = ((p3[0] - p1[0]) * d2[1] - (p3[1] - p1[1]) * d2[0]) / den
    return p1 + d1 * t


def enclosing_polygon(hull: np.ndarray, k: int) -> np.ndarray:
    """Reduces a convex polygon to [k] vertices that still enclose it: each
    step removes the edge whose neighbours' extension adds the least area."""
    poly = [np.array(p) for p in hull]
    while len(poly) > k:
        n = len(poly)
        best, best_i, best_p = math.inf, -1, None
        for i in range(n):
            a, b, c, d = poly[(i - 1) % n], poly[i], poly[(i + 1) % n], poly[(i + 2) % n]
            x = _line_x(a, b, c, d)
            if x is None:
                continue
            # The extended neighbour edges must meet beyond b and beyond c.
            if np.dot(x - b, b - a) <= 0 or np.dot(x - c, c - d) <= 0:
                continue
            area = 0.5 * abs((c[0] - b[0]) * (x[1] - b[1]) - (x[0] - b[0]) * (c[1] - b[1]))
            if area < best:
                best, best_i, best_p = area, i, x
        if best_i < 0:
            break
        i = best_i
        poly[i] = best_p
        del poly[(i + 1) % len(poly)]
    return np.array(poly)


def polygon_area(p: np.ndarray) -> float:
    x, y = p[:, 0], p[:, 1]
    return 0.5 * abs(np.dot(x, np.roll(y, -1)) - np.dot(y, np.roll(x, -1)))


# --- mips and DDS ----------------------------------------------------------------------

def bleed(rgb: np.ndarray, a: np.ndarray) -> np.ndarray:
    """Push-pull fill of the colour under transparent texels."""
    levels = [(rgb * a[..., None], a.copy())]
    while levels[-1][1].shape[0] > 1:
        c, w = levels[-1]
        levels.append((box2(c), box2(w)))
    fill = levels[-1][0] / np.maximum(levels[-1][1][..., None], 1e-6)
    for c, w in reversed(levels[:-1]):
        up = np.repeat(np.repeat(fill, 2, axis=0), 2, axis=1)[: w.shape[0], : w.shape[1]]
        wc = np.clip(w * 4.0, 0, 1)[..., None]
        fill = c / np.maximum(w[..., None], 1e-6) * wc + up * (1 - wc)
    out = rgb.copy()
    m = (a < 0.999)[..., None]
    sa = a[..., None]
    return np.where(m, rgb * sa + fill * (1 - sa), out)


def coverage_mips(rgb: np.ndarray, a: np.ndarray, rects) -> list[tuple[np.ndarray, np.ndarray]]:
    """Mip chain to 1x1. Colour: alpha-weighted box filter in linear light.
    Alpha: box filter, then per cell scaled so the coverage at ALPHA_CUT
    matches level 0 (the unscaled alpha is carried to the next level)."""
    lin = srgb_to_lin(rgb)
    out = [(rgb, a)]
    cov0 = [float(np.mean(a[y:y + h, x:x + w] > ALPHA_CUT)) for x, y, w, h, _ in rects]
    total0 = float(np.mean(a > ALPHA_CUT))
    c = lin * a[..., None]
    raw = a
    level = 0
    while raw.shape[0] > 1:
        level += 1
        c, raw = box2(c), box2(raw)
        col = lin_to_srgb(c / np.maximum(raw[..., None], 1e-6))
        # Where nothing is opaque any more, keep the bled colour.
        bl = box2(srgb_to_lin(out[-1][0]))
        col = np.where(raw[..., None] > 1e-4, col, lin_to_srgb(bl))
        scaled = raw.copy()
        d = 2 ** level
        if min(w for _, _, w, _, _ in rects) // d >= 4:
            for (x, y, w, h, _), cv in zip(rects, cov0):
                sl = (slice(y // d, (y + h) // d), slice(x // d, (x + w) // d))
                scaled[sl] = _scale_to_cov(raw[sl], cv)
        else:
            scaled = _scale_to_cov(raw, total0)
        out.append((col, scaled))
    return out


def _scale_to_cov(a: np.ndarray, target: float) -> np.ndarray:
    if target <= 0.0 or a.max() <= 0.0:
        return a
    lo, hi = 0.25, 8.0
    for _ in range(24):
        mid = 0.5 * (lo + hi)
        if np.mean(np.clip(a * mid, 0, 1) > ALPHA_CUT) < target:
            lo = mid
        else:
            hi = mid
    return np.clip(a * hi, 0, 1)


def normal_mips(n: np.ndarray) -> list[np.ndarray]:
    v = n * 2.0 - 1.0
    out = [n]
    while v.shape[0] > 1 or v.shape[1] > 1:
        v = box2(v)
        v = v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-6)
        out.append(v * 0.5 + 0.5)
    return out


def color_mips(rgb: np.ndarray) -> list[np.ndarray]:
    lin = srgb_to_lin(rgb)
    out = [rgb]
    while lin.shape[0] > 1 or lin.shape[1] > 1:
        lin = box2(lin)
        out.append(lin_to_srgb(lin))
    return out


def write_dds(levels: list[np.ndarray], path: Path, fmt: str) -> None:
    """[levels]: full chain of float images (H, W, 3 or 4) in 0..1. fmt dxt1|dxt5."""
    with tempfile.TemporaryDirectory() as td:
        files = []
        for i, lv in enumerate(levels):
            img = np.clip(np.round(lv * 255.0), 0, 255).astype(np.uint8)
            p = os.path.join(td, f"m{i:02d}.png")
            Image.fromarray(img).save(p)
            files.append(p)
        cmd = ["magick", *files, "-define", f"dds:compression={fmt}", "-define", "dds:mipmaps=fromlist", "-define", "dds:cluster-fit=true", str(path)]
        subprocess.run(cmd, check=True)


# --- atlases ---------------------------------------------------------------------------

# Atlas layout: a portrait cell (512 x 1024) on the left for the branch
# sprite (a whole leafy / needled branch, ~1.7-2 m), two square cells (512) on
# the right for twig sprites (~0.6-0.9 m): (x, y, w, h, kind).
LAYOUT = [(0, 0, 512, 1024, "branch"), (512, 0, 512, 512, "twig"), (512, 512, 512, 512, "twig")]


def place_cells(sprites: list[tuple[Sprite, float]], margin: int = 10, layout=None):
    """Packs upright sprites into the LAYOUT cells, each scaled to fit with
    the stem base at the bottom of its cell and the content centred
    horizontally. Returns (rgb, a, n, meta)."""
    rgb = np.zeros((ATLAS, ATLAS, 3), np.float32)
    a = np.zeros((ATLAS, ATLAS), np.float32)
    n = np.zeros((ATLAS, ATLAS, 3), np.float32)
    n[...] = (0.5, 0.5, 1.0)
    meta = []
    for (spr, length_m), (cx, cy, cw, chh, kind) in zip(sprites, layout or LAYOUT):
        # Tight crop to the opaque texels (the base stays the bottom anchor).
        ys, xs = np.nonzero(spr.a > 0.02)
        x0, x1, y0 = int(xs.min()), int(xs.max()) + 1, int(ys.min())
        bx, by = spr.base
        y1 = int(math.ceil(by)) + 1
        spr = Sprite(spr.rgb[y0:y1, x0:x1], spr.a[y0:y1, x0:x1], spr.n[y0:y1, x0:x1], (bx - x0, by - y0))
        h, w = spr.a.shape
        s = min((cw - 2 * margin) / max(w, 1), (chh - 2 * margin) / max(spr.base[1], 1), 1.0)
        sp = spr.transformed(0.0, s) if s < 0.999 else spr
        off = (sp.base[0] - (sp.a.shape[1] - 1) / 2.0)
        base_at = (cx + cw / 2 + off, cy + chh - margin)
        paste(rgb, a, n, sp, base_at)
        meta.append(_sprite_meta(a, (cx, cy, cw, chh), base_at, length_m, kind))
    return rgb, a, n, meta


def _sprite_meta(atlas_a: np.ndarray, rect, base_at, length_m: float, kind: str) -> dict:
    cx, cy, cw, chh = rect
    cell = atlas_a[cy:cy + chh, cx:cx + cw]
    ys, xs = np.nonzero(cell > 0.2)
    pts = np.stack([np.concatenate([xs, xs + 1, xs, xs + 1]), np.concatenate([ys, ys, ys + 1, ys + 1])], axis=1).astype(np.float64)
    hull = convex_hull(pts)
    poly = enclosing_polygon(hull, HULL_VERTS)
    poly[:, 0] = np.clip(poly[:, 0], 0, cw)
    poly[:, 1] = np.clip(poly[:, 1], 0, chh)
    top = float(ys.min())
    length_px = (base_at[1] - cy) - top
    cov_cell = float(np.mean(cell > ALPHA_CUT))
    poly_area = polygon_area(poly) / (cw * chh)
    # Card frame: origin at the stem base, +y towards the tip, metres.
    m_per_px = length_m / max(length_px, 1.0)
    poly_m = [[round((px - (base_at[0] - cx)) * m_per_px, 5), round(((base_at[1] - cy) - py) * m_per_px, 5)] for px, py in poly]
    poly_uv = [[round((cx + px) / ATLAS, 6), round((cy + py) / ATLAS, 6)] for px, py in poly]
    return {
        "kind": kind,
        "cell_px": [cx, cy, cw, chh],
        "base_uv": [round(base_at[0] / ATLAS, 6), round(base_at[1] / ATLAS, 6)],
        "length_m": round(length_m, 4),
        "m_per_px": round(m_per_px, 7),
        "polygon_uv": poly_uv,
        "polygon_m": poly_m,
        "coverage_in_polygon": round(cov_cell / max(poly_area, 1e-6), 4),
        "polygon_fraction_of_cell": round(poly_area, 4),
    }


def greener(rgb: np.ndarray, amount: float) -> np.ndarray:
    """Turns dry orange / yellow needles of a scan towards living grey-green
    (keeps luminance): colours whose red exceeds green are pulled to a green
    hue by [amount]."""
    lum = (rgb @ np.array([0.3, 0.59, 0.11], np.float32))[..., None]
    target = lum * np.array([0.82, 1.12, 0.72], np.float32)
    w = np.clip((rgb[..., 0:1] - rgb[..., 1:2]) * 6.0 + 0.3, 0.0, 1.0) * amount
    return np.clip(rgb * (1 - w) + target * w, 0, 1)


def leafier(rgb: np.ndarray) -> np.ndarray:
    """Keeps a leaf scan clearly green (green at least 12 % above red; the
    shader's winter test counts red >= green as bare twig): olive / yellowish
    texels are pulled to a green hue of the same luminance, in proportion to
    how far they fall short."""
    lum = (rgb @ np.array([0.3, 0.59, 0.11], np.float32))[..., None]
    target = lum * np.array([0.82, 1.12, 0.72], np.float32)
    w = np.clip((rgb[..., 0:1] * 1.12 - rgb[..., 1:2]) * 8.0 + 0.2, 0.0, 1.0)
    return np.clip(rgb * (1 - w) + target * w, 0, 1)


def cut_sprites(src, key: str, cuts, green: float = 0.0) -> list[Sprite]:
    rgb, a, nrm = load_rgb(src[key + "_diff"]), load_gray(src[key + "_alpha"]), load_rgb(src[key + "_nor"])
    if green > 0.0:
        rgb = greener(rgb, green)
    out = []
    for c in cuts:
        spr = Sprite.cut(rgb, a, nrm, c["box"], c["seed"], c["base"])
        if c.get("rot", 0.0) != 0.0:
            spr = spr.transformed(c["rot"], 1.0)
        out.append(spr)
    return out


def leaf_sprites(src, key: str, boxes, green: float = 0.0) -> list[Sprite]:
    """[green] > 0: leafier() (leaves whose red reaches their green would be
    taken for the bare twig by the shader's winter test: red >= green)."""
    rgb, a, nrm = load_rgb(src[key + "_color"]), load_gray(src[key + "_opacity"]), load_rgb(src[key + "_nor"])
    if green > 0.0:
        rgb = leafier(rgb)
    out = []
    for (x0, y0, x1, y1, bx, by) in boxes:
        out.append(Sprite.cut(rgb, a, nrm, (x0, y0, x1, y1), (bx, by - 30), (bx, by)))
    return out


def _polyline(rng, start: np.ndarray, ang_deg: float, length_px: float, segs: int, curl: float, droop: float) -> np.ndarray:
    pts = [start.copy()]
    ang = math.radians(ang_deg)
    for _ in range(segs):
        ang += math.radians(rng.uniform(-curl, curl))
        # Droop: bend towards straight down (-90 deg) on the side the twig leans.
        ang -= math.radians(droop / segs) * (1.0 if math.cos(ang) >= 0 else -1.0)
        pts.append(pts[-1] + length_px / segs * np.array([math.cos(ang), -math.sin(ang)]))
    return np.array(pts)


def _at(path: np.ndarray, u: float) -> tuple[np.ndarray, float]:
    L = len(path) - 1
    k = min(int(u * L), L - 1)
    f = u * L - k
    d = path[k + 1] - path[k]
    return path[k] * (1 - f) + path[k + 1] * f, math.degrees(math.atan2(-d[1], d[0]))


def compose(elems: list[Sprite], seed: int, st: dict) -> tuple[Sprite, float]:
    """A branchlet composited from scanned elements (leaves or sprigs) at
    real size: a curved twig from the bottom centre with side shoots and
    elements alternating along the distal part of each; elements behind the
    twig are darker. st["card_m"]: metres per CELL (512 px) of texture.
    Returns the sprite and its physical length (stem base to top, metres)."""
    rng = np.random.default_rng(seed)
    ppm = CELL / st["card_m"]
    S = int(st["axis_m"] * ppm * 2.3) // 2 * 2
    rgb = np.zeros((S, S, 3), np.float32)
    a = np.zeros((S, S), np.float32)
    n = np.zeros((S, S, 3), np.float32)
    n[...] = (0.5, 0.5, 1.0)
    base = np.array([S / 2, S - 10.0])
    main = _polyline(rng, base, 90 + rng.uniform(-8, 8), st["axis_m"] * ppm, 12, st.get("curl", 6), st.get("droop", 0))
    paths = [(main, 1.0, st["per_axis"], st["attach"])]
    nsh = int(rng.integers(st["shoots"][0], st["shoots"][1] + 1)) if "shoots" in st else 0
    for k in range(nsh):
        u = rng.uniform(*st["shoot_at"])
        p0, ang = _at(main, u)
        side = 1 if k % 2 == 0 else -1
        q = _polyline(rng, p0, ang + side * rng.uniform(*st["shoot_angle"]), st["axis_m"] * ppm * rng.uniform(*st["shoot_len"]), 6, st.get("curl", 6), st.get("droop", 0) * 0.6)
        paths.append((q, 0.55, st["per_shoot"], st["attach"]))
    back, front = [], []
    for path, wsc, per, attach in paths:
        count = int(rng.integers(per[0], per[1] + 1))
        for j in range(count):
            u = attach + (1.0 - attach) * (j + rng.uniform(0.15, 0.85)) / count
            u = min(u ** 0.85, 1.0)
            p, dir_ang = _at(path, u)
            side = 1 if j % 2 == 0 else -1
            tip = u > 0.93
            spread = rng.uniform(-st["tip_spread"], st["tip_spread"]) if tip else side * rng.uniform(*st["spread"])
            el = elems[int(rng.integers(len(elems)))]
            ln = rng.uniform(*st["elem_len"]) * (1.0 - st.get("taper", 0.0) * u)
            scale = ln * ppm / max(el.base[1], 1)
            spr = el.transformed(dir_ang + spread - 90.0, scale, scale_x=rng.uniform(st.get("foreshorten", 0.6), 1.0) * st.get("narrow", 1.0), mirror=bool(rng.integers(2)))
            (back if rng.uniform() < st["back_frac"] else front).append((spr, p, rng.uniform(0.6, 0.78)))
    for spr, p, tint in back:
        paste(rgb, a, n, spr, (p[0], p[1]), tint=tint)
    for path, wsc, _, _ in paths:
        draw_stem(rgb, a, n, path, st["stem_w_m"] * wsc * ppm, st["stem_w_m"] * 0.35 * ppm, st["stem_col"])
    for spr, p, tint in front:
        paste(rgb, a, n, spr, (p[0], p[1]), tint=min(1.0, tint + 0.28))
    top = float(np.nonzero(a > 0.2)[0].min())
    return Sprite(rgb, a, n, (base[0], base[1])), (base[1] - top) / ppm


# Leaf-cluster atlas: four square cells, one dense rounded leaf mass each.
CLUSTER_LAYOUT = [(0, 0, 512, 512, "cluster"), (512, 0, 512, 512, "cluster"), (0, 512, 512, 512, "cluster"), (512, 512, 512, 512, "cluster")]


def compose_cluster(elems: list[Sprite], seed: int, st: dict) -> tuple[Sprite, float]:
    """A dense, rounded mass of scanned leaves at real size ([st] size_m
    across, leaves elem_len m), the way a foliage cluster reads from a few
    metres: an irregular lobed outline, leaves turned out from its centre,
    the inner / back ones darker, a few twigs from the stem base at the
    bottom into the mass (the bare winter twigs). Leaves are added until
    [st] cover of the outline is opaque. Returns the sprite (base at the
    bottom) and its height (m)."""
    rng = np.random.default_rng(seed)
    N = CELL
    S = st["size_m"]
    ppm = N / (S * 1.15)
    rgb = np.zeros((N, N, 3), np.float32)
    a = np.zeros((N, N), np.float32)
    n = np.zeros((N, N, 3), np.float32)
    n[...] = (0.5, 0.5, 1.0)
    c = np.array([N / 2.0, N / 2.0])
    R0 = S * 0.5 * ppm * 0.92
    # Irregular, lobed outline (a round disc reads as a coin from above).
    lobes = [(rng.uniform(0, 2 * math.pi), rng.uniform(*st.get("lobe_amp", (0.03, 0.08))), int(rng.integers(*st.get("lobe_k", (3, 7))))) for _ in range(4)]

    lobe_sum = sum(amp for _, amp, _ in lobes)

    def radius(t: float) -> float:
        # Normalised so the largest lobe stays inside the cell (cut at the
        # cell border it would show as a straight edge).
        return R0 * (1.0 + sum(amp * math.cos(k * (t - ph)) for ph, amp, k in lobes)) / (1.0 + lobe_sum) * 0.95

    yy, xx = np.mgrid[0:N, 0:N].astype(np.float32)
    th = np.arctan2(-(yy - c[1]), xx - c[0])
    rr = np.hypot(xx - c[0], yy - c[1])
    rad_map = np.vectorize(radius)(th)
    inside = rr <= rad_map
    # The stem base below the whole mass (placement crops below the base).
    base = np.array([N / 2.0 + rng.uniform(-6, 6), min(c[1] + radius(-math.pi / 2) + 0.03 * ppm, N - 2.0)])
    # Twigs from the base into the mass.
    # Twigs: a branching network from the base out through the mass (the
    # bare winter twig work: the shader keeps these texels when leaves fall).
    twigs = []
    for k in range(int(rng.integers(*st.get("twigs", (14, 18))))):
        t = rng.uniform(-0.1, 1.1) * math.pi
        tgt = c + np.array([math.cos(t), -math.sin(t)]) * radius(t) * rng.uniform(0.55, 0.92)
        mid = base + (tgt - base) * 0.45 + np.array([rng.uniform(-14, 14), rng.uniform(-14, 4)])
        twigs.append((np.array([base, mid, tgt]), 1.0))
        for j in range(2):
            u = rng.uniform(0.45, 0.85)
            p0 = mid + (tgt - mid) * u if u > 0.5 else base + (mid - base) * (u * 2.0)
            ang = math.atan2(-(tgt - mid)[1], (tgt - mid)[0]) + (1 if j else -1) * rng.uniform(0.5, 1.0)
            ln = np.linalg.norm(tgt - mid) * rng.uniform(0.35, 0.6)
            p1 = p0 + np.array([math.cos(ang), -math.sin(ang)]) * ln
            twigs.append((np.array([p0, p0 + (p1 - p0) * 0.5, p1]), 0.5))
    back, front = [], []
    target = st.get("cover", 0.88)
    count = 0
    cov_a = np.zeros((N, N), np.float32)
    n_in = max(int(np.sum(inside)), 1)
    while count < st.get("max_leaves", 20000):
        for _ in range(100):
            t = rng.uniform(-math.pi, math.pi)
            r = radius(t) * math.sqrt(rng.uniform(0.0, 1.0)) ** st.get("edge_bias", 1.0)
            # Feathered rim: leaves sparser towards the outline.
            if r > radius(t) * 0.8 and rng.uniform() < st.get("rim_skip", 0.0):
                continue
            p = c + np.array([math.cos(t), -math.sin(t)]) * r
            ang = math.degrees(t) + rng.normal(0.0, st.get("turn", 45.0))
            el = elems[int(rng.integers(len(elems)))]
            ln = rng.uniform(*st["elem_len"]) * ppm
            spr = el.transformed(ang - 90.0, ln / max(el.base[1], 1), scale_x=rng.uniform(st.get("foreshorten", 0.6), 1.0) * st.get("narrow", 1.0), mirror=bool(rng.integers(2)))
            # Back leaves: nearer the centre, in the mass's shade.
            if rng.uniform() < st.get("back_frac", 0.45):
                p = p - (p - c) * 0.15
                back.append((spr, p, rng.uniform(0.5, 0.72)))
            else:
                front.append((spr, p, rng.uniform(0.82, 1.0)))
            count += 1
            # Coverage, kept incrementally (thousands of leaves).
            h, w = spr.a.shape
            ox, oy = int(round(p[0] - spr.base[0])), int(round(p[1] - spr.base[1]))
            x0, y0, x1, y1 = max(0, ox), max(0, oy), min(N, ox + w), min(N, oy + h)
            if x0 < x1 and y0 < y1:
                cov_a[y0:y1, x0:x1] = np.maximum(cov_a[y0:y1, x0:x1], spr.a[y0 - oy:y1 - oy, x0 - ox:x1 - ox])
        if float(np.sum((cov_a > ALPHA_CUT) & inside)) / n_in >= target:
            break
    for spr, p, tint in back:
        paste(rgb, a, n, spr, (p[0], p[1]), tint=tint)
    for tw, wsc in twigs:
        draw_stem(rgb, a, n, tw, st["stem_w_m"] * ppm * wsc, st["stem_w_m"] * 0.35 * ppm * wsc, st["stem_col"])
    for spr, p, tint in front:
        paste(rgb, a, n, spr, (p[0], p[1]), tint=tint)
    top = float(np.nonzero(a > 0.2)[0].min())
    print(f"  cluster {seed}: {count} leaves")
    return Sprite(rgb, a, n, (base[0], base[1])), (base[1] - top) / ppm


def composed_atlas(elems: list[Sprite], styles: list[dict], seed: int, out: Path, name: str, half: bool = False) -> dict:
    sprites = [compose(elems, seed + i * 17, st) for i, st in enumerate(styles)]
    return finish_atlas(*place_cells(sprites, margin=10), out, name, half=half)


def finish_atlas(rgb, a, n, meta, out: Path, name: str, half: bool = False, layout=None) -> dict:
    """[half]: the atlas is stored at 512 x 512 (box-filtered from the 1024
    layout; UVs and outlines are unchanged, texels are twice the size)."""
    rgb = bleed(rgb, a)
    layout = layout or LAYOUT
    if half:
        rgb, a = box2(srgb_to_lin(rgb) * a[..., None]), box2(a)
        rgb = lin_to_srgb(rgb / np.maximum(a[..., None], 1e-6))
        rgb = bleed(rgb, a)
        n = box2(n * 2.0 - 1.0)
        n = n / np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-6) * 0.5 + 0.5
        layout = [(x // 2, y // 2, w // 2, h // 2, k) for x, y, w, h, k in layout]
        for m in meta:
            m["m_per_px"] = round(m["m_per_px"] * 2.0, 7)
            m["cell_px"] = [v // 2 for v in m["cell_px"]]
    levels = coverage_mips(rgb, a, layout)
    write_dds([np.concatenate([c, al[..., None]], axis=-1) for c, al in levels], out / f"{name}_albedo.dds", "dxt5")
    write_dds(normal_mips(n), out / f"{name}_normal.dds", "dxt1")
    preview = np.concatenate([rgb * a[..., None] + 0.5 * (1 - a[..., None]), np.ones_like(a)[..., None]], axis=-1)
    _PREVIEWS[name] = preview
    return {"albedo": f"{name}_albedo.dds", "normal": f"{name}_normal.dds", "size": ATLAS // 2 if half else ATLAS, "alpha_cut": ALPHA_CUT, "sprites": meta,
            "coverage_by_mip": [round(float(np.mean(al > ALPHA_CUT)), 4) for _, al in levels[:8]]}


def bark(src, key: str, w: int, h: int, tile_m: tuple[float, float], out: Path, name: str) -> dict:
    rgb = resize(load_rgb(src[key + "_diff"]), w, h)
    nrm = resize(load_rgb(src[key + "_nor"]), w, h)
    write_dds(color_mips(np.clip(rgb, 0, 1)), out / f"{name}_albedo.dds", "dxt1")
    write_dds(normal_mips(np.clip(nrm, 0, 1)), out / f"{name}_normal.dds", "dxt1")
    lin = srgb_to_lin(np.clip(rgb, 0, 1)).reshape(-1, 3).mean(0)
    return {"albedo": f"{name}_albedo.dds", "normal": f"{name}_normal.dds", "size": [w, h], "tile_m": list(tile_m),
            "mean_linear": [round(float(x), 4) for x in lin]}


_PREVIEWS: dict[str, np.ndarray] = {}


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--src", default=os.path.join(tempfile.gettempdir(), "ultrareal-veg-src"))
    ap.add_argument("--out", default=str(ROOT / "game" / "assets" / "vegetation"))
    ap.add_argument("--keep-png", default="", help="also write preview PNGs of the atlases here")
    args = ap.parse_args()
    if shutil.which("magick") is None:
        sys.exit("ImageMagick 7 (magick) is required for the DXT encoding")
    src = fetch(Path(args.src))
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    doc: dict = {"generator": "tools/veg_textures/build.py", "atlases": {}, "bark": {}}
    # Fir sprigs (Poly Haven fir_tree_01 twig atlas, 2K): boxes, a seed texel
    # on the sprig and its stem base, in source pixels.
    fir = cut_sprites(src, "fir", [
        {"box": (626, 819, 1320, 1590), "seed": (988, 1580), "base": (988, 1587)},
        {"box": (1299, 926, 1961, 1702), "seed": (1616, 1690), "base": (1616, 1699)},
        {"box": (1336, 82, 1921, 757), "seed": (1654, 748), "base": (1654, 754)},
        {"box": (387, 95, 878, 640), "seed": (626, 630), "base": (626, 637)},
    ])
    bark_col = (0.27, 0.21, 0.16)
    # Spruce: a 1.9 m branch (sprigs along the axis and on side shoots) and two
    # 0.6-0.75 m branch-end fronds; sprigs 0.2-0.45 m, shorter towards the tips.
    frond = {"card_m": 0.88, "axis_m": 0.68, "per_axis": (10, 13), "attach": 0.08, "elem_len": (0.24, 0.38), "taper": 0.45,
             "spread": (38, 68), "tip_spread": 8, "back_frac": 0.4, "foreshorten": 0.7, "stem_w_m": 0.012, "stem_col": bark_col, "curl": 4}
    sbranch = dict(frond, card_m=1.0, axis_m=1.75, per_axis=(22, 26), elem_len=(0.26, 0.44), taper=0.35, stem_w_m=0.03, droop=8,
                   shoots=(7, 8), shoot_at=(0.15, 0.85), shoot_len=(0.22, 0.32), shoot_angle=(35, 60), per_shoot=(5, 7))
    doc["atlases"]["spruce_fronds"] = composed_atlas(fir, [sbranch, dict(frond, droop=18), dict(frond, droop=30, axis_m=0.62)], 3101, out, "spruce_fronds")
    pine = cut_sprites(src, "pine", [
        {"box": (73, 90, 450, 906), "seed": (278, 895), "base": (278, 904)},
        {"box": (1334, 701, 1918, 1062), "seed": (1349, 960), "base": (1337, 975), "rot": 90.0},
    ], green=0.85)   # the scan's dry orange needles would read rust-brown at distance
    # Pine: needle tufts crowded at the end of a bare shoot; the branch has
    # tufted side shoots along its outer half.
    tuft = {"card_m": 0.92, "axis_m": 0.62, "per_axis": (6, 8), "attach": 0.5, "elem_len": (0.26, 0.4), "taper": 0.2,
            "spread": (12, 48), "tip_spread": 10, "back_frac": 0.35, "foreshorten": 0.75, "stem_w_m": 0.02, "stem_col": bark_col, "curl": 7,
            "shoots": (1, 2), "shoot_at": (0.45, 0.7), "shoot_len": (0.3, 0.42), "shoot_angle": (25, 45), "per_shoot": (3, 4)}
    pbranch = dict(tuft, card_m=1.0, axis_m=1.6, per_axis=(9, 11), attach=0.45, stem_w_m=0.04, shoots=(5, 6), shoot_at=(0.3, 0.85),
                   shoot_len=(0.25, 0.38), per_shoot=(5, 7))
    doc["atlases"]["pine_tufts"] = composed_atlas(pine, [pbranch, tuft, dict(tuft, droop=12, shoots=(2, 2))], 4201, out, "pine_tufts")
    # Single leaves (ambientCG leaf sets, 2K): bbox and petiole end.
    oak_boxes = [(93, 71, 539, 937, 358, 935), (691, 96, 1217, 874, 962, 872), (1349, 122, 1913, 872, 1602, 870),
                 (73, 1146, 653, 1935, 415, 1933), (1413, 1163, 1882, 1936, 1648, 1934), (780, 1170, 1283, 1916, 1101, 1914)]
    # Oak: a 1.8 m branch with ~150 leaves and two ~0.9 m sprays, leaves 8.5-12.5 cm.
    spray = {"card_m": 0.95, "axis_m": 0.82, "per_axis": (9, 11), "attach": 0.22, "elem_len": (0.085, 0.125), "taper": 0.0,
             "spread": (35, 75), "tip_spread": 40, "back_frac": 0.4, "foreshorten": 0.55, "stem_w_m": 0.009, "stem_col": bark_col, "curl": 8,
             "shoots": (4, 5), "shoot_at": (0.22, 0.8), "shoot_len": (0.28, 0.42), "shoot_angle": (30, 55), "per_shoot": (10, 13)}
    obranch = dict(spray, card_m=1.0, axis_m=1.65, per_axis=(14, 16), stem_w_m=0.022, shoots=(8, 9), shoot_at=(0.12, 0.85),
                   shoot_len=(0.24, 0.36), per_shoot=(14, 17), droop=6)
    doc["atlases"]["oak_leaves"] = composed_atlas(leaf_sprites(src, "oak", oak_boxes), [obranch, spray, dict(spray, droop=10, shoots=(5, 5))], 1601, out, "oak_leaves")
    birch_boxes = [(799, 8, 1250, 661, 1018, 659), (95, 13, 594, 672, 368, 670), (1474, 14, 1945, 663, 1692, 661),
                   (1471, 695, 1931, 1356, 1722, 1354), (108, 705, 572, 1343, 332, 1341), (797, 722, 1260, 1354, 1028, 1352),
                   (783, 1382, 1260, 2031, 1010, 2029), (105, 1383, 569, 2024, 394, 2022), (1468, 1387, 1931, 2033, 1684, 2031)]
    # Birch: a 1.6 m pendulous branch and two ~0.7 m sprays, leaves 4-6 cm (also hazel, scaled).
    bspray = {"card_m": 0.75, "axis_m": 0.62, "per_axis": (11, 13), "attach": 0.18, "elem_len": (0.04, 0.06), "taper": 0.0,
              "spread": (35, 70), "tip_spread": 30, "back_frac": 0.4, "foreshorten": 0.6, "stem_w_m": 0.006, "stem_col": (0.3, 0.24, 0.2), "curl": 7,
              "droop": 22, "shoots": (5, 6), "shoot_at": (0.2, 0.85), "shoot_len": (0.3, 0.45), "shoot_angle": (25, 50), "per_shoot": (12, 15)}
    bbranch = dict(bspray, card_m=0.85, axis_m=1.5, per_axis=(18, 22), stem_w_m=0.014, droop=34, shoots=(9, 10), shoot_at=(0.12, 0.88),
                   shoot_len=(0.25, 0.38), per_shoot=(14, 18))
    doc["atlases"]["birch_leaves"] = composed_atlas(leaf_sprites(src, "birch", birch_boxes), [bbranch, bspray, dict(bspray, droop=35)], 2402, out, "birch_leaves")
    # Beech (also alder and hazel): six scanned hornbeam/beech-type leaves of
    # ambientCG LeafSet001 (pinnate veins, serrate), 6.5-9.5 cm, packed into
    # DENSE leafy clusters (many short shoots, overlapping leaves, the inner
    # ones darker): the cards of the clustered crowns read as leaf masses, not
    # lace. A 1.6 m leafy branch tip and two ~0.75 m clusters.
    beech_boxes = [(127, 67, 494, 942, 319, 931), (784, 67, 1070, 942, 900, 756), (1407, 67, 1750, 942, 1677, 937),
                   (145, 1128, 486, 1946, 348, 1889), (816, 1128, 1185, 1946, 981, 1941), (1490, 1128, 1810, 1946, 1676, 1916)]
    dspray = {"card_m": 0.85, "axis_m": 0.6, "per_axis": (16, 18), "attach": 0.05, "elem_len": (0.08, 0.115), "taper": 0.15,
              "spread": (25, 70), "tip_spread": 35, "back_frac": 0.5, "foreshorten": 0.7, "stem_w_m": 0.007, "stem_col": (0.3, 0.24, 0.2), "curl": 9,
              "shoots": (10, 11), "shoot_at": (0.05, 0.85), "shoot_len": (0.3, 0.46), "shoot_angle": (30, 75), "per_shoot": (16, 20)}
    dbranch = dict(dspray, card_m=1.0, axis_m=1.5, per_axis=(36, 40), stem_w_m=0.018, shoots=(18, 19), shoot_at=(0.04, 0.92),
                   shoot_len=(0.2, 0.32), per_shoot=(22, 26), droop=6)
    doc["atlases"]["beech_leaves"] = composed_atlas(leaf_sprites(src, "beech", beech_boxes, green=1.0), [dbranch, dspray, dict(dspray, droop=14)], 3301, out, "beech_leaves")
    # Palm: pinnate frond sections composited from the eight scanned leaves of
    # Poly Haven island_tree_01 (leaves map) as leaflets, narrowed to palm
    # pinnae (0.3-0.6 m) along a yellow-green rachis on both sides; a 1.7 m
    # frond and two 0.8 m sections. Stored at 512 px (fronds are large and seen
    # from below or afar; keeps the added size small).
    isl_boxes = [(30, 38, 301, 1049, 123, 1044), (334, 38, 694, 1049, 559, 801), (736, 38, 992, 1049, 845, 738), (1056, 38, 1333, 1049, 1217, 741),
                 (1418, 38, 1674, 1049, 1540, 846), (32, 1178, 376, 2048, 166, 2047), (441, 1178, 730, 2048, 649, 2047), (862, 1178, 1153, 2048, 1007, 2047)]
    frond = {"card_m": 0.95, "axis_m": 0.74, "per_axis": (19, 21), "attach": 0.04, "elem_len": (0.3, 0.4), "taper": 0.45,
             "spread": (55, 72), "tip_spread": 12, "back_frac": 0.3, "foreshorten": 0.85, "narrow": 0.3, "stem_w_m": 0.016,
             "stem_col": (0.42, 0.4, 0.24), "curl": 3, "droop": 6}
    fbranch = dict(frond, card_m=1.0, axis_m=1.65, per_axis=(40, 44), elem_len=(0.42, 0.58), stem_w_m=0.03)
    # Leaf clusters (clustered broadleaf crowns: a few large quads per foliage
    # cluster, VegetationMeshGen): dense rounded masses of the same scans at
    # real leaf size: oak (LeafSet016, 2.0 m), beech-type (LeafSet001, 1.8 m),
    # birch (LeafSet024, 1.5 m), tropical (island_tree_01 leaves, 2.4 m).
    stc = {"stem_col": bark_col, "stem_w_m": 0.022, "lobe_amp": (0.08, 0.19), "lobe_k": (2, 6), "edge_bias": 1.25, "rim_skip": 0.45}
    clusters = [
        compose_cluster(leaf_sprites(src, "oak", oak_boxes), 6101, dict(stc, size_m=4.4, elem_len=(0.085, 0.125), foreshorten=0.55, stem_w_m=0.05)),
        compose_cluster(leaf_sprites(src, "beech", beech_boxes, green=1.0), 6102, dict(stc, size_m=4.0, elem_len=(0.075, 0.105), foreshorten=0.6, stem_w_m=0.046)),
        compose_cluster(leaf_sprites(src, "birch", birch_boxes), 6103, dict(stc, size_m=3.0, elem_len=(0.045, 0.065), foreshorten=0.6, stem_w_m=0.03, stem_col=(0.3, 0.24, 0.2))),
        compose_cluster(leaf_sprites(src, "isl", isl_boxes, green=1.0), 6104, dict(stc, size_m=4.8, elem_len=(0.16, 0.24), foreshorten=0.5, turn=55.0, stem_w_m=0.055)),
    ]
    doc["atlases"]["leaf_clusters"] = finish_atlas(*place_cells(clusters, margin=6, layout=CLUSTER_LAYOUT), out, "leaf_clusters", layout=CLUSTER_LAYOUT)
    doc["atlases"]["palm_fronds"] = composed_atlas(leaf_sprites(src, "isl", isl_boxes, green=1.0), [fbranch, frond, dict(frond, droop=18)], 5101, out, "palm_fronds", half=True)
    doc["bark"]["oak_bark"] = bark(src, "oakbark", 512, 1024, (1.0, 2.0), out, "oak_bark")
    doc["bark"]["pine_bark"] = bark(src, "pinebark", 1024, 1024, (2.0, 2.0), out, "pine_bark")
    with open(out / "atlases.json", "w") as f:
        json.dump(doc, f, indent=1, sort_keys=True)
        f.write("\n")
    if args.keep_png:
        Path(args.keep_png).mkdir(parents=True, exist_ok=True)
        for k, v in _PREVIEWS.items():
            Image.fromarray(np.clip(v[..., :3] * 255, 0, 255).astype(np.uint8)).save(Path(args.keep_png) / f"{k}.png")
    for p in sorted(out.iterdir()):
        print(f"{p.name:32s} {p.stat().st_size / 1024:8.1f} KiB")


if __name__ == "__main__":
    main()
