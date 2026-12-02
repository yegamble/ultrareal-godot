#!/usr/bin/env python3
"""Builds the ground-cover and ground textures in game/assets/ground/ from CC0 scans.

Companion of build.py (same pipeline and helpers: pinned URLs + SHA-256,
coverage-preserving alpha mips, DXT DDS with an explicit mip chain that Godot
loads as is; licences in game/assets/LICENSES.md). Everything committed is
derived here, reproducibly, from SOURCES:

  ground_cover_albedo.dds (DXT5) / ground_cover_dry_albedo.dds (DXT5): a
  1024 x 1024 atlas of 8 side-view sprites
  in 512 x 256 cells (2 columns x 4 rows), every cell at the same physical
  scale (CARD_M x CARD_M / 2 metres, base at the bottom centre):
    0-3  grass clumps: four of the five rendered clumps of Poly Haven
         grass_medium_01 (green diffuse; the dry atlas uses its dry diffuse)
    4    meadow clump with ox-eye daisies (ambientCG FlowerSet001 heads on
         drawn stems, seen from the side) over a grass clump
    5    meadow clump with yellow flowers (Poly Haven dandelion_01 and
         celandine_01 heads) over a grass clump
    6    low broadleaf herbs: wood-sorrel trefoils (Poly Haven
         shrub_sorrel_01) on petioles with a few celandine flowers
    7    fern: fronds of Poly Haven fern_02 radiating from a crown
  In the dry atlas the grass uses the scan's own dry diffuse, the herbs,
  ferns and flowers are browned (dormant / parched season).
  The alpha mip chain preserves coverage per cell at the 0.5 scissor
  threshold (as for the tree atlases).

  meadow_ground_albedo.dds            ambientCG Grass004 (1.4 m tile), 1024 px
  leaf_litter_{albedo,normal}.dds     Poly Haven forest_leaves_02 (3 m tile), 1024 px
  needle_litter_{albedo,normal}.dds   Poly Haven forest_leaves_04 (1.5 m tile), 1024 px
  (DXT1 with mips, tileable as scanned.)

  ground.json: per cell the content box, base, coverage, mean colour; the common card
  outline (a hexagon enclosing the opaque texels of every cell, in cell UV,
  so one mesh serves all cells); per ground texture its tile size and mean
  linear colour (the terrain's far colour must match the near texture).

Usage: python3 tools/veg_textures/build_ground.py [--src DIR] [--out DIR] [--keep-png DIR]
Needs Python 3.9+, numpy, Pillow and ImageMagick 7 (`magick`).
Deterministic: fixed seeds, no time-dependent input.
"""
from __future__ import annotations

import argparse
import json
import math
import os
import shutil
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build as vb  # noqa: E402  (the tree-texture pipeline: fetch, DDS, mips, sprites)

ROOT = Path(__file__).resolve().parents[2]
PHM = "https://dl.polyhaven.org/file/ph-assets/Models/jpg/2k"
PHT = "https://dl.polyhaven.org/file/ph-assets/Textures/jpg/2k"

SOURCES = {
    "gm01_diff": (f"{PHM}/grass_medium_01/grass_medium_01_diff_2k.jpg", "f768aa68daf14f37a92dd96621628a5252b169f4d94b4d1cc830d62cd3ac9e68", None),
    "gm01_dry": (f"{PHM}/grass_medium_01/grass_medium_01_dry_diff_2k.jpg", "aeba848cab13028d29a19867f76c7446d3c2a408bb45db38efac1ffca8b8a452", None),
    "gm01_alpha": (f"{PHM}/grass_medium_01/grass_medium_01_alpha_2k.jpg", "67f60bf77ca26c9b63318bd43cec9774678623f14743692f936a4d37a4231527", None),
    "gm01_nor": (f"{PHM}/grass_medium_01/grass_medium_01_nor_gl_2k.jpg", "245349ce6d1910b3b7474da6013452a5be993f9058be78e17171a0866a6889e9", None),
    "dand_diff": (f"{PHM}/dandelion_01/dandelion_01_diff_2k.jpg", "565a926562a7a2e7b4af99b85da2a7aabff70d7e2238511245a601901fab182f", None),
    "dand_alpha": (f"{PHM}/dandelion_01/dandelion_01_alpha_2k.jpg", "a2c1a90ab0343a0992059bc00623cf2fb038df670922629739e3df1ac4c92337", None),
    "dand_nor": (f"{PHM}/dandelion_01/dandelion_01_nor_gl_2k.jpg", "d709fa1f58abc1d3e6c3b5b023122a06bf10f7b3e32f6ea547dd7e2e1c155f96", None),
    "cel_diff": (f"{PHM}/celandine_01/celandine_01_diff_2k.jpg", "2f602608fcc2d00da1ba65043c6c125f93db226b952db22add1e9396fde3c60e", None),
    "cel_alpha": (f"{PHM}/celandine_01/celandine_01_alpha_2k.jpg", "8f13b349b61424e79a0b016cc22c09288055d0b6fc8efa7e622ae07291d80f77", None),
    "cel_nor": (f"{PHM}/celandine_01/celandine_01_nor_gl_2k.jpg", "4d28da6f9939d55ddc1ed03bf8e3188014ff09a2f6feda9c1452e1cf370afe24", None),
    "fern_diff": (f"{PHM}/fern_02/fern_02_diff_2k.jpg", "9ee18172170728050871772e2cd6d8d37b52f9138e61b49b04486623f9caf84b", None),
    "fern_alpha": (f"{PHM}/fern_02/fern_02_alpha_2k.jpg", "9882f62a38def23a8707584e413a9ef210bb5819d9c60179a003a250b3d06279", None),
    "fern_nor": (f"{PHM}/fern_02/fern_02_nor_gl_2k.jpg", "dfe1ac4a428d21f7c134411500177d66b8dd800c8fec6f0040c50f44414a777b", None),
    "sorrel_diff": (f"{PHM}/shrub_sorrel_01/shrub_sorrel_01_diff_2k.jpg", "956ea2f96f3d8a1156233b773293fdef8d255ff0e076e69ddb05ff66695e7d4c", None),
    "sorrel_alpha": (f"{PHM}/shrub_sorrel_01/shrub_sorrel_01_alpha_2k.jpg", "12c94409570c3315dd6956d9e871aff939d9e1a91705f0c6b66c2632a208c24b", None),
    "sorrel_nor": (f"{PHM}/shrub_sorrel_01/shrub_sorrel_01_nor_gl_2k.jpg", "de0374dcb0c346d1fc9ac4a9babb60b9aa70fc8f55db991f89683dbc949e98a1", None),
    "daisy_diff": ("https://ambientcg.com/get?file=FlowerSet001_2K-JPG.zip", "c4b58680aa71326fb21ef9f54c027a5d303cf3fedd240ab1fcef1d5fdd0bd9af", "FlowerSet001_2K-JPG_Color.jpg"),
    "daisy_alpha": ("https://ambientcg.com/get?file=FlowerSet001_2K-JPG.zip", "6828fc75a4aeec23464b09c5e1da2e56d8b26551a7136d395df61421299bbd6f", "FlowerSet001_2K-JPG_Opacity.jpg"),
    "daisy_nor": ("https://ambientcg.com/get?file=FlowerSet001_2K-JPG.zip", "ac53335ae6175c0026ac9b8618428218160b456f1d8de4fba4c8d0ed782aaf35", "FlowerSet001_2K-JPG_NormalGL.jpg"),
    "meadow_diff": ("https://ambientcg.com/get?file=Grass004_2K-JPG.zip", "735b141c8f1972e70a45879424f1238fea9f887324173097785f4ac36e67e9a3", "Grass004_2K-JPG_Color.jpg"),
    "leaf_diff": (f"{PHT}/forest_leaves_02/forest_leaves_02_diffuse_2k.jpg", "9c38b2b151a0415457a6914966422cfca5a546c94674442e5395e0b1e908a196", None),
    "leaf_nor": (f"{PHT}/forest_leaves_02/forest_leaves_02_nor_gl_2k.jpg", "af0346114834c347a8d6a138f6ea16a97b0bec8d6e4db32c24f1c7e482163235", None),
    "needle_diff": (f"{PHT}/forest_leaves_04/forest_leaves_04_diff_2k.jpg", "a4f964eb32909ef9b41dbf4000bde142995711b7b755850f6523eb4d99c4a5d4", None),
    "needle_nor": (f"{PHT}/forest_leaves_04/forest_leaves_04_nor_gl_2k.jpg", "4870de640c043377b2f992337477cab9ff26f915b6cd5302cf2cb41d94b0c339", None),
}

ATLAS = 1024
CW, CH = 512, 256          # cell size (px)
CARD_M = 1.3               # physical width of a cell (m); height CARD_M / 2
PX_M = CARD_M / CW         # metres per atlas pixel (same in every cell)
MARGIN = 6
CELLS = [(c * CW, r * CH, CW, CH) for r in range(4) for c in range(2)]
CELL_NAMES = ["grass_a", "grass_b", "grass_c", "grass_d", "daisies", "yellow_flowers", "herbs", "fern"]

# Rendered clumps of grass_medium_01 (2K atlas): box, seed texel, base (stem
# line; the UV padding streaks below it are cut off). Measured on the alpha.
CLUMPS = [
    {"box": (400, 1515, 1012, 1806), "seed": (700, 1795), "base": (705, 1805), "h_m": 0.52},
    {"box": (1195, 1545, 1700, 1749), "seed": (1450, 1740), "base": (1450, 1748), "h_m": 0.38},
    {"box": (55, 1780, 415, 2000), "seed": (230, 1990), "base": (230, 1999), "h_m": 0.42},
    {"box": (485, 1806, 1025, 2013), "seed": (760, 2005), "base": (760, 2012), "h_m": 0.4},
    {"box": (1175, 1755, 1620, 2033), "seed": (1400, 2025), "base": (1400, 2032), "h_m": 0.5},
]
# Flower heads and herb parts (2K maps): box (x0, y0, x1, y1), seed texel, attach point.
DAISIES = [(80, 300, 700, 920), (720, 300, 1320, 940), (1400, 300, 1960, 900),
           (40, 1020, 740, 1730), (760, 1100, 1350, 1700), (1400, 1120, 2010, 1740)]
DANDELIONS = [(1186, 44, 1611, 522), (1650, 40, 2048, 498)]
CELANDINES = [(582, 1518, 835, 1784), (138, 1694, 383, 1956), (938, 1673, 1149, 1893)]
TREFOILS = [(11, 39, 796, 739), (930, 41, 1764, 797), (38, 877, 872, 1633)]
FRONDS = [(642, 51, 932, 1563), (1462, 223, 1714, 1834), (181, 229, 481, 1943), (1040, 55, 1349, 1024), (1049, 1046, 1287, 1977)]


def fetch(src: Path) -> dict[str, Path]:
    saved = vb.SOURCES
    vb.SOURCES = SOURCES
    try:
        return vb.fetch(src)
    finally:
        vb.SOURCES = saved


def maps(src, key: str, diff: str = "_diff"):
    return vb.load_rgb(src[key + diff]), vb.load_gray(src[key + "_alpha"]), vb.load_rgb(src[key + "_nor"])


def region(rgb, a, n, box, base=None) -> vb.Sprite:
    """Crop with the largest connected opaque region kept (seeded at the
    most opaque texel near the bottom centre unless a base is given)."""
    x0, y0, x1, y1 = box
    sub = a[y0:y1, x0:x1]
    if base is None:
        ys, xs = np.nonzero(sub > 0.6)
        i = int(np.argmax(ys * 4096 - np.abs(xs - sub.shape[1] / 2)))
        seed = (x0 + int(xs[i]), y0 + int(ys[i]))
        base = (x0 + sub.shape[1] / 2.0, y0 + sub.shape[0] - 1.0)
    else:
        seed = base
    mask = vb.isolate(sub, (int(seed[0]) - x0, int(seed[1]) - y0), iters=6000)
    return vb.Sprite(rgb[y0:y1, x0:x1].copy(), sub * mask, n[y0:y1, x0:x1].copy(), (base[0] - x0, base[1] - y0))


def squash(spr: vb.Sprite, sy: float) -> vb.Sprite:
    """Vertical foreshortening (a flower head seen from the side)."""
    h, w = spr.a.shape
    nh = max(2, int(round(h * sy)))
    n = vb.resize(spr.n, w, nh)
    v = n * 2 - 1
    v[..., 1] *= sy
    v /= np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-6)
    return vb.Sprite(vb.resize(spr.rgb, w, nh), np.clip(vb.resize(spr.a, w, nh), 0, 1), v * 0.5 + 0.5, (spr.base[0], spr.base[1] * nh / h))


def centred(spr: vb.Sprite) -> vb.Sprite:
    h, w = spr.a.shape
    return vb.Sprite(spr.rgb, spr.a, spr.n, ((w - 1) / 2.0, (h - 1) / 2.0))


def scaled_to(spr: vb.Sprite, size_m: float, axis: str = "w") -> vb.Sprite:
    h, w = spr.a.shape
    s = size_m / PX_M / (w if axis == "w" else h)
    return spr.transformed(0.0, s)


def browned(rgb: np.ndarray, amount: float) -> np.ndarray:
    """Dormant / parched colour: keeps luminance, pulls to straw brown."""
    lum = (rgb @ np.array([0.3, 0.59, 0.11], np.float32))[..., None]
    target = np.clip(lum * np.array([1.25, 1.05, 0.62], np.float32) + 0.04, 0, 1)
    return np.clip(rgb * (1 - amount) + target * amount, 0, 1)


class Canvas:
    def __init__(self) -> None:
        self.rgb = np.zeros((CH, CW, 3), np.float32)
        self.a = np.zeros((CH, CW), np.float32)
        self.n = np.zeros((CH, CW, 3), np.float32)
        self.n[...] = (0.5, 0.5, 1.0)
        self.base = (CW / 2.0, CH - MARGIN)

    def at(self, x_m: float, y_m: float) -> tuple[float, float]:
        return (self.base[0] + x_m / PX_M, self.base[1] - y_m / PX_M)

    def paste(self, spr: vb.Sprite, x_m: float, y_m: float, tint: float = 1.0) -> None:
        vb.paste(self.rgb, self.a, self.n, spr, self.at(x_m, y_m), tint)

    def stem(self, x0_m: float, x1_m: float, h_m: float, w_m: float, col, bend: float, rng) -> tuple[float, float]:
        """A curved stem from (x0, 0) to (x1, h); returns the tip (m)."""
        pts = []
        for i in range(9):
            t = i / 8.0
            x = x0_m + (x1_m - x0_m) * t + bend * math.sin(t * math.pi) * 0.5
            pts.append(self.at(x, h_m * t))
        vb.draw_stem(self.rgb, self.a, self.n, np.array(pts), max(w_m / PX_M, 1.2), max(w_m * 0.6 / PX_M, 1.0), col)
        return x1_m, h_m


def grass_clump(src, k: int, dry: bool) -> vb.Sprite:
    c = CLUMPS[k]
    rgb, a, n = maps(src, "gm01", "_dry" if dry else "_diff")
    spr = vb.Sprite.cut(rgb, a, n, c["box"], c["seed"], c["base"])
    h_px = spr.base[1] - float(np.nonzero(spr.a > 0.3)[0].min())
    return spr.transformed(0.0, c["h_m"] / PX_M / h_px)


def flower_cell(cv: Canvas, heads: list[vb.Sprite], rng, count: tuple[int, int], h_range, head_m, stem_col) -> None:
    n = int(rng.integers(count[0], count[1] + 1))
    for i in range(n):
        x0 = rng.uniform(-0.28, 0.28)
        x1 = x0 + rng.uniform(-0.06, 0.06)
        h = rng.uniform(*h_range)
        tip = cv.stem(x0, x1, h, 0.0028, stem_col, rng.uniform(-0.04, 0.04), rng)
        hd = heads[int(rng.integers(len(heads)))]
        hd = centred(squash(scaled_to(hd, rng.uniform(*head_m)), rng.uniform(0.45, 0.8)))
        hd = hd.transformed(rng.uniform(-18, 18), 1.0)
        cv.paste(hd, tip[0], tip[1])


def build_cells(src, dry: bool) -> list[Canvas]:
    rng0 = 5101
    out: list[Canvas] = []
    # 0-3 grass clumps (clump 1 kept for the flower cells).
    for k in (0, 2, 3, 4):
        cv = Canvas()
        cv.paste(grass_clump(src, k, dry), 0.0, 0.0)
        out.append(cv)
    brown = 0.85 if dry else 0.0
    stem_col = (0.36, 0.33, 0.2) if dry else (0.25, 0.36, 0.12)
    # 4 daisies over a clump.
    rgb, a, n = maps(src, "daisy")
    daisies = [region(browned(rgb, brown * 0.7), a, n, b) for b in DAISIES]
    cv = Canvas()
    rng = np.random.default_rng(rng0 + 4)
    cv.paste(grass_clump(src, 1, dry), 0.0, 0.0)
    flower_cell(cv, daisies, rng, (7, 9), (0.22, 0.5), (0.045, 0.06), stem_col)
    out.append(cv)
    # 5 dandelion / celandine heads over a clump.
    rgb, a, n = maps(src, "dand")
    heads = [region(browned(rgb, brown), a, n, b) for b in DANDELIONS]
    rgb, a, n = maps(src, "cel")
    heads += [region(browned(rgb, brown), a, n, b) for b in CELANDINES]
    cv = Canvas()
    rng = np.random.default_rng(rng0 + 5)
    cv.paste(grass_clump(src, 3, dry), 0.0, 0.0)
    flower_cell(cv, heads, rng, (6, 8), (0.18, 0.42), (0.035, 0.05), stem_col)
    out.append(cv)
    # 6 low broadleaf herbs: trefoils on petioles, a few celandine flowers.
    rgb, a, n = maps(src, "sorrel")
    tref = [region(browned(rgb, brown), a, n, b) for b in TREFOILS]
    cv = Canvas()
    rng = np.random.default_rng(rng0 + 6)
    for i in range(64):
        x0 = rng.normal(0.0, 0.13)
        h = rng.uniform(0.04, 0.2) * (1.0 - min(abs(x0) * 1.6, 0.7))
        x1 = x0 + rng.uniform(-0.05, 0.05)
        tip = cv.stem(x0, x1, h, 0.0022, stem_col, rng.uniform(-0.03, 0.03), rng)
        lf = tref[int(rng.integers(len(tref)))]
        lf = centred(squash(scaled_to(lf, rng.uniform(0.075, 0.11)), rng.uniform(0.3, 0.6)))
        cv.paste(lf.transformed(rng.uniform(-25, 25), 1.0), tip[0], tip[1], tint=rng.uniform(0.75, 1.0))
    flower_cell(cv, heads[2:], rng, (3, 4), (0.14, 0.24), (0.025, 0.035), stem_col)
    out.append(cv)
    # 7 fern: fronds radiating from the crown, arching outwards.
    rgb, a, n = maps(src, "fern")
    fronds = []
    for b in FRONDS:
        x0, y0, x1, y1 = b
        sub = a[y0:y1, x0:x1]
        ys, xs = np.nonzero(sub > 0.5)
        i = int(np.argmax(ys))
        base = (x0 + float(xs[i]), y0 + float(ys[i]))
        fronds.append(region(browned(rgb, brown), a, n, b, base))
    cv = Canvas()
    rng = np.random.default_rng(rng0 + 7)
    order = sorted(range(11), key=lambda i: abs(i - 5) * -1.0)   # outer fronds first (behind)
    for j in order:
        ang = (j - 5) / 5.0 * 62.0 + rng.uniform(-6, 6)
        fr = fronds[int(rng.integers(len(fronds)))]
        length = rng.uniform(0.45, 0.62) * (1.0 - abs(ang) / 160.0)
        h_px = fr.base[1] - float(np.nonzero(fr.a > 0.3)[0].min())
        s = length / PX_M / h_px
        spr = fr.transformed(-ang, s, scale_x=rng.uniform(0.55, 0.95), mirror=bool(rng.integers(2)))
        cv.paste(spr, rng.uniform(-0.02, 0.02), 0.0, tint=0.7 + 0.3 * (1.0 - abs(ang) / 70.0))
    out.append(cv)
    return out


def atlas(cells: list[Canvas]):
    rgb = np.zeros((ATLAS, ATLAS, 3), np.float32)
    a = np.zeros((ATLAS, ATLAS), np.float32)
    n = np.zeros((ATLAS, ATLAS, 3), np.float32)
    n[...] = (0.5, 0.5, 1.0)
    for cv, (x, y, w, h) in zip(cells, CELLS):
        rgb[y:y + h, x:x + w] = cv.rgb
        a[y:y + h, x:x + w] = np.clip(cv.a, 0, 1)
        n[y:y + h, x:x + w] = cv.n
    return rgb, a, n


def card_outline(a: np.ndarray) -> list[list[float]]:
    """Hexagon (cell UV, 0..1, v down) enclosing the opaque texels of all cells."""
    pts = []
    for x, y, w, h in CELLS:
        cell = a[y:y + h, x:x + w]
        ys, xs = np.nonzero(cell > 0.2)
        pts.append(np.stack([np.concatenate([xs, xs + 1]), np.concatenate([ys, ys + 1])], axis=1))
    hull = vb.convex_hull(np.concatenate(pts).astype(np.float64))
    poly = vb.enclosing_polygon(hull, 6)
    return [[round(float(np.clip(px, 0, CW)) / CW, 5), round(float(np.clip(py, 0, CH)) / CH, 5)] for px, py in poly]


def tileable(src, key: str, diff: str, size: int, tile_m: float, out: Path, name: str, normal: bool = True) -> dict:
    rgb = np.clip(vb.resize(vb.load_rgb(src[key + diff]), size, size), 0, 1)
    vb.write_dds(vb.color_mips(rgb), out / f"{name}_albedo.dds", "dxt1")
    lin = vb.srgb_to_lin(rgb).reshape(-1, 3).mean(0)
    d = {"albedo": f"{name}_albedo.dds", "size": size, "tile_m": tile_m,
         "mean_linear": [round(float(x), 4) for x in lin], "mean_srgb": [round(float(x), 4) for x in vb.lin_to_srgb(lin)]}
    if normal:
        nrm = np.clip(vb.resize(vb.load_rgb(src[key + "_nor"]), size, size), 0, 1)
        vb.write_dds(vb.normal_mips(nrm), out / f"{name}_normal.dds", "dxt1")
        d["normal"] = f"{name}_normal.dds"
    return d


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--src", default=os.path.join(tempfile.gettempdir(), "ultrareal-ground-src"))
    ap.add_argument("--out", default=str(ROOT / "game" / "assets" / "ground"))
    ap.add_argument("--keep-png", default="", help="also write preview PNGs here")
    args = ap.parse_args()
    if shutil.which("magick") is None:
        sys.exit("ImageMagick 7 (magick) is required for the DXT encoding")
    src = fetch(Path(args.src))
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    rects = [(x, y, w, h, "cell") for x, y, w, h in CELLS]
    doc: dict = {"generator": "tools/veg_textures/build_ground.py", "cover": {}, "ground": {}}
    previews = {}
    green = atlas(build_cells(src, False))
    dry = atlas(build_cells(src, True))
    for nm, (rgb, a, n) in (("ground_cover", green), ("ground_cover_dry", dry)):
        levels = vb.coverage_mips(vb.bleed(rgb, a), a, rects)
        vb.write_dds([np.concatenate([c, al[..., None]], axis=-1) for c, al in levels], out / f"{nm}_albedo.dds", "dxt5")
        previews[nm] = rgb * a[..., None] + 0.5 * (1 - a[..., None])
    a = green[1]
    cells = []
    for i, (x, y, w, h) in enumerate(CELLS):
        cell = a[y:y + h, x:x + w]
        ys, xs = np.nonzero(cell > 0.5)
        crgb = green[0][y:y + h, x:x + w][cell > 0.5]
        mean = vb.lin_to_srgb(vb.srgb_to_lin(crgb).mean(0))
        cells.append({"name": CELL_NAMES[i], "rect_px": [x, y, w, h],
                      "mean_srgb": [round(float(c), 4) for c in mean],
                      "height_m": round(float((CH - MARGIN - ys.min()) * PX_M), 4),
                      "width_m": round(float((xs.max() - xs.min() + 1) * PX_M), 4),
                      "coverage": round(float(np.mean(cell > vb.ALPHA_CUT)), 4)})
    doc["cover"] = {"albedo": "ground_cover_albedo.dds", "albedo_dry": "ground_cover_dry_albedo.dds",
                    "size": ATLAS, "cell_px": [CW, CH], "card_m": [CARD_M, CARD_M / 2.0], "base_v": round((CH - MARGIN) / CH, 5),
                    "alpha_cut": vb.ALPHA_CUT, "outline_uv": card_outline(a), "cells": cells}
    # Turf: albedo only (grass cards carry the relief; measured: the normal
    # fetch was not worth its GPU time).
    doc["ground"]["meadow"] = tileable(src, "meadow", "_diff", 1024, 1.4, out, "meadow_ground", normal=False)
    doc["ground"]["leaf_litter"] = tileable(src, "leaf", "_diff", 1024, 3.0, out, "leaf_litter")
    doc["ground"]["needle_litter"] = tileable(src, "needle", "_diff", 1024, 1.5, out, "needle_litter")
    with open(out / "ground.json", "w") as f:
        json.dump(doc, f, indent=1, sort_keys=True)
        f.write("\n")
    if args.keep_png:
        Path(args.keep_png).mkdir(parents=True, exist_ok=True)
        for k, v in previews.items():
            Image.fromarray(np.clip(v * 255, 0, 255).astype(np.uint8)).save(Path(args.keep_png) / f"{k}.png")
    for p in sorted(out.iterdir()):
        print(f"{p.name:32s} {p.stat().st_size / 1024:8.1f} KiB")


if __name__ == "__main__":
    main()
